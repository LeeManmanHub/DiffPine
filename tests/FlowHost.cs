// 测试专用的标准输入输出通道。只连接脚本新建的同步样例，禁止从消息指定仓库。@author liy
using System;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;

namespace ZhiLan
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
                case "refresh": case "diff": case "log": case "changed":
                case "branches": case "switch": case "fetch": case "syncPreview": case "syncApply":
                    return repo.Dispatch(req);
                default: throw new InvalidOperationException("不在分支流程测试范围内");
            }
        }

        public static void Main()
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
            if (repo.Root != location || snap.branch != "feature/order-filter" || snap.Files.Count != 6 ||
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
