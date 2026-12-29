// 使用生产 Repository 和 MoonBit DLL，计时不含样例生成。只编译为 TEST。@author liy
#if TEST
using System;
using System.Diagnostics;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace DiffPine
{
    internal static class ReviewBench
    {
        private static readonly Dictionary<string, double> Metrics = new Dictionary<string, double>();
        private static readonly string Root = Path.Combine(Git.Data, "bench");
        private static readonly Git LocalGit = new Git(Root);
        private static Repository repo;
        private static Snapshot snap;

        private static void Measure(string key, Action run)
        {
            var timer = Stopwatch.StartNew();
            run();
            Metrics[key] = Math.Round(timer.Elapsed.TotalMilliseconds, 2);
        }

        private static void Check(bool ok, string what)
        {
            if (!ok) { throw new InvalidOperationException(what); }
        }

        private static void Put(string name, string body)
        {
            var path = Path.Combine(Root, name);
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            File.WriteAllText(path, body, Git.Strict);
        }

        private static Request Ask(string action, string path)
        {
            return new Request { action = action, path = path, token = snap.token, repo = Root, kind = "work" };
        }

        private static Dictionary<string, object> Read(Request req)
        {
            var json = Engine.Codec();
            return json.Deserialize<Dictionary<string,object>>(json.Serialize(repo.Dispatch(req)));
        }

        private static void CommitBaseline()
        {
            LocalGit.Write(new[] { "add", "-A" });
            LocalGit.Write(new[] { "commit", "-m", "Synthetic baseline" });
        }

        // 测试数据与模块示例匹配。第一次打开和重复刷新单独记录。
        private static void Files()
        {
            for (int i = 0; i < 100; i++) { Put("src/" + i + ".ts", "before\n"); }
            CommitBaseline();
            for (int i = 0; i < 100; i++) { Put("src/" + i + ".ts", "after\n"); }
            Measure("open100", () => { repo = new Repository(Root); snap = repo.Refresh(); });
            Check(snap.Files.Count == 100, "100 changes");
            Measure("refresh100", () => { snap = repo.Refresh(); });
            for (int i = 10; i < 100; i++) { Put("src/" + i + ".ts", "before\n"); }
            for (int i = 0; i < 3000; i++) { Put("target/classes/" + i + ".class", "sample"); }
            Measure("refresh3010", () => { snap = repo.Refresh(); });
            Check(snap.Files.Count == 3010 && snap.Files.Values.Count(f => f.X == "?") == 3000, "3010 changes");
        }

        // 先读第一页再取末段。精确行数由独立的 Git numstat 结果校验。
        private static void Large()
        {
            const string path = "report.txt";
            Put(path, String.Concat(Enumerable.Range(0,100000).Select(i => "audit-record: reviewed row " + i + "\n")));
            snap = repo.Refresh();
            var req = Ask("pageDiff", path);
            Dictionary<string,object> first = null;
            Measure("pageStart", () => { first = Read(req); });
            var total = Convert.ToInt32(first["total"]);
            Check(total > 2097152 && ((string)first["text"]).Contains("reviewed row 0\n"), "first page");
            req.version = (string)first["version"];
            req.skip = total - 256;
            Check(((string)Read(req)["text"]).Contains("reviewed row 99999\n"), "last page");
            string stat = LocalGit.Exec(new[] { "diff","--numstat","--no-index","--","/dev/null",path }).Require(1).Text;
            Check(stat.StartsWith("100000\t0\t"), "100k lines");
            Metrics["patchBytes"] = total;
        }

        // 三个任务分三次提交。每次检查 HEAD 精确内容、其他索引条目和剩余磁盘修改。
        private static void Plans()
        {
            const string path = "orders.txt";
            string gap = String.Concat(Enumerable.Range(1,35).Select(i => "context " + i + "\n"));
            string text = "one\n" + gap + "two\n" + gap + "three\n";
            string[] keys = { "one", "two", "three" };
            Put(path, text); Put("other.txt", "unrelated\n"); CommitBaseline();
            Put("other.txt", "staged\n");
            LocalGit.Write(new[] { "add","--","other.txt" });
            string latest = text;
            foreach (var key in keys) { latest = latest.Replace(key, key.ToUpperInvariant()); }
            Put(path, latest);
            snap = repo.Refresh();
            var view = (Preview)repo.Dispatch(Ask("diff",path));
            Check(view.blockKeys.Length == 3, "three hunks");
            for (int i = 0; i < 3; i++)
            {
                var req = Ask("planPreview","");
                req.kind = "plan"; req.paths = new[] { path }; req.message = "Task " + i;
                req.query = Engine.Codec().Serialize(new[] { new { path, kind = "work", parts = new[] { view.blockKeys[i] }, context = 3, stamp = "assigned" } });
                Measure("plan" + (i + 1), () => {
                    req.version = (string)Read(req)["version"];
                    req.action = "commit";
                    repo.Dispatch(req);
                });
                text = text.Replace(keys[i],keys[i].ToUpperInvariant());
                Check(LocalGit.Read("show","HEAD:" + path) == text && LocalGit.Read("show",":other.txt") == "staged\n" &&
                    LocalGit.Read("show","HEAD:other.txt") == "unrelated\n" && File.ReadAllText(Path.Combine(Root,path)) == latest, "isolated commit");
                snap = repo.Refresh();
            }
            Put(path, "temporary\n");
            snap = repo.Refresh();
            var undo = Ask("rollbackPreview",path);
            Measure("rollback", () => {
                undo.version = (string)Read(undo)["version"]; undo.action = "rollback"; repo.Dispatch(undo);
            });
            Check(File.ReadAllText(Path.Combine(Root,path)) == latest && LocalGit.Read("show",":other.txt") == "staged\n", "rollback");
        }

        public static void Main()
        {
            Environment.SetEnvironmentVariable("GIT_ALLOW_PROTOCOL", "file");
            Environment.SetEnvironmentVariable("GIT_CONFIG_GLOBAL", Path.Combine(Git.Data,"empty.gitconfig"));
            Environment.SetEnvironmentVariable("GIT_CONFIG_NOSYSTEM", "1");
            Directory.CreateDirectory(Root);
            try {
                LocalGit.Write(new[] { "init", "-b", "main" });
                LocalGit.Write(new[] { "config","user.name","DiffPine QA" });
                LocalGit.Write(new[] { "config","user.email","review@example.invalid" });
                LocalGit.Write(new[] { "config","core.autocrlf","false" });
                Measure("openEmpty", () => { repo = new Repository(Root); snap = repo.Refresh(); });
                // 小型写入和分页先完成，避免三千个文件污染其他用例。
                Plans(); Large();
                LocalGit.Write(new[] { "add","--","report.txt" });
                CommitBaseline();
                Files();
                Metrics["peakMiB"] = Math.Round(Process.GetCurrentProcess().PeakWorkingSet64 / 1048576.0, 2);
                Console.WriteLine(Engine.Codec().Serialize(Metrics));
                // 只清理本进程在系统临时目录创建的随机样例，不接受用户指定的路径。
                var sample = new DirectoryInfo(Git.Data);
                if (sample.Parent.FullName == new DirectoryInfo(Path.GetTempPath().TrimEnd(Path.DirectorySeparatorChar)).FullName &&
                    System.Text.RegularExpressions.Regex.IsMatch(sample.Name, @"^DiffPine-Checks-[0-9a-f]{32}$"))
                {
                    // Windows 上 Git 对象默认为只读。只处理新建样例下的普通文件。
                    foreach (var file in sample.EnumerateFiles("*", SearchOption.AllDirectories))
                    {
                        if (file.IsReadOnly) { file.IsReadOnly = false; }
                    }
                    sample.Delete(true);
                }
            } catch (Exception e) { Console.Error.WriteLine(e); Environment.ExitCode = 1; }
        }
    }
}
#endif
