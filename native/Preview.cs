// 差异预览与逐块应用。只使用重新从 Git 读取的原始补丁。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;

namespace DiffPine
{
    internal sealed class Preview
    {
        public string text = "", notice = "", version = "";
        public bool canHunk, canRestore, canLines, paged;
        public string[] blockKeys = new string[0];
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

        // 原始视图和分段视图复用相同的路径、空白选项与版本边界。
        private List<string> PatchArgs(Request req, Entry file)
        {
            bool work = req.kind == "work", index = req.kind == "index", past = req.kind == "history";
            var args = past ? TreeArgs(req.oid, req.source) : new List<string> { "diff", "--no-ext-diff", "--no-textconv", "--find-renames" };
            int context = req.context == 8 || req.context == 20 ? req.context : 3;
            args.InsertRange(1, new[] { "-p", "--no-color", "--src-prefix=a/", "--dst-prefix=b/", "--no-relative",
                "--output-indicator-new=+", "--output-indicator-old=-", "--output-indicator-context= ", "--unified=" + context });
            // 忽略空白仅用于阅读，转换后的行号不能传给 apply。
            bool filtered = req.space == "all" || req.space == "end" || req.space == "cr";
            if (filtered)
            {
                args.Add(req.space == "all" ? "--ignore-all-space" : req.space == "end" ? "--ignore-space-at-eol" : "--ignore-cr-at-eol");
            }
            if (index) { args.Add("--cached"); }
            bool fresh = work && file.Y == "?";
            if (fresh) {
                args.Add("--no-index");
            }
            args.Add("--");
            if (fresh) { args.Add("/dev/null"); }
            args.Add(file.Path);
            if (!work && !String.IsNullOrEmpty(file.Old)) { args.Add(file.Old); }
            return args;
        }

        private Preview Diff(Request req)
        {
            Entry file = Find(req);
            bool work = req.kind == "work", index = req.kind == "index", past = req.kind == "history";
            var view = new Preview();
            if (file.Conflict) { view.notice = "双击文件或选择“三栏解决冲突”，再核对并应用结果。"; return view; }
            if (!(work || index || past) || (work && !file.Pending) || (index && !file.Staged))
            { throw new InvalidOperationException(Stale); }
            bool filtered = req.space == "all" || req.space == "end" || req.space == "cr";
            if (filtered) { view.notice = "已隐藏部分空白变化。切回原始差异后可进行区块操作和完整审阅。"; }
            string full = null, before = "";
            bool fresh = work && file.Y == "?";
            try
            {
                full = Local(file.Path, true);
                if (fresh && new FileInfo(full).Length > PreviewLimit)
                { view.paged = true; view.notice = "新文件超过 2 MB，可分段阅读原始差异。"; return view; }
                if (work || past) { before = Fingerprint(full); }
            }
            catch (Exception ex)
            {
                view.notice = ex.Message;
                if (fresh) { return view; }
            }
            var args = PatchArgs(req, file);
            var result = git.Exec(args, limit: PreviewLimit);
            if (fresh) { result.Require(0, 1); } else { result.Require(); }
            if (result.Truncated || result.Bytes.Count(b => b == 10) > 24000)
            {
                view.paged = true;
                view.notice = "差异超过 2 MB 或 24,000 行，可分段阅读原始差异。";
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
            view.canRestore = String.IsNullOrEmpty(req.source) && before != "" && (past || (work && !fresh && (file.Y == "M" || file.Y == "D")));
            view.canHunk = !filtered && valid && !past && (work ? file.Y : file.X) == "M" &&
                (index || view.canRestore) && view.text.Contains("\n@@ -") && !view.text.Contains("\nold mode ") &&
                !view.text.Contains(" 160000\n") && !view.text.Contains(" 120000\n") && !view.text.Contains("\ndiff --git ");
            // 忽略区块头的行号，保留上下文与真实增删内容。同一摘要多次命中时执行端会拒绝。
            if (view.canHunk)
            {
                view.blockKeys = view.text.Split(new[] { "\n@@ -" }, StringSplitOptions.None).Skip(1)
                    .Select(section => Git.Digest(section.Substring(section.IndexOf('\n') + 1).TrimEnd('\n'))).ToArray();
            }
            view.canLines = view.canHunk || (!filtered && valid && (fresh && file.X == "?" || index && file.X == "A") &&
                view.text.Contains("\nnew file mode 100") && view.text.Contains("\n@@ -0,0 +") && before != "missing" &&
                !view.text.Contains("\ndiff --git ") && !view.text.Contains("\n+version https://git-lfs.github.com/spec/v1"));
            return view;
        }

        private Preview CheckedPreview(Request req)
        {
            var preview = Diff(req);
            if (String.IsNullOrEmpty(preview.version) || req.version != preview.version)
            { throw new InvalidOperationException("文件内容与预览不一致。请刷新并重新确认差异。"); }
            return preview;
        }

        private sealed class AddedLines
        {
            public string text { get; set; }
            public bool empty { get; set; }
        }

        // 新文件没有旧版本，按选中的新增行建立索引对象，不将临时内容写入工作区。
        private void ApplyAddedLines(Request req, Preview preview)
        {
            Local(req.path, true);
            bool reverse = req.kind == "index";
            var data = Engine.Codec().Deserialize<AddedLines>(Engine.Run(new {
                parser = "addedLines", text = preview.text, keys = req.paths, reverse
            }));
            var mode = preview.text.Contains("\nnew file mode 100755\n") ? "100755" : "100644";
            string[] args;
            if (data.empty && reverse) { args = new[] { "update-index", "--force-remove", "--", req.path }; }
            else
            {
                var write = new List<string> { "hash-object", "-w", "--stdin" };
                if (!reverse) { write.Add("--path=" + req.path); }
                string id = Oid(git.Exec(write, Git.Strict.GetBytes(data.text), write: true).Require().Text.Trim());
                args = new[] { "update-index", "--add", "--cacheinfo", mode, id, req.path };
            }
            Verify(req, true);
            ChangeIndex(req, new[] { Find(req) }, () => git.Write(args));
        }

        private void ApplyHunk(Request req, bool discard)
        {
            Preview preview = CheckedPreview(req);
            if (!discard && req.action == "lines" && preview.canLines && !preview.canHunk)
            { ApplyAddedLines(req, preview); return; }
            if (!preview.canHunk || (discard && req.kind != "work"))
            { throw new InvalidOperationException("仅支持普通 UTF-8 文本修改的区块操作。"); }
            string patch = req.action == "lines"
                ? Engine.Run(new { parser = "lines", text = preview.text, keys = req.paths, reverse = req.kind == "index" })
                : Engine.Run(new { parser = "hunk", text = preview.text, index = req.hunk });
            byte[] bytes = Git.Strict.GetBytes(patch);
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
