// 仓库快照和只读历史查询。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace ZhiLan
{
    internal sealed class Entry
    {
        internal string Path, Old, X, Y;
        internal bool Conflict { get { return (X + Y).Contains("U") || X + Y == "AA" || X + Y == "DD"; } }
        internal bool Staged { get { return !Conflict && X != " " && X != "?"; } }
        internal bool Pending { get { return !Conflict && Y != " "; } }

        internal IEnumerable<string> Pair()
        {
            yield return Path;
            if (!String.IsNullOrEmpty(Old) && (X == "R" || Y == "R")) { yield return Old; }
        }
    }

    internal sealed class Snapshot
    {
        public string root, name, branch, tracking, head, state, raw, token;
        public string operation = "", mergeHead = "", mergeMessage = "";
        public Dictionary<string, string> stamps = new Dictionary<string, string>(StringComparer.Ordinal);
        internal readonly Dictionary<string, Entry> Files = new Dictionary<string, Entry>(StringComparer.Ordinal);
        internal readonly Dictionary<string, string> Stages = new Dictionary<string, string>(StringComparer.Ordinal);
    }

    internal sealed partial class Repository
    {
        internal readonly string Root;
        private readonly Git git;
        private readonly string gitDir;
        private Snapshot current;
        private readonly Dictionary<string, Dictionary<string, Entry>> history = new Dictionary<string, Dictionary<string, Entry>>();
        private const string Stale = "项目已经改变。请刷新后重新检查文件，再执行操作。";

        // 允许打开仓库内的子目录，统一以工作区根为边界。禁止裸仓库。
        internal Repository(string location)
        {
            if (String.IsNullOrWhiteSpace(location)) { throw new InvalidOperationException("请选择本地项目目录。"); }
            string dir = Path.GetFullPath(location.Trim().Trim('"'));
            if (File.Exists(dir)) { dir = Path.GetDirectoryName(dir); }
            if (!Directory.Exists(dir)) { throw new InvalidOperationException("找不到项目目录，请确认路径或盘符。"); }
            var check = new Git(dir).Exec(new[] { "rev-parse", "--show-toplevel" });
            if (check.Code != 0)
            {
                if (check.Error.Contains("dubious ownership")) { check.Require(); }
                throw new InvalidOperationException("这个目录没有可用的 Git 工作区，请选择已初始化或克隆的项目。");
            }
            Root = Path.GetFullPath(check.Text.TrimEnd('\r', '\n'));
            git = new Git(Root);
            gitDir = Path.GetFullPath(git.Read("rev-parse", "--absolute-git-dir").TrimEnd('\r', '\n'));
        }

        private string Head()
        {
            return git.Exec(new[] { "rev-parse", "--verify", "--quiet", "HEAD" }).Require(0, 1).Text.Trim();
        }

        private string Operation()
        {
            var checks = new Dictionary<string, string> {
                {"MERGE_HEAD","合并中"}, {"rebase-apply","变基中"}, {"rebase-merge","变基中"},
                {"CHERRY_PICK_HEAD","拣选中"}, {"REVERT_HEAD","还原中"}, {"sequencer","序列操作中"},
                {"BISECT_START","二分定位中"}, {"index.lock","索引被占用"}
            };
            foreach (var item in checks)
            {
                string path = Path.Combine(gitDir, item.Key);
                if (File.Exists(path) || Directory.Exists(path)) { return item.Value; }
            }
            return "";
        }

        // Git 返回的相对路径也需限制在本仓库，禁止写入元数据、符号链接及目录联接。
        private string Local(string path, bool writable)
        {
            if (String.IsNullOrEmpty(path) || path.IndexOfAny(new[] { '\\', ':', '\0' }) >= 0 || Path.IsPathRooted(path))
            { throw new InvalidOperationException("文件路径无效。"); }
            var full = Root;
            foreach (string part in path.Split('/'))
            {
                if (part.Length == 0 || part == "." || part == ".." || part.EndsWith(" ", StringComparison.Ordinal) ||
                    part.EndsWith(".", StringComparison.Ordinal) || String.Equals(part, ".git", StringComparison.OrdinalIgnoreCase))
                { throw new InvalidOperationException("不支持该 Windows 路径。"); }
                full = Path.Combine(full, part);
                if (writable)
                {
                    try
                    {
                        if ((File.GetAttributes(full) & FileAttributes.ReparsePoint) != 0)
                        { throw new InvalidOperationException("链接文件或目录不能直接修改，请在项目中单独处理。"); }
                    }
                    catch (FileNotFoundException) { }
                    catch (DirectoryNotFoundException) { }
                }
            }
            if (writable && Directory.Exists(full)) { throw new InvalidOperationException("子模块或目录不能作为单个文件修改。"); }
            return full;
        }

        private string Stamp(string path)
        {
            try
            {
                var file = new FileInfo(Local(path, false));
                return file.Exists ? file.LastWriteTimeUtc.Ticks + "/" + file.Length : "-";
            }
            catch (Exception) { return "!"; }
        }

        // 快照将 HEAD、暂存对象和文件状态绑定。宿主仅对 Git 实际列出的路径进行写入。
        internal Snapshot Refresh()
        {
            var snap = new Snapshot { root = Root, name = new DirectoryInfo(Root).Name, head = Head(), state = Operation() };
            string status = git.Read("status", "--porcelain=v1", "-z", "--branch", "--untracked-files=all", "--renames", "--ignore-submodules=none");
            int end = status.IndexOf('\0');
            if (end < 3) { throw new InvalidOperationException("无法解析 Git 工作区状态。"); }
            string first = status.Substring(3, end - 3).Replace("No commits yet on ", "").Replace("Initial commit on ", "");
            int divider = first.IndexOf("...", StringComparison.Ordinal);
            snap.branch = divider >= 0 ? first.Substring(0, divider) : first;
            if (first.StartsWith("HEAD (", StringComparison.Ordinal)) { snap.branch = "分离 HEAD"; }
            snap.tracking = divider >= 0 ? first.Substring(divider + 3) : "";
            snap.raw = status.Substring(end + 1);
            var fields = snap.raw.Split(Git.Zero);
            for (int i = 0; i < fields.Length; i++)
            {
                string line = fields[i];
                if (line.Length < 4) { continue; }
                var entry = new Entry { X = line.Substring(0, 1), Y = line.Substring(1, 1), Path = line.Substring(3), Old = "" };
                if ("RC".Contains(entry.X) || "RC".Contains(entry.Y)) { entry.Old = fields[++i]; }
                // git rm --cached 后，同一路径会同时出现在索引删除和未跟踪列表里。
                Entry previous;
                if (entry.X == "?" && snap.Files.TryGetValue(entry.Path, out previous) && previous.X == "D")
                { previous.Y = "?"; continue; }
                snap.Files[entry.Path] = entry;
            }
            string delta = git.Read("diff", "--cached", "--raw", "-z", "--no-abbrev", "--no-renames", "--no-ext-diff", "--no-textconv");
            var indexed = new Dictionary<string, string>();
            string[] raw = delta.Split(Git.Zero);
            for (int i = 0; i + 1 < raw.Length; i += 2) { indexed[raw[i + 1]] = raw[i]; }
            foreach (Entry file in snap.Files.Values)
            {
                string item;
                indexed.TryGetValue(file.Path, out item);
                snap.stamps[file.Path] = Git.Digest(file.X + file.Y + "|" + item + "|" + Stamp(file.Path)).Substring(0, 24);
            }
            // 进行中的操作及冲突各阶段也参与快照校验。外部重新合并后旧窗口不能继续写入。
            string merging = ReadOperation(snap);
            snap.token = Git.Digest(merging + "\0" + snap.head + "\0" + status + "\0" + delta + "\0" + snap.state + "\0" + String.Join(",", snap.stamps.Values));
            current = snap;
            return snap;
        }

        private Snapshot Verify(Request req, bool fresh)
        {
            var value = fresh ? Refresh() : current;
            if (value == null || req.repo != Root || req.token != value.token) { throw new InvalidOperationException(Stale); }
            if (fresh && (value.state != "" || value.Files.Values.Any(f => f.Conflict)))
            { throw new InvalidOperationException("仓库有进行中的 Git 操作，请先处理冲突或完成当前操作。"); }
            return value;
        }

        private static string Oid(string value)
        {
            if (value == null || !Regex.IsMatch(value, @"\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z"))
            { throw new InvalidOperationException("提交编号不完整。"); }
            return value;
        }

        private string[] Parents(string oid)
        {
            return git.Read("rev-list", "--parents", "-n", "1", Oid(oid)).Trim().Split(' ').Skip(1).ToArray();
        }

        // 历史分页以请求时的 HEAD 为锚点，避免新提交令相邻页错位。
        private object Log(Request req)
        {
            if (current.head == "") { return new { raw = "" }; }
            var args = new List<string> { "log", "-z", "--max-count=80", "--skip=" + Math.Max(0, req.skip),
                "--format=%H%x00%P%x00%an%x00%at000%x00%s", "--no-show-signature", "--no-notes" };
            var query = (req.query ?? "").Trim();
            string at = current.head;
            if (Regex.IsMatch(query, @"\A[0-9a-fA-F]{7,64}\z"))
            {
                var rev = git.Exec(new[] { "rev-parse", "--verify", "--quiet", query + "^{commit}" });
                if (rev.Code == 0 && git.Exec(new[] { "merge-base", "--is-ancestor", rev.Text.Trim(), at }).Code == 0)
                { at = rev.Text.Trim(); }
                else { return new { raw = "" }; }
            }
            else if (query.Length > 0)
            {
                args.Add("--fixed-strings");
                args.Add("--regexp-ignore-case");
                args.Add(query.StartsWith("@", StringComparison.Ordinal) ? "--author=" + query.Substring(1) : "--grep=" + query);
            }
            bool file = !String.IsNullOrEmpty(req.path);
            if (file) { Local(req.path, false); args.Add("--follow"); }
            args.Add(at);
            args.Add("--");
            if (file) { args.Add(req.path); }
            return new { raw = git.Read(args.ToArray()) };
        }

        // 合并提交统一比较第一个父版本，根提交与空树比较。
        private List<string> TreeArgs(string oid)
        {
            var args = new List<string> { "diff-tree", "--root", "-r", "--no-commit-id", "--find-renames", "--no-ext-diff", "--no-textconv" };
            string[] parents = Parents(oid);
            if (parents.Length > 0) { args.Add(parents[0]); }
            args.Add(oid);
            return args;
        }

        private object Changed(string oid)
        {
            var args = TreeArgs(oid);
            args.InsertRange(1, new[] { "--name-status", "-z" });
            string raw = git.Read(args.ToArray());
            var map = new Dictionary<string, Entry>(StringComparer.Ordinal);
            var fields = raw.Split(Git.Zero);
            for (int i = 0; i + 1 < fields.Length; )
            {
                string x = fields[i++].Substring(0, 1);
                string old = x == "R" || x == "C" ? fields[i++] : "";
                string path = fields[i++];
                map[path] = new Entry { Path = path, Old = old, X = x, Y = " " };
            }
            if (history.Count >= 12) { history.Clear(); }
            history[oid] = map;
            return new { raw, body = git.Read("show", "--no-patch", "--no-notes", "--format=%b", oid).Trim() };
        }

        // 定位选中的文件，不执行目标。已删除文件定位到最近仍存在的上级目录。
        internal string RevealArguments(Request req)
        {
            Verify(req, false);
            string full = Local(Find(req).Path, false);
            if (File.Exists(full)) { return "/select," + Git.Arg(full); }
            while (!Directory.Exists(full) && !String.Equals(full, Root, StringComparison.OrdinalIgnoreCase))
            { full = Path.GetDirectoryName(full); }
            return Git.Arg(full);
        }

        private Entry Find(Request req)
        {
            var files = current.Files;
            if (req.kind == "history")
            {
                if (!history.ContainsKey(Oid(req.oid))) { Changed(req.oid); }
                files = history[req.oid];
            }
            Entry file;
            if (String.IsNullOrEmpty(req.path) || !files.TryGetValue(req.path, out file))
            { throw new InvalidOperationException(Stale); }
            return file;
        }
    }
}
