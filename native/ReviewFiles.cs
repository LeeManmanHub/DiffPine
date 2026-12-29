// 批量丢弃与备份预览。不扩大选定路径，不清理新文件。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        // 先确认索引里都是普通文件。Git 的目录路径匹配不能绕开逐文件的备份。
        private string DiscardFiles(Request req)
        {
            var paths = (req.paths ?? new string[0]).Distinct(StringComparer.Ordinal).ToArray();
            if (paths.Length == 0 || String.IsNullOrEmpty(req.path)) { throw new InvalidOperationException(Stale); }
            var index = new HashSet<string>(StringComparer.Ordinal);
            foreach (string line in git.Read("ls-files", "--stage", "-z", "--", req.path).Split(Git.Zero))
            {
                int tab = line.IndexOf('\t');
                if (tab >= 0 && (line.StartsWith("100644 ") || line.StartsWith("100755 "))) { index.Add(line.Substring(tab + 1)); }
            }
            var copies = new List<Recovery>();
            foreach (string path in paths)
            {
                Entry entry;
                if (!index.Contains(path) || !current.Files.TryGetValue(path, out entry) || entry.Conflict ||
                    !path.StartsWith(req.path + "/", StringComparison.Ordinal) || (entry.Y != "M" && entry.Y != "D"))
                { throw new InvalidOperationException("目录清单包含无法还原的文件，未执行丢弃。"); }
                copies.Add(PrepareFileBackup(path, "丢弃目录内改动", () => true));
            }
            Verify(req, true);
            if (copies.Any(item => Fingerprint(Local(item.path, true)) != item.before)) { throw new InvalidOperationException(Stale); }
            try
            {
                git.Write(new[] { "restore", "--worktree", "--pathspec-from-file=-", "--pathspec-file-nul" },
                    Git.Strict.GetBytes(String.Join("\0", paths) + "\0"));
            }
            finally
            {
                // 部分成功也登记实际变动的文件，未触及的备份保留在磁盘上。
                foreach (var item in copies)
                {
                    if (Fingerprint(Local(item.path, true)) != item.before) { CompleteFileBackup(item); }
                }
            }
            return "已丢弃 " + paths.Length + " 个文件的未暂存改动，原内容可从恢复记录找回";
        }

        private Preview BackupDiff(Request req)
        {
            var item = LoadRecord(req.ticket);
            string path = Local(item.path, true);
            string copy = Path.Combine(BackupDir(item.ticket), "original.bin");
            string left = File.Exists(path) ? path : "/dev/null";
            string right = item.before == "missing" ? "/dev/null" : copy;
            if (right == copy && Fingerprint(copy) != item.before) { throw new InvalidOperationException("备份内容校验失败。"); }
            string temp = null;
            try
            {
                if (item.index)
                {
                    string index = git.Read("ls-files", "--stage", "-z", "--", item.path);
                    left = "/dev/null";
                    if (!String.IsNullOrEmpty(index))
                    {
                        var data = git.Exec(new[] { "cat-file", "blob", ":" + item.path }, limit: BackupLimit).Require();
                        if (data.Truncated) { throw new InvalidOperationException("暂存对象过大。"); }
                        temp = Path.Combine(BackupDir(item.ticket), Guid.NewGuid().ToString("N") + ".tmp");
                        File.WriteAllBytes(temp, data.Bytes);
                        left = temp;
                    }
                }
                return CompareCopies(left, right);
            }
            finally { if (temp != null && File.Exists(temp)) { File.Delete(temp); } }
        }

        private Preview CompareCopies(string left, string right)
        {
            var view = new Preview();
            if (left == right) { return view; }
            var result = git.Exec(new[] { "diff", "--no-index", "--no-ext-diff", "--no-color", "--no-textconv",
                "--unified=3", "--", left, right }, limit: PreviewLimit).Require(0, 1);
            if (result.Truncated || result.Bytes.Count(b => b == 10) > 24000) { view.notice = "差异过大，请打开备份目录核对。"; return view; }
            try { view.text = Git.Strict.GetString(result.Bytes); }
            catch (System.Text.DecoderFallbackException) { view.notice = "文件不是 UTF-8 文本，请逐份核对。"; }
            return view;
        }
    }
}
