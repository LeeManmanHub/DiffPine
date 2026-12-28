// 本机恢复记录。每次工作区覆盖前保存原始字节，恢复前校验覆盖后的内容。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace ZhiLan
{
    internal sealed class Recovery
    {
        public string ticket { get; set; }
        public string label { get; set; }
        public string path { get; set; }
        public string date { get; set; }
        public string before { get; set; }
        public string after { get; set; }
        public bool restored { get; set; }
    }

    internal sealed partial class Repository
    {
        internal string RecoveryRoot
        {
            get { return Path.Combine(Git.Data, "Recovery", Git.Digest(Root.ToUpperInvariant()).Substring(0, 24)); }
        }

        private string BackupDir(string ticket)
        {
            if (ticket == null || !Regex.IsMatch(ticket, @"\A[0-9]{17}-[a-f0-9]{12}\z"))
            { throw new InvalidOperationException("恢复记录无效。"); }
            return Path.Combine(RecoveryRoot, ticket);
        }

        private Recovery LoadRecord(string ticket)
        {
            string file = Path.Combine(BackupDir(ticket), "record.json");
            var item = new JavaScriptSerializer().Deserialize<Recovery>(File.ReadAllText(file, Git.Strict));
            if (item == null || item.ticket != ticket) { throw new InvalidOperationException("备份记录已损坏。"); }
            return item;
        }

        private void SaveRecord(Recovery item)
        {
            string file = Path.Combine(BackupDir(item.ticket), "record.json");
            string temporary = file + "." + Guid.NewGuid().ToString("N") + ".tmp";
            File.WriteAllText(temporary, new JavaScriptSerializer().Serialize(item), Git.Utf8);
            if (File.Exists(file)) { File.Replace(temporary, file, null); }
            else { File.Move(temporary, file); }
        }

        private object Records()
        {
            var list = new List<Recovery>();
            if (Directory.Exists(RecoveryRoot))
            {
                foreach (string dir in Directory.EnumerateDirectories(RecoveryRoot).OrderByDescending(s => s).Take(100))
                {
                    try { list.Add(LoadRecord(Path.GetFileName(dir))); }
                    catch (Exception) { /* 单个缺失或损坏的备份不影响其他记录。 */ }
                }
            }
            return new { items = list.ToArray(), folder = RecoveryRoot };
        }

        // 备份在仓库外。元数据在执行 Git 前写盘，意外中断后仍能手动取回原文件。
        private void WithBackup(Request req, string label, Action change)
        {
            var file = Local(req.path, true);
            var now = DateTime.Now;
            var entry = new Recovery {
                ticket = now.ToString("yyyyMMddHHmmssfff") + "-" + Guid.NewGuid().ToString("N").Substring(0, 12),
                path = req.path, date = now.ToString("yyyy-MM-dd HH:mm:ss"), label = label,
                before = Fingerprint(file), after = "", restored = false
            };
            var dir = BackupDir(entry.ticket);
            Directory.CreateDirectory(dir);
            if (entry.before != "missing")
            {
                string copy = Path.Combine(dir, "original.bin");
                File.Copy(file, copy, false);
                if (Fingerprint(copy) != entry.before) { throw new InvalidOperationException(Stale); }
            }
            if (!CheckedPreview(req).canRestore || entry.before != Fingerprint(file)) { throw new InvalidOperationException(Stale); }
            SaveRecord(entry);
            change();
            entry.after = Fingerprint(file);
            SaveRecord(entry);
        }

        private void Recover(string ticket)
        {
            var entry = LoadRecord(ticket);
            string path = Local(entry.path, true);
            if (entry.restored || String.IsNullOrEmpty(entry.after)) { throw new InvalidOperationException("这条记录无法自动恢复，请打开备份目录查看。"); }
            if (Fingerprint(path) != entry.after)
            { throw new InvalidOperationException("回滚后文件又发生了变化，已保留你的新修改。可打开备份目录手动比对 original.bin。"); }
            if (entry.before == "missing")
            {
                // 仅撤销本工具刚创建且未再变化的文件，并保留其副本。
                if (File.Exists(path))
                {
                    File.Copy(path, Path.Combine(BackupDir(ticket), "restored-version.bin"), true);
                    if (Fingerprint(path) != entry.after) { throw new InvalidOperationException(Stale); }
                    File.Delete(path);
                }
            }
            else
            {
                string copy = Path.Combine(BackupDir(ticket), "original.bin");
                if (Fingerprint(copy) != entry.before) { throw new InvalidOperationException("备份校验失败，未修改文件。"); }
                Directory.CreateDirectory(Path.GetDirectoryName(path));
                string temp = path + ".zhilan-" + Guid.NewGuid().ToString("N") + ".tmp";
                try
                {
                    File.Copy(copy, temp, false);
                    if (Fingerprint(path) != entry.after || Fingerprint(temp) != entry.before) { throw new InvalidOperationException(Stale); }
                    if (File.Exists(path)) { File.Replace(temp, path, null); }
                    else { File.Move(temp, path); }
                }
                finally { if (File.Exists(temp)) { File.Delete(temp); } }
            }
            if (Fingerprint(path) != entry.before) { throw new InvalidOperationException("文件与备份不一致，请打开备份目录检查。"); }
            entry.restored = true;
            SaveRecord(entry);
        }

        private void Restore(Request req)
        {
            var file = Find(req);
            if (!CheckedPreview(req).canRestore) { throw new InvalidOperationException("该文件不支持此操作。"); }
            if (req.kind == "work" && file.Y != "?")
            {
                WithBackup(req, "丢弃文件改动", () => git.Write(new[] { "restore", "--worktree", "--", req.path }));
                return;
            }
            if (req.kind != "history") { throw new InvalidOperationException("只能恢复工作区文件。"); }
            string source = Oid(req.oid);
            if (file.X == "D")
            {
                string[] parents = Parents(source);
                if (parents.Length == 0) { throw new InvalidOperationException("找不到删除前的版本。"); }
                source = parents[0];
            }
            // gitlink 和符号链接不能当作普通文件还原。
            var mode = git.Read("ls-tree", "-z", source, "--", req.path);
            if (!mode.StartsWith("100644 blob ", StringComparison.Ordinal) && !mode.StartsWith("100755 blob ", StringComparison.Ordinal))
            { throw new InvalidOperationException("此历史对象不是普通文件。"); }
            string size = git.Read("cat-file", "-s", source + ":" + req.path).Trim();
            if (Int64.Parse(size) > BackupLimit) { throw new InvalidOperationException("历史版本超过 128 MB，已取消还原。"); }
            WithBackup(req, "还原历史版本 " + source.Substring(0, 8),
                () => git.Write(new[] { "restore", "--source=" + source, "--worktree", "--", req.path }));
        }
    }
}
