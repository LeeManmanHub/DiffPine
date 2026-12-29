// 只允许显式路径和检查过的操作。提交与撤销都只影响本地仓库。@author liy
using System;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        // 所有写入经过同一条串行队列，响应带最新快照，避免界面显示过时文件。
        internal object Dispatch(Request req)
        {
            if (req.repo != Root) { throw new InvalidOperationException("当前仓库已经切换。"); }
            if (req.action == "refresh") { return Refresh(); }
            if (req.action == "records") { return Records(); }
            Verify(req, false);
            switch (req.action)
            {
                case "backupDiff": return BackupDiff(req);
                case "pointList": return PointList();
                case "pointCreate": return CreatePoint(req);
                case "pointCompare": return ComparePoints(req);
                case "pointDiff": return PointDiff(req);
                case "pointDelete":
                    foreach (var id in req.paths) { ReadPoint(id); DeletePoint(id); }
                    return PointList();
                case "trees":
                case "compare": case "graph": case "revisionInfo":
                    return Engine.Codec().DeserializeObject(Execute(req));
                case "historyRefs":
                case "log": return new { raw = Execute(req) };
                case "changed": return Changed(req.oid);
                case "diff": return Diff(req);
                case "scanDiff": case "pageDiff": return PageDiff(req);
                case "pictures": return Pictures(req);
                case "blame": return Blame(req);
                case "shelves": case "shelfFiles": return Engine.Codec().DeserializeObject(Execute(req));
                case "branches": return Engine.Codec().Deserialize<BranchList>(Execute(req));
                case "conflict": return ReadConflict(req);
                case "saveDraft": return SaveMergeDraft(req);
                case "resolve": case "finishMerge": case "abortMerge": return HandleMerge(req);
            }
            Verify(req, true);
            string notice;
            switch (req.action)
            {
                case "rollback": notice = Execute(req); break;
                case "rollbackPreview":
                case "planPreview":
                case "historyPreview": return Engine.Codec().DeserializeObject(Execute(req));
                case "treeEdit":
                case "historyApply": notice = Execute(req); break;
                case "discardFiles": notice = DiscardFiles(req); break;
                case "pointRestore": notice = RestorePoint(req); break;
                case "syncPreview": return InspectSync(req);
                case "syncApply": notice = ApplySync(req); break;
                case "ignorePath": notice = Execute(req); break;
                case "remoteEdit": pendingSync = null; notice = Execute(req); break;
                case "shelfSave": case "shelfApply":
                case "fetch": case "switch": case "stage": case "unstage":
                case "commit": case "undo": case "revert": notice = Execute(req); break;
                case "lines": ApplyHunk(req, false); notice = req.kind == "index" ? "已取消暂存选中行" : "已暂存选中行"; break;
                case "hunk": ApplyHunk(req, false); notice = req.kind == "index" ? "已取消暂存该区块" : "已暂存该区块"; break;
                case "dropHunk": ApplyHunk(req, true); notice = "区块已回滚，原文件可在恢复记录中找回"; break;
                case "restore": Restore(req); notice = "已还原文件，可在恢复记录中撤回"; break;
                case "recover": Recover(req.ticket); notice = "已恢复回滚前的状态"; break;
                default: throw new InvalidOperationException("未知操作。");
            }
            var snapshot = Refresh();
            if (req.action == "ignorePath" && System.Linq.Enumerable.Any(snapshot.Files.Values, entry =>
                entry.X == "?" && entry.Y == "?" && (req.kind == "folder"
                    ? entry.Path.StartsWith(req.path + "/", StringComparison.Ordinal) : entry.Path == req.path)))
            {
                notice = "规则已在根目录的 .gitignore 中，仍有文件未被忽略，请检查子目录规则或例外规则。";
            }
            return new { snapshot, notice };
        }
    }
}
