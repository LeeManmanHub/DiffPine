// 本地检查点仅存放在应用数据目录。Git 索引、分支引用和工作树保持独立。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace DiffPine
{
    internal sealed class Point
    {
        public string id, name, branch, date;
        public string[] exclusions;
        public Dictionary<string, string> entries = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    }

    internal sealed partial class Repository
    {
        private string PointRoot { get { return Path.Combine(Git.Data, "Checkpoints", Git.Digest(Root.ToUpperInvariant())); } }
        private Point sourcePoint, targetPoint;
        private string comparison;
        private string[] changedPaths;

        private string PointDir(string id)
        {
            if (!Regex.IsMatch(id ?? "", @"\A[0-9a-f]{32}\z")) { throw new InvalidOperationException("检查点编号无效。"); }
            string dir = Path.Combine(PointRoot, id);
            if (Directory.Exists(dir) && (File.GetAttributes(dir) & FileAttributes.ReparsePoint) != 0)
            { throw new InvalidOperationException("检查点目录不能是链接。"); }
            return dir;
        }

        private Point ReadPoint(string id)
        {
            var point = Engine.Codec().Deserialize<Point>(File.ReadAllText(Path.Combine(PointDir(id), "point.json"), Git.Strict));
            if (point == null || point.id != id || point.entries == null || point.exclusions == null)
            { throw new InvalidOperationException("检查点已损坏。"); }
            point.entries = new Dictionary<string, string>(point.entries, StringComparer.OrdinalIgnoreCase);
            return point;
        }

        private long PointSize(string dir)
        {
            return new DirectoryInfo(dir).EnumerateFiles().Sum(f => f.Length);
        }

        private object PointList()
        {
            var items = new List<object>();
            long size = 0;
            if (Directory.Exists(PointRoot))
            {
                foreach (var dir in Directory.EnumerateDirectories(PointRoot))
                {
                    string id = Path.GetFileName(dir);
                    if (!File.Exists(Path.Combine(dir, "point.json"))) { continue; }
                    var item = ReadPoint(id);
                    long bytes = PointSize(dir);
                    items.Add(new { id, item.name, item.branch, item.date, count = item.entries.Count, bytes });
                    size += bytes;
                }
            }
            return new { items, bytes = size };
        }

        // 仅删除本程序创建的清单与内容文件。不递归，不跟随目录链接。
        private void DeletePoint(string id)
        {
            var dir = PointDir(id);
            foreach (var file in Directory.GetFiles(dir))
            {
                if (Regex.IsMatch(Path.GetFileName(file), @"\A(?:[a-fA-F0-9]{64}\.bin|point\.json)\z")) { File.Delete(file); }
            }
            if (!Directory.EnumerateFileSystemEntries(dir).Any()) { Directory.Delete(dir); }
            comparison = null;
        }

        private static bool Excluded(string path, string[] exclusions)
        {
            return exclusions.Any(s => s.Length > 0 && path.IndexOf(s, StringComparison.OrdinalIgnoreCase) >= 0);
        }

        // 包含已跟踪和未忽略的新文件。只记录实际存在的普通文件，不遍历仓库目录或链接。
        private Point ScanPoint(string[] exclusions, string id, long remaining)
        {
            if (PointRoot.StartsWith(Root.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase))
            { throw new InvalidOperationException("请勿在含应用数据的父目录上创建检查点。"); }
            var item = new Point { id = id, branch = current.branch, exclusions = exclusions,
                date = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds().ToString() };
            string raw = git.Read("ls-files", "--cached", "--others", "--exclude-standard", "-z");
            foreach (string path in raw.Split(Git.Zero, StringSplitOptions.RemoveEmptyEntries).Distinct())
            {
                if (Excluded(path, exclusions)) { continue; }
                string full = Local(path, true);
                if (!File.Exists(full)) { continue; }
                if (item.entries.Count >= 50000 || item.entries.ContainsKey(path))
                { throw new InvalidOperationException("文件超过五万或路径大小写冲突，请缩小检查点范围。"); }
                var length = new FileInfo(full).Length;
                if (length > BackupLimit || remaining < length)
                { throw new InvalidOperationException("超过检查点容量或单文件 128 MB 限制，请排除大文件或清理旧记录。"); }
                string key = Fingerprint(full);
                if (key == "missing") { throw new InvalidOperationException(Stale); }
                item.entries.Add(path, key);
                if (id != "")
                {
                    var dest = Path.Combine(PointDir(id), key + ".bin");
                    if (!File.Exists(dest))
                    {
                        File.Copy(full, dest);
                        if (Fingerprint(dest) != key) { throw new InvalidOperationException(Stale); }
                        remaining -= length;
                    }
                }
            }
            return item;
        }

        private object CreatePoint(Request req)
        {
            Verify(req, true);
            if (req.context < 16 || req.context > 2048 || String.IsNullOrWhiteSpace(req.message) || req.message.Length > 80)
            { throw new InvalidOperationException("请输入名称与 16–2048 MB 容量。"); }
            Directory.CreateDirectory(PointRoot);
            long quota = req.context * 1048576L;
            long available = quota - Directory.GetDirectories(PointRoot).Sum(folder => PointSize(folder));
            string id = Guid.NewGuid().ToString("N"), dir = PointDir(id);
            Directory.CreateDirectory(dir);
            try
            {
                var item = ScanPoint(req.paths ?? new string[0], id, available);
                item.name = req.message;
                Verify(req, true);
                File.WriteAllText(Path.Combine(dir, "point.json"), Engine.Codec().Serialize(item), Git.Utf8);
                if (PointSize(dir) > available) { throw new InvalidOperationException("检查点容量不足，请清理旧记录。"); }
            }
            catch { DeletePoint(id); throw; }
            return PointList();
        }

        private static string PointHash(Point p, string path)
        {
            string value;
            return p.entries.TryGetValue(path, out value) ? value : "missing";
        }

        private object ComparePoints(Request req)
        {
            comparison = null;
            sourcePoint = ReadPoint(req.source);
            targetPoint = String.IsNullOrEmpty(req.target) ? ScanPoint(sourcePoint.exclusions, "", long.MaxValue) : ReadPoint(req.target);
            changedPaths = sourcePoint.entries.Keys.Union(targetPoint.entries.Keys, StringComparer.OrdinalIgnoreCase)
                .Where(p => !Excluded(p, sourcePoint.exclusions) && !Excluded(p, targetPoint.exclusions)
                    && PointHash(sourcePoint, p) != PointHash(targetPoint, p)).OrderBy(p => p).ToArray();
            comparison = Guid.NewGuid().ToString("N");
            return new { ticket = comparison, items = changedPaths.Select(p => new { path = p,
                kind = !sourcePoint.entries.ContainsKey(p) ? "A" : !targetPoint.entries.ContainsKey(p) ? "D" : "M" }).ToArray() };
        }

        private string PointFile(Point point, string path)
        {
            string hash = PointHash(point, path);
            if (hash == "missing")
            {
                if (point.id == "" && Fingerprint(Local(path, true)) != hash) { throw new InvalidOperationException(Stale); }
                return "/dev/null";
            }
            if (!Regex.IsMatch(hash, @"\A[a-fA-F0-9]{64}\z")) { throw new InvalidOperationException("检查点内容无效。"); }
            string file = point.id == "" ? Local(path, true) : Path.Combine(PointDir(point.id), hash + ".bin");
            if (Fingerprint(file) != hash) { throw new InvalidOperationException(Stale); }
            return file;
        }

        private void RequirePoint(Request req, string path)
        {
            if (comparison == null || req.ticket != comparison || !changedPaths.Contains(path)) { throw new InvalidOperationException(Stale); }
        }

        private Preview PointDiff(Request req)
        {
            RequirePoint(req, req.path);
            string left = PointFile(sourcePoint, req.path), right = PointFile(targetPoint, req.path);
            var result = git.Exec(new[] { "diff", "--no-index", "--no-ext-diff", "--no-color", "--no-textconv",
                "--unified=3", "--", left, right }, limit: PreviewLimit).Require(0, 1);
            var view = new Preview { canRestore = targetPoint.id == "" };
            if (result.Truncated || result.Bytes.Count(b => b == 10) > 24000) { view.notice = "差异过大，仅支持整文件恢复。"; return view; }
            try { view.text = Git.Strict.GetString(result.Bytes); }
            catch (System.Text.DecoderFallbackException) { view.notice = "非 UTF-8，仅支持整文件恢复。"; return view; }
            view.canHunk = view.canRestore && left != "/dev/null" && right != "/dev/null" &&
                new FileInfo(left).Length <= PreviewLimit && new FileInfo(right).Length <= PreviewLimit && view.text.Contains("\n@@ ");
            view.version = Git.Digest(view.text);
            return view;
        }

        // 先核对整个批次并备份，再逐个复核、替换。块操作只接受原始预览编号。
        private string RestorePoint(Request req)
        {
            var paths = (req.paths ?? new string[0]).Distinct().ToArray();
            if (paths.Length == 0 || targetPoint == null || targetPoint.id != "" || (req.kind == "block" && paths.Length != 1))
            { throw new InvalidOperationException(Stale); }
            var backups = new List<Recovery>();
            byte[] block = null;
            foreach (var path in paths)
            {
                RequirePoint(req, path);
                var left = PointFile(sourcePoint, path);
                var right = PointFile(targetPoint, path);
                if (left == "/dev/null" && !req.confirmDelete) { throw new InvalidOperationException("需要确认移除新增文件。"); }
                if (req.kind == "block")
                {
                    var view = PointDiff(req);
                    if (req.path != path || !view.canHunk || req.version != view.version) { throw new InvalidOperationException(Stale); }
                    block = Git.Strict.GetBytes(Engine.Run(new { parser = "pointBlock", patch = view.text,
                        saved = Git.Strict.GetString(File.ReadAllBytes(left)), live = Git.Strict.GetString(File.ReadAllBytes(right)), index = req.hunk }));
                }
                backups.Add(PrepareFileBackup(path, "恢复检查点", () => Fingerprint(Local(path, true)) == PointHash(targetPoint, path)));
            }
            Verify(req, true);
            comparison = null;
            int written = 0;
            try
            {
                foreach (var record in backups)
                {
                    var path = record.path;
                    string dest = Local(path, true), from = PointFile(sourcePoint, path);
                    PointFile(targetPoint, path);
                    if (from == "/dev/null") { File.Delete(dest); }
                    else
                    {
                        Directory.CreateDirectory(Path.GetDirectoryName(dest));
                        string temp = dest + "." + Guid.NewGuid().ToString("N") + ".tmp";
                        try
                        {
                            if (block != null) { File.WriteAllBytes(temp, block); }
                            else { File.Copy(from, temp); if (Fingerprint(temp) != PointHash(sourcePoint, path)) { throw new InvalidOperationException(Stale); } }
                            PointFile(targetPoint, path);
                            if (record.before == "missing") { File.Move(temp, dest); }
                            else { File.Replace(temp, dest, null); }
                        }
                        finally { if (File.Exists(temp)) { File.Delete(temp); } }
                    }
                    written++;
                    CompleteFileBackup(record);
                }
            }
            catch (Exception ex) { throw new InvalidOperationException("已恢复 " + written + " 个文件后中止，请刷新并检查恢复记录。" + ex.Message); }
            return "已恢复 " + written + " 个文件，暂存区不变";
        }
    }
}
