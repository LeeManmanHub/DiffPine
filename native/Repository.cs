// 仓库快照和只读历史查询。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace DiffPine
{
    internal sealed class Entry
    {
        public string Path { get; set; }
        public string Old { get; set; }
        public string X { get; set; }
        public string Y { get; set; }
        public bool Conflict { get; set; }
        public bool Staged { get; set; }
        public bool Pending { get; set; }
    }

    internal sealed class ParsedStatus
    {
        public string branch { get; set; }
        public string tracking { get; set; }
        public Entry[] files { get; set; }
    }

    internal sealed class Snapshot
    {
        public string root, name, branch, tracking, head, state, raw, token;
        public string operation = "", mergeHead = "", mergeMessage = "", author = "";
        public Dictionary<string, string> stamps = new Dictionary<string, string>(StringComparer.Ordinal);
        public Dictionary<string, string> indexStamps = new Dictionary<string, string>(StringComparer.Ordinal);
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

        private long reviewBudget;
        private string Stamp(string path)
        {
            try
            {
                var file = new FileInfo(Local(path, false));
                if (!file.Exists) { return "-"; }
                // 对普通源文件比较原始字节，避免仅保存文件就丢失进度，也能发现等长改写。
                if (file.Length <= PreviewLimit && file.Length <= reviewBudget)
                {
                    reviewBudget -= file.Length;
                    try { return Fingerprint(Local(path, true)); }
                    catch (IOException) { /* 其他程序独占文件时按元数据比较。 */ }
                    catch (InvalidOperationException) { /* 目录链接不读取内容。 */ }
                    catch (UnauthorizedAccessException) { /* 没有读取权限时使用文件状态。 */ }
                }
                return file.LastWriteTimeUtc.Ticks + "/" + file.Length;
            }
            catch (Exception) { return "!"; }
        }

        // 快照将 HEAD、暂存对象和文件状态绑定。宿主仅对 Git 实际列出的路径进行写入。
        internal Snapshot Refresh()
        {
            var snap = new Snapshot { root = Root, name = new DirectoryInfo(Root).Name, head = Head(), state = Operation() };
            // 不把身份末尾随时间变化的时间戳纳入快照。提交前重新读取并与确认时的身份核对。
            var identity = git.Exec(new[] { "var", "GIT_AUTHOR_IDENT" });
            if (identity.Code == 0)
            {
                string label = identity.Text.Trim();
                int end = label.LastIndexOf('>');
                if (end >= 0) { snap.author = label.Substring(0, end + 1); }
            }
            string status = git.Read("status", "--porcelain=v1", "-z", "--branch", "--untracked-files=all", "--renames", "--ignore-submodules=none");
            var parsed = Engine.Codec().Deserialize<ParsedStatus>(Engine.Run(new { parser = "status", text = status }));
            snap.branch = parsed.branch;
            snap.tracking = parsed.tracking;
            snap.raw = status.Substring(status.IndexOf('\0') + 1);
            foreach (var entry in parsed.files) { snap.Files[entry.Path] = entry; }
            string delta = git.Read("diff", "--cached", "--raw", "-z", "--no-abbrev", "--no-renames", "--no-ext-diff", "--no-textconv");
            var indexed = new Dictionary<string, string>();
            string[] raw = delta.Split(Git.Zero);
            for (int i = 0; i + 1 < raw.Length; i += 2) { indexed[raw[i + 1]] = raw[i]; }
            reviewBudget = 32L * 1024 * 1024;
            foreach (Entry file in snap.Files.Values)
            {
                string item;
                indexed.TryGetValue(file.Path, out item);
                // 已暂存审阅只跟随 HEAD 与索引两端的对象、模式及重命名来源。
                if (file.Staged && item != null)
                {
                    string prior;
                    indexed.TryGetValue(file.Old ?? "", out prior);
                    snap.indexStamps[file.Path] = Git.Digest(file.X + "\0" + file.Old + "\0" + prior + "\0" + item);
                }
                snap.stamps[file.Path] = Git.Digest(file.X + file.Y + "|" + item + "|" + Stamp(file.Path)).Substring(0, 24);
            }
            // 进行中的操作及冲突各阶段也参与快照校验。外部重新合并后旧窗口不能继续写入。
            string merging = ReadOperation(snap);
            snap.token = Git.Digest(snap.author + "\0" + merging + "\0" + snap.head + "\0" + status + "\0" + delta + "\0" + snap.state + "\0" + String.Join(",", snap.stamps.Values));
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

        // 合并提交统一比较第一个父版本，根提交与空树比较。
        private List<string> TreeArgs(string oid, string source = null)
        {
            var args = new List<string> { "diff-tree", "--root", "-r", "--no-commit-id", "--find-renames", "--no-ext-diff", "--no-textconv" };
            if (!String.IsNullOrEmpty(source)) { args.Add(Oid(source)); }
            else
            {
                string[] parents = Parents(oid);
                if (parents.Length > 0) { args.Add(parents[0]); }
            }
            args.Add(oid);
            return args;
        }

        private object Changed(string oid, string source = null)
        {
            var args = TreeArgs(oid, source);
            args.InsertRange(1, new[] { "--name-status", "-z" });
            string raw = git.Read(args.ToArray());
            var map = new Dictionary<string, Entry>(StringComparer.Ordinal);
            var entries = Engine.Codec().Deserialize<Entry[]>(Engine.Run(new { parser = "changes", text = raw }));
            foreach (var entry in entries) { map[entry.Path] = entry; }
            if (history.Count >= 12) { history.Clear(); }
            history[HistoryKey(oid, source)] = map;
            return new { raw, body = !String.IsNullOrEmpty(source) ? "" : git.Read("show", "--no-patch", "--no-notes", "--format=%b", oid).Trim() };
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

        // 任意版本比较和单次提交的缓存分开，避免右端相同而基线不同时取错路径。
        private static string HistoryKey(string id, string source)
        {
            return String.IsNullOrEmpty(source) ? Oid(id) : Oid(source) + "/" + Oid(id);
        }

        private Entry Find(Request req)
        {
            var files = current.Files;
            if (req.kind == "history")
            {
                string key = HistoryKey(req.oid, req.source);
                if (!history.ContainsKey(key)) { Changed(req.oid, req.source); }
                files = history[key];
            }
            Entry file;
            if (String.IsNullOrEmpty(req.path) || !files.TryGetValue(req.path, out file))
            { throw new InvalidOperationException(Stale); }
            return file;
        }
    }
}
