// 本机恢复记录。每次工作区覆盖前保存原始字节，恢复前校验覆盖后的内容。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace DiffPine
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
        public bool index { get; set; }
        public string tree { get; set; }
        public string head { get; set; }
        public string other { get; set; }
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
            PreserveFile(req.path, label, () => CheckedPreview(req).canRestore, change);
        }

        // 回滚、冲突覆盖和中止合并共用原始字节备份，调用方负责校验预览版本。
        private void PreserveFile(string path, string label, Func<bool> verify, Action change)
        {
            var entry = PrepareFileBackup(path, label, verify);
            change();
            CompleteFileBackup(entry);
        }

        private Recovery PrepareFileBackup(string path, string label, Func<bool> verify)
        {
            var file = Local(path, true);
            var now = DateTime.Now;
            var entry = new Recovery {
                ticket = now.ToString("yyyyMMddHHmmssfff") + "-" + Guid.NewGuid().ToString("N").Substring(0, 12),
                path = path, date = new DateTimeOffset(now).ToUnixTimeMilliseconds().ToString(), label = label,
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
            if (!verify() || entry.before != Fingerprint(file)) { throw new InvalidOperationException(Stale); }
            SaveRecord(entry);
            return entry;
        }

        private void CompleteFileBackup(Recovery entry)
        {
            entry.after = Fingerprint(Local(entry.path, true));
            SaveRecord(entry);
        }

        // 先备份受影响的磁盘和暂存版本，最后一次校验后才按 MoonBit 计划写入。@author liy
        private void ApplyRollback(Request req, Invocation plan)
        {
            var entry = current.Files[req.path];
            string file = Local(req.path, true);
            bool remove = plan.target == "delete";
            if (remove != req.confirmDelete || Fingerprint(file) != plan.input) { throw new InvalidOperationException(Stale); }
            // 删除文件的磁盘内容已经不存在，写回前还需确认目标版本也在自动恢复的大小限制内。
            if (plan.target == "restore" && Int64.Parse(git.Read("cat-file", "-s", Oid(current.head) + ":" + req.path).Trim()) > BackupLimit)
            { throw new InvalidOperationException("目标版本超过 128 MB，已取消回滚。"); }
            var copy = plan.target == "keep" ? null : PrepareFileBackup(req.path,
                remove ? "回滚新增并删除本地文件" : "回滚文件", () => Fingerprint(file) == plan.input);
            ChangeIndex(req, new[] { entry }, () => {
                Verify(req, true);
                if (Fingerprint(Local(req.path, true)) != plan.input) { throw new InvalidOperationException(Stale); }
                // 已暂存新增、随后又从磁盘删除时，保留选项需要先取回索引中的唯一版本。
                if (plan.target == "recover-new")
                {
                    git.Write(new[] { "restore", "--worktree", "--", req.path });
                }
                if (plan.args.Length > 0) { git.Write(plan.args); }
                if (remove)
                {
                    if (Fingerprint(Local(req.path, true)) != copy.before)
                    { throw new InvalidOperationException("本地文件已变化，已保留新内容，请刷新检查暂存状态。"); }
                    File.Delete(file);
                }
                if (copy != null) { CompleteFileBackup(copy); }
            });
        }

        // 一份部分暂存的文件可能同时有 HEAD、暂存、工作区三个不同版本。
        // 在覆盖暂存区之前，保留原索引树和独立的原始内容，防止中间版本丢失。
        private void ChangeIndex(Request req, IEnumerable<Entry> selected, Action change)
        {
            var mixed = selected.Where(f => f.Staged && f.Pending && f.X != "D").ToArray();
            if (mixed.Length == 0) { change(); return; }
            string tree = git.Exec(new[] { "write-tree" }, write: true).Require().Text.Trim();
            var backups = new List<Recovery>();
            foreach (var file in mixed)
            {
                Local(file.Path, true);
                string mode = git.Read("ls-tree", "-z", tree, "--", file.Path);
                if (!mode.StartsWith("100644 blob ", StringComparison.Ordinal) && !mode.StartsWith("100755 blob ", StringComparison.Ordinal))
                { throw new InvalidOperationException("无法安全备份此暂存对象，已停止操作。"); }
                var blob = git.Exec(new[] { "cat-file", "blob", tree + ":" + file.Path }, limit: BackupLimit).Require();
                if (blob.Truncated) { throw new InvalidOperationException("部分暂存的文件超过 128 MB，未覆盖暂存版本。"); }
                var now = DateTime.Now;
                var item = new Recovery {
                    ticket = now.ToString("yyyyMMddHHmmssfff") + "-" + Guid.NewGuid().ToString("N").Substring(0, 12),
                    path = file.Path, date = new DateTimeOffset(now).ToUnixTimeMilliseconds().ToString(), label = "暂存区版本",
                    before = Git.Digest(blob.Bytes), after = "", index = true, head = current.head, tree = tree,
                    other = file.X == "R" ? file.Old : ""
                };
                string dir = BackupDir(item.ticket);
                Directory.CreateDirectory(dir);
                string backup = Path.Combine(dir, "original.bin");
                File.WriteAllBytes(backup, blob.Bytes);
                if (Fingerprint(backup) != item.before) { throw new InvalidOperationException("暂存内容备份失败。"); }
                SaveRecord(item);
                backups.Add(item);
            }
            Verify(req, true);
            change();
            foreach (var item in backups)
            {
                item.after = IndexFingerprint(item);
                SaveRecord(item);
            }
        }

        private string[] IndexPaths(Recovery item)
        {
            Local(item.path, true);
            if (String.IsNullOrEmpty(item.other)) { return new[] { item.path }; }
            Local(item.other, true);
            return new[] { item.path, item.other };
        }

        private string IndexFingerprint(Recovery item)
        {
            return Git.Digest(git.Read(new[] { "ls-files", "--stage", "-z", "--" }.Concat(IndexPaths(item)).ToArray()));
        }

        private void RecoverIndex(Recovery item)
        {
            if (current.head != item.head || IndexFingerprint(item) != item.after)
            { throw new InvalidOperationException("暂存内容或分支提交已变化，请从备份目录手动取回 original.bin。"); }
            var paths = IndexPaths(item);
            var source = Oid(item.tree);
            var blob = git.Exec(new[] { "cat-file", "blob", source + ":" + item.path }, limit: BackupLimit);
            if (blob.Code != 0 || blob.Truncated || Git.Digest(blob.Bytes) != item.before)
            { throw new InvalidOperationException("Git 备份对象已失效，请从备份目录取回 original.bin。"); }
            git.Write(new[] { "restore", "--staged", "--source=" + source, "--" }.Concat(paths));
            item.restored = true;
            SaveRecord(item);
        }

        private void Recover(string ticket)
        {
            var entry = LoadRecord(ticket);
            string path = Local(entry.path, true);
            if (entry.restored || String.IsNullOrEmpty(entry.after)) { throw new InvalidOperationException("这条记录无法自动恢复，请打开备份目录查看。"); }
            if (entry.index) { RecoverIndex(entry); return; }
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
                string temp = path + ".diffpine-" + Guid.NewGuid().ToString("N") + ".tmp";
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
