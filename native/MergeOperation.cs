// 合并生命周期。只有显式请求才能进入冲突、应用文件、完成提交或中止。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        private SyncPlan startedMerge;

        private string OperationValue(string name)
        {
            string path = Path.Combine(gitDir, name);
            if (!File.Exists(path) || new FileInfo(path).Length > 1024 * 1024) { return ""; }
            return File.ReadAllText(path, Git.Utf8).TrimEnd('\r', '\n');
        }

        // 使用每个工作树自己的 Git 目录。在 rebase 中，stage 3 是正在重放的本地提交。
        private string ReadOperation(Snapshot snap)
        {
            bool unresolved = snap.Files.Values.Any(f => f.Conflict);
            if (!unresolved && snap.state == "") { return ""; }
            string kind = "", source = "";
            if (Directory.Exists(Path.Combine(gitDir, "rebase-merge")) || Directory.Exists(Path.Combine(gitDir, "rebase-apply")))
            {
                kind = File.Exists(Path.Combine(gitDir, "rebase-apply", "applying")) ? "am" : "rebase";
                source = OperationValue("REBASE_HEAD");
            }
            else if (OperationValue("MERGE_HEAD") != "") { kind = "merge"; source = OperationValue("MERGE_HEAD"); }
            else if (OperationValue("CHERRY_PICK_HEAD") != "") { kind = "cherry-pick"; source = OperationValue("CHERRY_PICK_HEAD"); }
            else if (OperationValue("REVERT_HEAD") != "") { kind = "revert"; source = OperationValue("REVERT_HEAD"); }
            else if (unresolved) { kind = "index"; }
            snap.operation = kind;
            snap.mergeHead = source;
            if (kind != "" && kind != "index")
            {
                string description = OperationValue("MERGE_MSG");
                snap.mergeMessage = String.Join("\n", description.Replace("\r\n", "\n").Split('\n')
                    .Where(s => !s.StartsWith("#", StringComparison.Ordinal))).Trim();
            }
            var stages = unresolved ? git.Read("ls-files", "-u", "-z") : "";
            // 每次刷新只读取一次未合并索引。文件内的各个 stage 保留原始顺序和 NUL 分隔符。
            foreach (string row in stages.Split(Git.Zero, StringSplitOptions.RemoveEmptyEntries))
            {
                int tab = row.IndexOf('\t');
                if (tab < 0) { throw new InvalidOperationException("无法解析 Git 未合并条目。"); }
                string path = row.Substring(tab + 1), previous;
                snap.Stages.TryGetValue(path, out previous);
                snap.Stages[path] = previous + row + "\0";
            }
            return kind + "\0" + source + "\0" + snap.mergeMessage + "\0" + stages;
        }

        private void VerifyMerge(Request req)
        {
            var snap = Refresh();
            if (req.token != snap.token || req.repo != Root) { throw new InvalidOperationException(Stale); }
            if (File.Exists(Path.Combine(gitDir, "index.lock")))
            { throw new InvalidOperationException("Git 索引正在使用中，请稍后再试。"); }
        }

        private object HandleMerge(Request req)
        {
            VerifyMerge(req);
            string note;
            if (req.action == "resolve") { note = ResolveFile(req); }
            else if (req.action == "finishMerge") { note = FinishMerge(req); }
            else if (req.action == "abortMerge") { note = AbortMerge(req); }
            else { throw new InvalidOperationException("合并操作无效。"); }
            return new { snapshot = Refresh(), notice = note };
        }

        private string FinishMerge(Request req)
        {
            var notice = Execute(req, startedMerge);
            startedMerge = null;
            return notice;
        }

        private string AbortMerge(Request req)
        {
            string kind = current.operation;
            if (kind != "merge" && kind != "cherry-pick" && kind != "revert" && kind != "rebase" && kind != "am")
            { throw new InvalidOperationException("当前没有可以中止的合并操作。"); }
            // 先备份将被影响的工作区文件。未跟踪文件不参与清理，保留 Git 的覆盖保护。
            var affected = current.Files.Values.Where(e => e.X != "?" && e.Y != "?").ToArray();
            var approved = new HashSet<string>(req.paths ?? new string[0], StringComparer.Ordinal);
            if (!approved.SetEquals(affected.Select(f => f.Path))) { throw new InvalidOperationException(Stale); }
            var backups = new List<Recovery>();
            foreach (var entry in affected)
            {
                string file = Local(entry.Path, true);
                if (!File.Exists(file)) { continue; }
                string digest = Fingerprint(file);
                backups.Add(PrepareFileBackup(entry.Path, "中止前的工作区副本", () => Fingerprint(file) == digest));
            }
            VerifyMerge(req);
            git.Write(new[] { kind, "--abort" });
            foreach (var entry in backups) { CompleteFileBackup(entry); }
            startedMerge = null;
            return "已中止操作。中止前的工作区副本在备份目录中。";
        }
    }
}
