// 从指定的本地样例仓库录制只读 Git 响应，供无桌面浏览器回归。@author liy
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;

namespace ZhiLan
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

        public static void Main(string[] args)
        {
            var location = Path.GetFullPath(args[0]);
            var target = Path.GetFullPath(args[1]);
            repo = new Repository(location);
            snap = repo.Refresh();
            if (repo.Root != location || snap.branch != "feature/order-filter" || !snap.Files.ContainsKey("web/src/views/orders/index.vue") || snap.Files.Count > 20)
            { throw new Exception("请使用脚本生成的独立样例目录。"); }
            foreach (var file in snap.Files.Values)
            {
                if (file.Pending) { Record("diff", file.Path, "work"); }
                if (file.Staged) { Record("diff", file.Path, "index"); }
                Record("log", file.Path);
            }
            var fields = Raw(Record("log")).Split(Git.Zero);
            for (int i = 0; i+4 < fields.Length; i += 5)
            {
                var oid = fields[i];
                var paths = Raw(Record("changed", "", "", oid)).Split(Git.Zero);
                for (int j = 0; j+1 < paths.Length;)
                {
                    string kind = paths[j++];
                    if (kind.StartsWith("R") || kind.StartsWith("C")) { j++; }
                    Record("diff", paths[j++], "history", oid);
                }
            }
            snap.root = @"C:\Examples\枝览试用项目";
            replies["ready|||"] = new { initial = snap.root, git = "test-fixture" };
            replies["open|||"] = snap;
            replies["refresh|||"] = snap;
            var json = new JavaScriptSerializer { MaxJsonLength = 32000000 };
            File.WriteAllText(target, "window.testReplies = " + json.Serialize(replies) + ";\n", Git.Utf8);
            Console.WriteLine("Recorded {0} read-only fixture responses", replies.Count);
        }
    }
}
