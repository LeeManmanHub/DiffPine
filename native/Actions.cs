// 只允许显式路径和检查过的操作。提交与撤销都只影响本地仓库。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace ZhiLan
{
    internal sealed partial class Repository
    {
        // 通过 NUL 分隔的标准输入传入字面路径，不受空格、方括号和命令行长度影响。
        private void SelectFiles(Request req, bool stage)
        {
            if (req.paths == null || req.paths.Length == 0) { throw new InvalidOperationException("请选择文件。"); }
            var paths = new HashSet<string>(StringComparer.Ordinal);
            foreach (var path in req.paths)
            {
                Entry file;
                if (!current.Files.TryGetValue(path, out file) || file.Conflict) { throw new InvalidOperationException(Stale); }
                if (stage && !file.Pending || !stage && !file.Staged) { continue; }
                // 已暂存重命名后编辑新路径，只添加该文件。取消暂存则需同时恢复旧路径。
                var selected = stage && file.X == "R" ? new[] { file.Path } : file.Pair();
                foreach (string name in selected)
                {
                    Local(name, true);
                    paths.Add(name);
                }
            }
            if (paths.Count == 0) { throw new InvalidOperationException("没有适用于此操作的文件。"); }
            var args = stage ? new List<string> { "add", "-A" } :
                current.head == "" ? new List<string> { "rm", "--cached", "--quiet", "-f" } :
                new List<string> { "restore", "--staged", "--source=HEAD" };
            args.Add("--pathspec-from-file=-");
            args.Add("--pathspec-file-nul");
            var targets = req.paths.Distinct(StringComparer.Ordinal).Select(p => current.Files[p]);
            ChangeIndex(req, targets, () => git.Write(args, Git.Strict.GetBytes(String.Join("\0", paths) + "\0")));
        }

        private string Commit(Request req)
        {
            if (String.IsNullOrWhiteSpace(req.message) || req.message.IndexOf('\0') >= 0)
            { throw new InvalidOperationException("请填写提交说明。"); }
            var selected = new HashSet<string>(req.paths ?? new string[0], StringComparer.Ordinal);
            if (selected.Count == 0 || !selected.SetEquals(current.Files.Values.Where(f => f.Staged).Select(f => f.Path)))
            { throw new InvalidOperationException("暂存清单已变化。请重新确认即将提交的全部文件。"); }
            var expected = git.Exec(new[] { "write-tree" }, write: true).Require().Text.Trim();
            git.Write(new[] { "commit", "--file=-", "--cleanup=whitespace" }, Git.Utf8.GetBytes(req.message.Trim() + "\n"));
            string id = Head();
            string actual = git.Read("rev-parse", "HEAD^{tree}").Trim();
            string notice = "已提交 " + id.Substring(0, 8) + "，仅保存在本地";
            if (actual != expected) { notice += "。提交钩子或其他进程修改了内容，请检查提交历史。"; }
            return notice;
        }

        // 撤销最近一次本地提交只移动分支，索引和磁盘不变。不允许撤销已知共享提交。
        private void Undo(Request req)
        {
            string head = Oid(req.oid);
            if (head != current.head || current.branch == "分离 HEAD") { throw new InvalidOperationException("只能撤销当前分支的最新提交。"); }
            var parents = Parents(head);
            if (parents.Length != 1) { throw new InvalidOperationException("初始提交和合并提交不能直接撤销。"); }
            if (current.Files.Values.Any(f => f.Staged))
            { throw new InvalidOperationException("已有其他暂存内容，请先单独处理，避免与撤销的改动混合。"); }
            var shared = git.Read("for-each-ref", "--contains=" + head, "--format=%(refname)", "refs/remotes", "refs/tags");
            if (!String.IsNullOrWhiteSpace(shared))
            { throw new InvalidOperationException("这个提交已被远端跟踪分支或标签引用。请使用“反向提交”保留历史。"); }
            if (git.Exec(new[] { "symbolic-ref", "--quiet", "HEAD" }).Code != 0) { throw new InvalidOperationException("不能在分离 HEAD 上撤销。"); }
            git.Write(new[] { "update-ref", "-m", "zhilan: undo last local commit (keep index)", "HEAD", parents[0], head });
        }

        private string Revert(Request req)
        {
            var oid = Oid(req.oid);
            if (current.head == "" || current.Files.Count != 0 || current.branch == "分离 HEAD")
            { throw new InvalidOperationException("反向提交需要干净的分支工作区，请先处理现有改动。"); }
            var parents = Parents(oid);
            if (parents.Length != 1) { throw new InvalidOperationException("暂不支持对初始提交或合并提交创建反向提交。"); }
            if (git.Exec(new[] { "merge-base", "--is-ancestor", oid, current.head }).Code != 0)
            { throw new InvalidOperationException("所选提交不在当前分支历史中。"); }
            // 三方预演逆向合并。拒绝已知冲突，真实执行仍由 Git 及其 hooks 处理。
            var trial = git.Exec(new[] { "merge-tree", "--write-tree", "--merge-base=" + oid, current.head, parents[0] });
            if (trial.Code == 1) { throw new InvalidOperationException("预演发现冲突，未修改工作区。可单独还原需要的文件。"); }
            trial.Require();
            if (trial.Text.Trim() == git.Read("rev-parse", "HEAD^{tree}").Trim())
            { throw new InvalidOperationException("当前分支没有需要反向应用的改动。"); }
            Verify(req, true);
            git.Write(new[] { "revert", "--no-edit", oid });
            return "已创建本地反向提交 " + Head().Substring(0, 8);
        }

        // 所有写入经过同一条串行队列，响应带最新快照，避免界面显示过时文件。
        internal object Dispatch(Request req)
        {
            if (req.repo != Root) { throw new InvalidOperationException("当前仓库已经切换。"); }
            if (req.action == "refresh") { return Refresh(); }
            if (req.action == "records") { return Records(); }
            Verify(req, false);
            switch (req.action)
            {
                case "log": return Log(req);
                case "changed": return Changed(req.oid);
                case "diff": return Diff(req);
                case "branches": return Branches();
                case "conflict": return ReadConflict(req);
                case "saveDraft": return SaveMergeDraft(req);
                case "resolve": case "finishMerge": case "abortMerge": return HandleMerge(req);
            }
            Verify(req, true);
            string notice;
            switch (req.action)
            {
                case "syncPreview": return InspectSync(req);
                case "syncApply": notice = ApplySync(req); break;
                case "fetch": notice = FetchBranches(req); break;
                case "switch": notice = SwitchBranch(req); break;
                case "stage": SelectFiles(req, true); notice = "已暂存所选文件"; break;
                case "unstage": SelectFiles(req, false); notice = "已取消暂存，工作区文件保留"; break;
                case "commit": notice = Commit(req); break;
                case "hunk": ApplyHunk(req, false); notice = req.kind == "index" ? "已取消暂存该区块" : "已暂存该区块"; break;
                case "dropHunk": ApplyHunk(req, true); notice = "区块已回滚，原文件可在恢复记录中找回"; break;
                case "restore": Restore(req); notice = "已还原文件，可在恢复记录中撤回"; break;
                case "recover": Recover(req.ticket); notice = "已恢复回滚前的状态"; break;
                case "undo": Undo(req); notice = "已撤销最近提交，代码保留在暂存区"; break;
                case "revert": notice = Revert(req); break;
                default: throw new InvalidOperationException("未知操作。");
            }
            return new { snapshot = Refresh(), notice };
        }
    }
}
