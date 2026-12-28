// 差异预览与逐块应用。只使用重新从 Git 读取的原始补丁。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace ZhiLan
{
    internal sealed class Preview
    {
        public string text = "", notice = "", version = "";
        public bool canHunk, canRestore;
    }

    internal sealed partial class Repository
    {
        private const int PreviewLimit = 2 * 1024 * 1024;
        private const int BackupLimit = 128 * 1024 * 1024;

        // 预览前后的工作区指纹一致时才允许覆盖。缺失与零字节文件是两种不同状态。
        private static string Fingerprint(string full)
        {
            if (Directory.Exists(full)) { throw new InvalidOperationException("目录不能按单个文件还原。"); }
            if (!File.Exists(full)) { return "missing"; }
            if (new FileInfo(full).Length > BackupLimit) { throw new InvalidOperationException("超过 128 MB 的文件不支持自动备份与回滚。"); }
            return Git.Digest(File.ReadAllBytes(full));
        }

        private Preview Diff(Request req)
        {
            Entry file = Find(req);
            bool work = req.kind == "work", index = req.kind == "index", past = req.kind == "history";
            var view = new Preview();
            if (file.Conflict) { view.notice = "此文件存在合并冲突。请在编辑器中解决冲突，再刷新工作区。"; return view; }
            if (!(work || index || past) || (work && !file.Pending) || (index && !file.Staged))
            { throw new InvalidOperationException(Stale); }
            var args = past ? TreeArgs(req.oid) : new List<string> { "diff", "--no-ext-diff", "--no-textconv", "--find-renames" };
            int context = req.context == 8 || req.context == 20 ? req.context : 3;
            args.InsertRange(1, new[] { "-p", "--no-color", "--src-prefix=a/", "--dst-prefix=b/", "--no-relative",
                "--output-indicator-new=+", "--output-indicator-old=-", "--output-indicator-context= ", "--unified=" + context });
            if (index) { args.Add("--cached"); }
            string full = null, before = "";
            bool fresh = work && file.Y == "?";
            try
            {
                full = Local(file.Path, true);
                if (work || past) { before = Fingerprint(full); }
            }
            catch (Exception ex)
            {
                view.notice = ex.Message;
                if (fresh) { return view; }
            }
            if (fresh)
            {
                if (new FileInfo(full).Length > PreviewLimit)
                { view.notice = "新文件超过 2 MB，已跳过文本预览。仍可在目录树中暂存。"; return view; }
                args.Add("--no-index");
            }
            args.Add("--");
            if (fresh) { args.Add("/dev/null"); }
            args.Add(file.Path);
            if (!work && !String.IsNullOrEmpty(file.Old)) { args.Add(file.Old); }
            var result = git.Exec(args, limit: PreviewLimit);
            if (fresh) { result.Require(0, 1); } else { result.Require(); }
            if (result.Truncated || result.Bytes.Count(b => b == 10) > 24000)
            {
                view.notice = "差异超过 2 MB 或 24,000 行，已跳过渲染。可在编辑器中检查文件。";
                return view;
            }
            bool valid = true;
            try { view.text = Git.Strict.GetString(result.Bytes); }
            catch (DecoderFallbackException)
            {
                valid = false;
                view.text = Git.Utf8.GetString(result.Bytes);
                view.notice = "内容不是有效的 UTF-8，可能显示为替代字符。已禁用区块操作。";
            }
            if (before != "" && Fingerprint(full) != before) { throw new InvalidOperationException(Stale); }
            view.version = Git.Digest(req.kind + "\0" + req.path + "\0" + (req.oid ?? "") + "\0" + Git.Digest(result.Bytes) + "\0" + before);
            view.canRestore = before != "" && (past || (work && !fresh && (file.Y == "M" || file.Y == "D")));
            view.canHunk = valid && !past && (work ? file.Y : file.X) == "M" &&
                (index || view.canRestore) && view.text.Contains("\n@@ -") && !view.text.Contains("\nold mode ") &&
                !view.text.Contains(" 160000\n") && !view.text.Contains(" 120000\n") && !view.text.Contains("\ndiff --git ");
            return view;
        }

        private Preview CheckedPreview(Request req)
        {
            var preview = Diff(req);
            if (String.IsNullOrEmpty(preview.version) || req.version != preview.version)
            { throw new InvalidOperationException("文件内容与预览不一致。请刷新并重新确认差异。"); }
            return preview;
        }

        private void ApplyHunk(Request req, bool discard)
        {
            Preview preview = CheckedPreview(req);
            if (!preview.canHunk || (discard && req.kind != "work"))
            { throw new InvalidOperationException("仅支持普通 UTF-8 文本修改的区块操作。"); }
            var starts = Regex.Matches(preview.text, @"(?m)^@@ -");
            if (req.hunk < 0 || req.hunk >= starts.Count) { throw new InvalidOperationException("差异块已变化。"); }
            int left = starts[req.hunk].Index;
            int right = req.hunk + 1 == starts.Count ? preview.text.Length : starts[req.hunk + 1].Index;
            byte[] bytes = Git.Strict.GetBytes(preview.text.Substring(0, starts[0].Index) + preview.text.Substring(left, right - left));
            var args = new List<string> { "apply", "--whitespace=nowarn" };
            if (!discard) { args.Add("--cached"); }
            if (discard || req.kind == "index") { args.Add("--reverse"); }
            git.Exec(args.Concat(new[] { "--check", "-" }), bytes).Require();
            if (discard)
            {
                WithBackup(req, "丢弃区块", () => git.Write(args.Concat(new[] { "-" }), bytes));
            }
            else { ChangeIndex(req, new[] { Find(req) }, () => git.Write(args.Concat(new[] { "-" }), bytes)); }
        }
    }
}
