// 从指定的本地样例仓库录制只读 Git 响应，供无桌面浏览器回归。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;

namespace DiffPine
{
    internal static class BrowserFixture
    {
        private static readonly Dictionary<string, object> replies = new Dictionary<string, object>();
        private static Repository repo;
        private static Snapshot snap;

        // 只录制离线浏览所需的操作，浏览器无法请求本机进程或任意文件。
        private static object Record(string action, string path = "", string kind = "", string oid = "")
        {
            string key = String.Join("|", action, path, kind, oid);
            if (replies.ContainsKey(key)) { return replies[key]; }
            var req = new Request { repo = snap.root, token = snap.token, action = action, path = path, kind = kind, oid = oid, context = 3 };
            return replies[key] = repo.Dispatch(req);
        }

        private static string Raw(object item)
        { return (string)item.GetType().GetProperty("raw").GetValue(item); }

        // 录制同一提交的目录树与所有文件差异，包含重命名前后的成对路径。
        private static void Revision(string oid)
        {
            var paths = Raw(Record("changed", "", "", oid)).Split(Git.Zero);
            for (int i = 0; i + 1 < paths.Length;)
            {
                string kind = paths[i++];
                if (kind.StartsWith("R") || kind.StartsWith("C")) { i++; }
                Record("diff", paths[i++], "history", oid);
            }
        }

        private static void SampleLabel(Snapshot value)
        {
            value.name = value.branch == "feature/order-review" ? "合并冲突试用" : "分支同步试用";
            value.root = @"C:\Examples\" + value.name;
        }

        // 仅访问测试脚本在 .git 内新建的本地远端，绝不在此执行确认后的写操作。
        private static void Preview(BranchList list, string direction, string branch)
        {
            var remote = list.remotes.Single(r => r.name == "origin");
            if (remote.fetch != ".git/演练远端.git" || remote.push != remote.fetch)
            { throw new Exception("演练远端地址不正确。"); }
            var request = new Request { action = "syncPreview", repo = snap.root, token = snap.token,
                remote = remote.name, target = branch, kind = direction, version = remote.version };
            var plan = (SyncPlan)repo.Dispatch(request);
            if (direction == "pull" && plan.incoming > 0) { Revision(plan.tip); }
            SampleLabel(plan.snapshot);
            replies["syncPreview|" + direction + "|origin|" + branch] = plan;
        }

        // 新工具也只回放临时仓库的响应，禁止把页面提供的参数交给系统。
        private static void Workbench()
        {
            const string folder = "web/src/views/orders";
            Record("log", folder, "folder");
            Record("blame", folder + "/index.vue", "work");
            Record("historyRefs");
            var pairs = new List<string[]> {
                new[] { "main", "origin/main" }, new[] { "origin/main", "main" },
                new[] { "HEAD~1", "HEAD" }, new[] { "HEAD", "HEAD~1" }
            };
            foreach (var kind in new[] { "all", "reflog", "branch" })
            {
                var graph = new Request { action = "graph", repo = snap.root, token = snap.token, kind = kind, target = "HEAD" };
                var result = (Dictionary<string,object>)repo.Dispatch(graph);
                var fields = ((string)result["raw"]).Split(Git.Zero);
                for (int i = 0; i + 4 < fields.Length; i += 5)
                {
                    Record("revisionInfo", "", "", fields[i]);
                    Revision(fields[i]);
                    if (kind == "all")
                    {
                        foreach (string parent in fields[i + 1].Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries))
                        { pairs.Add(new[] { parent, fields[i] }); }
                    }
                }
                replies["graph||" + kind + "|"] = result;
            }
            foreach (var pair in pairs)
            {
                var query = new Request { action = "compare", source = pair[0], target = pair[1], repo = snap.root, token = snap.token };
                var result = (Dictionary<string,object>)repo.Dispatch(query);
                replies["compare|" + pair[0] + "|" + pair[1]] = result;
                var pieces = ((string)result["raw"]).Split(Git.Zero);
                for (int p = 0; p + 1 < pieces.Length; p += 2)
                {
                    query.action = "diff";
                    query.path = pieces[p+1]; query.kind = "history";
                    query.source = (string)result["base"]; query.oid = (string)result["target"];
                    replies["diff|" + query.path + "|history|" + query.oid + "|" + query.source] = repo.Dispatch(query);
                }
            }
            if (snap.Files.ContainsKey("docs/像素.png"))
            {
                Record("pictures", "docs/像素.png", "work");
                Record("scanDiff","docs/分页.txt","work");
                var query = new Request { action = "pageDiff", path = "docs/分页.txt", kind = "work", repo = snap.root, token = snap.token };
                for (int i = 0; i < 3; i++)
                {
                    var page = repo.Dispatch(query);
                    replies["pageDiff|" + query.skip] = page;
                    query.skip = (int)page.GetType().GetProperty("next").GetValue(page, null);
                }
            }
            replies["toolInfo|||"] = new { path = "" };
            replies["backupDiff|||"] = Record("diff","docs/使用说明.md","work");
            var trees = Engine.Codec().Serialize(Record("trees")).Replace(repo.Root.Replace('\\','/'), "C:/Examples/分支同步试用");
            string side = Path.Combine(Directory.GetParent(repo.Root).FullName, "side");
            if (snap.Files.ContainsKey("docs/像素.png") && File.Exists(Path.Combine(side, ".git")))
            {
                var other = Repository.Overview(side);
                if (other.branch != "docs/order-review") { throw new Exception("临时工作树分支错误。"); }
                other.name = "订单文档";
                other.root = @"C:\Examples\订单文档";
                replies["overview|side"] = other;
                trees = trees.Replace(side.Replace('\\','/'), other.root.Replace('\\','/'));
            }
            replies["trees|||"] = Engine.Codec().DeserializeObject(trees);
        }

        public static void Main(string[] args)
        {
            Environment.SetEnvironmentVariable("GIT_ALLOW_PROTOCOL", "file");
            var location = Path.GetFullPath(args[0]);
            var target = Path.GetFullPath(args[1]);
            repo = new Repository(location);
            snap = repo.Refresh();
            bool merging = snap.branch == "feature/order-review" && snap.Files.ContainsKey("app/src/orders/summary.ts") &&
                snap.operation == "merge" && snap.Files.Values.Count(f => f.Conflict) == 2;
            bool syncing = snap.branch == "feature/order-filter" && snap.Files.ContainsKey("web/src/views/orders/index.vue");
            if (repo.Root != location || !(merging || syncing) || snap.Files.Count > 20)
            { throw new Exception("请使用脚本生成的独立样例目录。"); }
            foreach (var file in snap.Files.Values)
            {
                if (file.Conflict) { Record("conflict", file.Path); }
                if (syncing && !file.Conflict && String.IsNullOrEmpty(file.Old)) { Record("rollbackPreview", file.Path); }
                if (file.Pending) { Record("diff", file.Path, "work"); }
                if (file.Staged) { Record("diff", file.Path, "index"); }
                Record("log", file.Path);
            }
            var fields = Raw(Record("log")).Split(Git.Zero);
            for (int i = 0; i+4 < fields.Length; i += 5) { Revision(fields[i]); }
            // 以演练仓库的索引为旧版本，复用真实差异来回放比较窗口，不创建本机记录。
            if (syncing)
            {
                Workbench();
                const string order = "web/src/views/orders/index.vue";
                replies["pointList|||"] = new { bytes = 8192, items = new[] { new {
                    id = "sample", name = "订单页调整前", branch = snap.branch, count = 8, bytes = 8192,
                    date = DateTimeOffset.Now.ToUnixTimeMilliseconds().ToString() } } };
                replies["pointCompare|||"] = new { ticket = "sample", items = new[] { new { path = order, kind = "M" } } };
                replies["pointDiff|||"] = Record("diff", order, "work");
            }
            else { Record("pointList"); }
            // 仅回放示例路径，不访问用户的恢复目录，也不提供恢复写入操作。
            replies["records|||"] = new {
                folder = @"C:\Examples\恢复示例",
                items = new[] { new {
                    ticket = "fixture", label = "文件还原", path = "docs/使用说明.md",
                    date = DateTimeOffset.Now.ToUnixTimeMilliseconds().ToString(),
                    before = "sample-before", after = "sample-after", restored = false, index = false
                } }
            };
            Record("shelves");
            var list = (BranchList)Record("branches");
            if (!merging)
            {
                // 本地分支预览只使用已知的样例引用，不需要确认票据或远端。
                foreach (var source in list.locals.Where(b => !b.here))
                {
                    var item = (SyncPlan)repo.Dispatch(new Request { action = "syncPreview", repo = snap.root, token = snap.token,
                        kind = "local", target = source.name, oid = source.oid });
                    SampleLabel(item.snapshot);
                    replies["syncPreview|local||" + source.name] = item;
                }
                Preview(list, "push", snap.branch);
                Preview(list, "pull", snap.branch);
                Preview(list, "pull", "main");
                Preview(list, "push", "feature/new");
            }
            SampleLabel(snap);
            replies["ready|||"] = new { initial = snap.root, git = "test-fixture" };
            replies["open|||"] = snap;
            replies["refresh|||"] = snap;
            replies["overview|||"] = snap;
            var json = new JavaScriptSerializer { MaxJsonLength = 32000000 };
            File.WriteAllText(target, "window.testReplies = " + json.Serialize(replies) + ";\n", Git.Utf8);
            Console.WriteLine("Recorded {0} read-only fixture responses", replies.Count);
        }
    }
}
