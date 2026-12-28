// 直接从 Git 未合并索引读取共同祖先、当前侧和传入侧，不依赖冲突标记的名称与格式。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace ZhiLan
{
    internal sealed class ConflictData
    {
        public string path = "", version = "", ancestor = "", left = "", right = "", working = "";
        public string leftName = "", rightName = "", eol = "LF", note = "", draft = "";
        public string leftId = "", rightId = "", baseId = "";
        public bool leftExists, rightExists, baseExists, text, present, marked, bom, remoteSource;
        public List<int[]> leftEdits = new List<int[]>(), rightEdits = new List<int[]>();
        internal string hash;
        internal string[] modes;
        internal int leftStage, rightStage, markerWidth;
    }

    internal sealed partial class Repository
    {
        private const int MaxMergeBytes = 2 * 1024 * 1024;
        private const int MaxMergeLines = 30000;
        private ConflictData lastConflict;

        private string DraftPath(ConflictData data)
        {
            string key = Git.Digest(Root.ToUpperInvariant() + "\0" + data.path + "\0" + data.version);
            return Path.Combine(Git.Data, "MergeDrafts", key + ".json");
        }

        private static bool IsMarked(string text, int width)
        {
            // 单独一行等号可能是 Markdown 标题。只按开头、基线和结尾标志判断。
            return Regex.IsMatch(text, @"(?m)^(?:<{" + width + @",}|>{" + width + @",}|\|{" + width + @",})(?:[ \t]|\r?$)");
        }

        private static string DecodeForEditor(byte[] bytes, out bool bom)
        {
            bom = bytes.Length >= 3 && bytes[0] == 239 && bytes[1] == 187 && bytes[2] == 191;
            if (bytes.Length > MaxMergeBytes || bytes.Contains((byte)0) || bytes.Count(b => b == 10) > MaxMergeLines)
            { throw new NotSupportedException("二进制文件或超出编辑限制，只能选择整份版本。"); }
            int start = bom ? 3 : 0;
            try { return Git.Strict.GetString(bytes, start, bytes.Length - start); }
            catch (DecoderFallbackException) { throw new NotSupportedException("该文件不是 UTF-8 编码，只能选择整份版本。"); }
        }

        // 批量读取三个 Git 对象。按协议头给出的字节数取内容，二进制和缺少末尾换行都不会串行。
        private string[] Versions(string[] ids, bool[] bom)
        {
            string input = String.Join("", ids.Select(id => id == "" ? "" : Oid(id) + "\n"));
            var data = git.Exec(new[] { "cat-file", "--batch" }, Git.Utf8.GetBytes(input),
                limit: 3 * (MaxMergeBytes + 128)).Require();
            const string oversized = "版本超过 2 MB，只能选择整份文件。";
            if (data.Truncated) { throw new NotSupportedException(oversized); }
            var output = new[] { "", "", "" };
            int start = 0;
            for (int i = 0; i < ids.Length; i++)
            {
                if (ids[i] == "") { continue; }
                int end = Array.IndexOf(data.Bytes, (byte)10, start);
                if (end < 0) { throw new InvalidOperationException(Stale); }
                string[] header = Encoding.ASCII.GetString(data.Bytes, start, end - start).Split(' ');
                int count;
                if (header.Length != 3 || header[0] != ids[i] || header[1] != "blob" ||
                    !Int32.TryParse(header[2], out count) || count < 0)
                { throw new InvalidOperationException("读取冲突版本失败，请核对本地 Git 对象。"); }
                if (count > MaxMergeBytes) { throw new NotSupportedException(oversized); }
                start = end + 1;
                if (start + count >= data.Bytes.Length || data.Bytes[start + count] != 10)
                { throw new InvalidOperationException(Stale); }
                var bytes = new byte[count];
                Buffer.BlockCopy(data.Bytes, start, bytes, 0, count);
                output[i] = DecodeForEditor(bytes, out bom[i]);
                start += count + 1;
            }
            return output;
        }

        private static string NormalLines(string text)
        { return text.Replace("\r\n", "\n"); }

        private static int CountLines(string text)
        { return text.Count(c => c == '\n') + (text.Length == 0 || text.EndsWith("\n", StringComparison.Ordinal) ? 0 : 1); }

        // 从其它 Git 客户端开始合并或重开窗口时，只有唯一引用匹配才显示分支名。
        private string IncomingLabel(string source, out bool remote)
        {
            remote = false;
            if (!Regex.IsMatch(source, @"^(?:[a-f0-9]{40}|[a-f0-9]{64})$")) { return "传入分支"; }
            var names = Lines(git.Read("for-each-ref", "--points-at=" + Oid(source), "--format=%(refname)",
                RemotePrefix, LocalPrefix)).Where(s => !s.EndsWith("/HEAD", StringComparison.Ordinal)).ToArray();
            if (names.Length == 1)
            {
                if (names[0].StartsWith(RemotePrefix, StringComparison.Ordinal))
                { remote = true; return names[0].Substring(RemotePrefix.Length); }
                if (names[0].StartsWith(LocalPrefix, StringComparison.Ordinal)) { return names[0].Substring(LocalPrefix.Length); }
            }
            return "传入分支 · " + source.Substring(0, 8);
        }

        // 以共同祖先为坐标系，向 MoonBit 返回零上下文区间，保留空区间对应的插入位置。
        private List<int[]> EditRanges(string from, string to, string oldText, string text)
        {
            var result = new List<int[]>();
            if (from == to || oldText == text) { return result; }
            if (from == "" || to == "")
            {
                result.Add(new[] { 0, CountLines(oldText), 0, CountLines(text) });
                return result;
            }
            var args = new[] { "diff", "--text", "--no-color", "--no-ext-diff", "--no-textconv", "--no-renames",
                "--unified=0", "--inter-hunk-context=0", "--ignore-cr-at-eol",
                "--output-indicator-new=+", "--output-indicator-old=-", "--output-indicator-context= ", Oid(from), Oid(to), "--" };
            var raw = git.Read(args);
            foreach (Match match in Regex.Matches(raw, @"(?m)^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@"))
            {
                int a = Int32.Parse(match.Groups[1].Value), b = Int32.Parse(match.Groups[3].Value);
                int n = match.Groups[2].Success ? Int32.Parse(match.Groups[2].Value) : 1;
                int m = match.Groups[4].Success ? Int32.Parse(match.Groups[4].Value) : 1;
                result.Add(new[] { n == 0 ? a : a - 1, n, m == 0 ? b : b - 1, m });
            }
            if (result.Count == 0) { result.Add(new[] { 0, CountLines(oldText), 0, CountLines(text) }); }
            if (result.Count > 2500) { throw new NotSupportedException("改动区块过多，请选择整份文件。"); }
            return result;
        }

        private ConflictData ReadConflict(Request req, bool verified = false)
        {
            if (!verified) { VerifyMerge(req); }
            var file = Find(req);
            if (!file.Conflict) { throw new InvalidOperationException("该文件没有尚待解决的冲突。"); }
            string full = Local(file.Path, true);
            var data = new ConflictData { path = file.Path, hash = Fingerprint(full), markerWidth = 7 };
            string stages;
            if (!current.Stages.TryGetValue(file.Path, out stages)) { throw new InvalidOperationException(Stale); }
            string attrs = git.Read("check-attr", "-z", "working-tree-encoding", "conflict-marker-size", "filter", "diff", "merge", "--", file.Path);
            data.version = Git.Digest(current.head + "\0" + current.operation + "\0" + current.mergeHead + "\0" + stages + "\0" + data.hash + "\0" + attrs);
            // 保存与应用前已重读完整快照、属性、文件哈希。版本完全相同时复用原始对象和分块。
            if (req.action != "conflict" && lastConflict != null && lastConflict.path == data.path &&
                lastConflict.version == data.version) { return lastConflict; }
            var ids = new[] { "", "", "", "" };
            var modes = new[] { "", "", "", "" };
            foreach (string value in stages.Split(Git.Zero, StringSplitOptions.RemoveEmptyEntries))
            {
                int tab = value.IndexOf('\t');
                if (tab < 0 || value.Substring(tab + 1) != file.Path) { throw new InvalidOperationException(Stale); }
                var fields = value.Substring(0, tab).Split(' ');
                if (fields.Length != 3 || !Regex.IsMatch(fields[2], "^[123]$")) { throw new InvalidOperationException(Stale); }
                if (fields[0] != "100644" && fields[0] != "100755")
                { throw new InvalidOperationException("符号链接或子模块冲突需要在 Git 中单独处理。"); }
                int i = Int32.Parse(fields[2]);
                ids[i] = Oid(fields[1]);
                modes[i] = fields[0];
            }
            if (stages == "") { throw new InvalidOperationException(Stale); }
            bool reverse = current.operation == "rebase";
            data.modes = modes;
            data.leftStage = reverse ? 3 : 2;
            data.rightStage = reverse ? 2 : 3;
            data.baseId = ids[1]; data.leftId = ids[data.leftStage]; data.rightId = ids[data.rightStage];
            data.leftExists = data.leftId != ""; data.rightExists = data.rightId != ""; data.baseExists = data.baseId != "";
            data.present = data.hash != "missing";
            data.leftName = reverse ? "正在重放的本地提交" : current.branch;
            data.rightName = reverse ? "变基目标" : current.operation == "index" ? "传入修改" :
                current.operation == "cherry-pick" ? "拣选提交" : current.operation == "revert" ? "反向改动" : "传入分支";
            if (!reverse && startedMerge != null && startedMerge.tip == current.mergeHead && startedMerge.original == current.head)
            {
                data.remoteSource = startedMerge.direction != "local";
                data.rightName = data.remoteSource ? startedMerge.remote + "/" + startedMerge.target : startedMerge.target;
            }
            else if (current.operation == "merge") { data.rightName = IncomingLabel(current.mergeHead, out data.remoteSource); }
            else if (current.mergeHead.Length >= 8 && !reverse) { data.rightName += " · " + current.mergeHead.Substring(0, 8); }
            try
            {
                var pairs = attrs.Split(Git.Zero);
                for (int i = 0; i + 2 < pairs.Length; i += 3)
                {
                    string name = pairs[i + 1], value = pairs[i + 2];
                    if (value == "unspecified") { continue; }
                    int width;
                    if (name == "conflict-marker-size" && Int32.TryParse(value, out width) && width > 0 && width < 10000)
                    { data.markerWidth = width; }
                    if ((name == "working-tree-encoding" || name == "filter") && value != "unset" ||
                        (name == "merge" || name == "diff") && (value == "unset" || value == "binary"))
                    { throw new NotSupportedException("文件设有编码过滤器或二进制属性，只能选择整份版本。"); }
                }
                if (data.leftExists && data.rightExists && modes[2] != modes[3])
                { throw new NotSupportedException("两侧文件模式不同，请选择要保留的完整版本。"); }
                if (data.present && new FileInfo(full).Length > MaxMergeBytes)
                { throw new NotSupportedException("工作区文件超过 2 MB，只能选择整份版本。"); }
                var flags = new bool[3];
                string[] versions = Versions(new[] { data.baseId, data.leftId, data.rightId }, flags);
                string original = versions[0], left = versions[1], right = versions[2];
                bool bom = false;
                string disk = data.present ? DecodeForEditor(File.ReadAllBytes(full), out bom) : "";
                data.bom = data.present ? bom : data.leftExists ? flags[1] : flags[2];
                string baseline = disk != "" ? disk : left != "" ? left : right;
                if (baseline.Contains("\r\n")) { data.eol = "CRLF"; }
                data.working = NormalLines(disk);
                data.ancestor = NormalLines(original); data.left = NormalLines(left); data.right = NormalLines(right);
                if (new[] { data.working, data.ancestor, data.left, data.right }.Any(t => t.Contains("\r")))
                { throw new NotSupportedException("检测到不支持的回车格式，请选择整份文件。"); }
                data.marked = IsMarked(data.working, data.markerWidth);
                data.leftEdits = EditRanges(data.baseId, data.leftId, data.ancestor, data.left);
                data.rightEdits = EditRanges(data.baseId, data.rightId, data.ancestor, data.right);
                data.text = true;
                if (!data.leftExists || !data.rightExists) { data.note = "一侧已删除文件。可保留另一侧、编辑结果或明确选择删除。"; }
                string draft = DraftPath(data);
                if (File.Exists(draft) && new FileInfo(draft).Length <= 12 * 1024 * 1024)
                { data.draft = File.ReadAllText(draft, Git.Utf8); }
            }
            catch (NotSupportedException ex) { data.text = false; data.note = ex.Message; }
            if (Fingerprint(full) != data.hash) { throw new InvalidOperationException(Stale); }
            lastConflict = data;
            return data;
        }

        // 以同目录临时文件替换目标，写盘中断时原文件仍然完整。
        private static void ReplaceBytes(string path, byte[] bytes)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string temp = Path.Combine(Path.GetDirectoryName(path), ".zhilan-" + Guid.NewGuid().ToString("N") + ".tmp");
            try
            {
                File.WriteAllBytes(temp, bytes);
                if (File.Exists(path)) { File.Replace(temp, path, null); }
                else { File.Move(temp, path); }
            }
            finally { if (File.Exists(temp)) { File.Delete(temp); } }
        }

        private object SaveMergeDraft(Request req)
        {
            var data = ReadConflict(req);
            if (data.version != req.version || !data.text) { throw new InvalidOperationException(Stale); }
            if (String.IsNullOrWhiteSpace(req.message) || Git.Strict.GetByteCount(req.message) > 12 * 1024 * 1024)
            { throw new InvalidOperationException("草稿超过本地保存限制，当前编辑仍保留在窗口内。"); }
            string draft = DraftPath(data);
            byte[] content = Git.Strict.GetBytes(req.message);
            if (req.kind == "prepare")
            {
                // 批量预填不覆盖另一窗口刚写好的手工草稿。
                Directory.CreateDirectory(Path.GetDirectoryName(draft));
                string temp = draft + "." + Guid.NewGuid().ToString("N") + ".tmp";
                try
                {
                    File.WriteAllBytes(temp, content);
                    if (File.Exists(draft)) { throw new InvalidOperationException("发现更新的本机草稿，已停止预填。"); }
                    File.Move(temp, draft);
                }
                finally { if (File.Exists(temp)) { File.Delete(temp); } }
            }
            else { ReplaceBytes(draft, content); }
            return new { notice = "已在本机保存合并草稿，尚未更改工作区" };
        }
    }
}
