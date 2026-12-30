// 测试专用的标准输入输出通道。只连接脚本新建的同步样例，禁止从消息指定仓库。@author liy
using System;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;

namespace DiffPine
{
    internal static class FlowHost
    {
        private static Repository repo;

        private static object Handle(Request req)
        {
            switch (req.action)
            {
                case "ready": return new { initial = repo.Root, git = "test" };
                case "open":
                    if (req.path != repo.Root) { throw new InvalidOperationException("样例路径不符"); }
                    return repo.Refresh();
                case "toolInfo": return new { path = "" };
                case "overview":
                    if (req.path == repo.Root) { return Repository.Overview(req.path); }
                    if (req.path != Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "并行工作")) { throw new InvalidOperationException("仅允许工作树样例"); }
                    return Repository.Overview(req.path);
                case "treeEdit":
                    if (Path.GetFullPath(req.path) != Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "并行工作"))
                    { throw new InvalidOperationException("仅允许在本次样例旁操作一个工作树"); }
                    return repo.Dispatch(req);
                case "trees": case "blame": case "scanDiff": case "pageDiff": case "pictures":
                case "rollbackPreview": case "rollback": case "records": case "backupDiff": case "discardFiles": case "recover": case "planPreview":
                case "graph": case "historyRefs": case "compare": case "revisionInfo": case "historyPreview": case "historyApply":
                case "refresh": case "diff": case "log": case "changed":
                case "conflict": case "saveDraft": case "resolve": case "finishMerge": case "abortMerge":
                case "pointList": case "pointCompare": case "pointCreate": case "pointDiff": case "pointRestore": case "pointDelete":
                case "shelves": case "shelfFiles": case "shelfSave": case "shelfApply": case "remoteEdit":
                case "hunk": case "lines": case "commit": case "stage": case "unstage": case "ignorePath":
                case "branches": case "switch": case "fetch": case "syncPreview": case "syncApply":
                    return repo.Dispatch(req);
                default: throw new InvalidOperationException("不在分支流程测试范围内");
            }
        }

        public static void Main(string[] args)
        {
            Console.InputEncoding = Git.Utf8;
            Console.OutputEncoding = Git.Utf8;
            var dir = AppDomain.CurrentDomain.BaseDirectory;
            Environment.SetEnvironmentVariable("GIT_ALLOW_PROTOCOL", "file");
            Environment.SetEnvironmentVariable("GIT_CONFIG_NOSYSTEM", "1");
            Environment.SetEnvironmentVariable("GIT_CONFIG_GLOBAL", Path.Combine(dir, "empty.gitconfig"));
            string location = Path.Combine(dir, "sample");
            repo = new Repository(location);
            var snap = repo.Refresh();
            // 列表专项有 4 个已跟踪模块配置、1 个近似文件和 1 个未跟踪产物。
            bool lists = args.Length == 1 && args[0] == "changelists";
            bool matches = (snap.branch == "feature/order-filter" && snap.Files.Count == (lists ? 12 : 6) &&
                (!lists || File.Exists(Path.Combine(location, "base/base.iml")))) ||
                (snap.branch == "feature/order-review" && snap.Files.Count == 0 && File.Exists(Path.Combine(location, "app/src/orders/summary.ts")));
            if (repo.Root != location || !matches ||
                !File.Exists(Path.Combine(location, ".git", "演练远端.git", "HEAD")))
            { throw new InvalidOperationException("只允许检查新建的同步样例。"); }
            var names = (BranchList)repo.Dispatch(new Request { action = "branches", repo = location, token = snap.token });
            var remote = names.remotes.Single();
            if (remote.name != "origin" || remote.fetch != ".git/演练远端.git" || remote.push != remote.fetch)
            { throw new InvalidOperationException("仅允许连接演练远端。"); }
            var json = new JavaScriptSerializer { MaxJsonLength = 64 * 1024 * 1024, RecursionLimit = 24 };
            string line;
            while ((line = Console.ReadLine()) != null)
            {
                var req = json.Deserialize<Request>(line);
                try { Console.WriteLine(json.Serialize(new { req.id, ok = true, data = Handle(req) })); }
                catch (Exception ex) { Console.WriteLine(json.Serialize(new { req.id, ok = false, data = ex.Message })); }
            }
        }
    }
}
