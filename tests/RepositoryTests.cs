// 用独立的本地样例仓库验证 Git 写操作。@author liy
using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Web.Script.Serialization;

namespace ZhiLan
{
    internal static class RepositoryTests
    {
        private static Repository repo;
        private static Snapshot snap;
        private static Git cli;
        private static string root;
        private static int count;

        private static void Check(bool pass, string label)
        {
            if (!pass) { throw new InvalidOperationException("FAIL: " + label); }
            Console.WriteLine("ok {0,2}  {1}", ++count, label);
        }

        private static void Reject(Action run, string expect)
        {
            try { run(); }
            catch (InvalidOperationException e) { Check(e.Message.Contains(expect), "blocked " + expect + " | " + e.Message.Split('\n')[0]); return; }
            throw new InvalidOperationException("Expected operation to be blocked: " + expect);
        }

        private static string Full(string name) { return Path.Combine(root, name); }

        private static void Put(string path, string text)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Full(path)));
            File.WriteAllText(Full(path), text, Git.Utf8);
        }

        private static string Read(string path) { return File.ReadAllText(Full(path), Git.Utf8); }

        private static Request Req(string action, string path = "", string kind = "work", string oid = "")
        {
            return new Request { action = action, repo = repo.Root, token = snap.token, path = path, paths = new[] { path }, kind = kind, oid = oid };
        }

        private static void Run(Request req)
        {
            var result = repo.Dispatch(req);
            snap = (Snapshot) result.GetType().GetProperty("snapshot").GetValue(result);
        }

        private static Preview View(Request req)
        {
            var action = req.action;
            req.action = "diff";
            var preview = (Preview)repo.Dispatch(req);
            req.action = action;
            req.version = preview.version;
            return preview;
        }

        private static void Commit(string title, params string[] paths)
        {
            var req = Req("commit");
            req.message = title;
            req.paths = paths;
            Run(req);
        }

        private static string Record(string path)
        {
            return Directory.EnumerateDirectories(repo.RecoveryRoot).OrderByDescending(s => s)
                .Select(dir => new JavaScriptSerializer().Deserialize<Recovery>(File.ReadAllText(Path.Combine(dir, "record.json"))))
                .First(r => r.path == path).ticket;
        }

        private static string Raw(Request req)
        {
            object response = repo.Dispatch(req);
            return (string)response.GetType().GetProperty("raw").GetValue(response);
        }

        private static void Cases()
        {
            root = Path.Combine(Git.Data, "有 空格 [1] & ok");
            Directory.CreateDirectory(root);
            Environment.SetEnvironmentVariable("GIT_CONFIG_GLOBAL", Path.Combine(Git.Data, "empty.gitconfig"));
            Environment.SetEnvironmentVariable("GIT_CONFIG_NOSYSTEM", "1");
            cli = new Git(root);
            cli.Write(new[] { "init", "-b", "main" });
            cli.Write(new[] { "config", "user.name", "枝览 QA" });
            cli.Write(new[] { "config", "user.email", "checks@example.invalid" });
            cli.Write(new[] { "config", "core.autocrlf", "false" });
            repo = new Repository(root);
            snap = repo.Refresh();
            Check(snap.branch == "main" && snap.head == "" && snap.raw == "", "empty repository");
            const string name = "模块 A/[按钮] & -test.txt";
            const string other = "模块 B/[按钮] & -test.txt";
            string baseline = String.Join("\n", Enumerable.Range(1, 40).Select(i => "line " + i)) + "\n";
            Put(name, baseline);
            Put(other, "另一个内容\n");
            Put("--help", "not an option\n");
            snap = repo.Refresh();
            Check(snap.Files.Count == 3 && new Repository(Full("模块 A")).Root == repo.Root, "open subfolder and enumerate untracked");
            Check(View(Req("diff", name)).text.Contains("+line 40"), "new UTF-8 file preview");
            Run(Req("stage", name));
            Check(snap.Files[name].Staged && !snap.Files[other].Staged, "stage literal path, with no sibling leakage");
            Run(Req("unstage", name));
            Check(!snap.Files[name].Staged && File.Exists(Full(name)), "unstage before first commit");
            var all = Req("stage");
            all.paths = new[] { name, other, "--help" };
            Run(all);
            Reject(() => Commit("bad", name), "暂存清单");
            Commit("初始版本", name, other, "--help");
            string initial = snap.head;
            Check(snap.Files.Count == 0 && initial.Length == 40, "initial local commit");
            Check(Raw(Req("log")).Contains("初始版本"), "history UTF-8 subject");
            Check(Raw(Req("changed", "", "history", initial)).Contains(name), "root diff-tree");
            Check(View(Req("diff", name, "history", initial)).text.Contains("+line 40"), "root diff preview");
            Reject(() => Run(Req("undo", "", "history", initial)), "初始提交");

            string updates = baseline.Replace("line 2\n", "新的第二行\n").Replace("line 38\n", "新的第 38 行\n");
            Put(name, updates);
            Put(other, "单独暂存\n");
            snap = repo.Refresh();
            var first = Req("hunk", name);
            Check(View(first).canHunk, "hunk available");
            Run(first);
            Check(snap.Files[name].Staged && snap.Files[name].Pending && cli.Read("show", ":" + name).Contains("新的第二行"), "stage first hunk");
            var unstage = Req("hunk", name, "index");
            View(unstage);
            Run(unstage);
            Check(!snap.Files[name].Staged && Read(name) == updates, "unstage hunk keeps working file");
            var drop = Req("dropHunk", name);
            View(drop);
            drop.hunk = 1;
            Run(drop);
            Check(Read(name).Contains("新的第二行") && !Read(name).Contains("新的第 38 行"), "discard second hunk only");
            var recover = Req("recover");
            recover.ticket = Record(name);
            Run(recover);
            Check(Read(name) == updates, "undo hunk discard byte-for-byte");
            var stale = Req("restore", name);
            View(stale);
            Put(name, "externally edited\n");
            Reject(() => Run(stale), "项目已经改变");
            Check(Read(name) == "externally edited\n", "external edit preserved");
            snap = repo.Refresh();
            var restore = Req("restore", name);
            View(restore);
            Run(restore);
            Check(Read(name) == baseline, "restore from index");
            Put(name, "even newer\n");
            snap = repo.Refresh();
            recover = Req("recover");
            recover.ticket = Record(name);
            Reject(() => Run(recover), "又发生了变化");
            Check(Read(name) == "even newer\n", "never overwrite newer edits");

            Put(name, updates);
            snap = repo.Refresh();
            first = Req("hunk", name);
            View(first);
            Run(first);
            Commit("只提交一块\n\n多行说明", name);
            string firstId = snap.head;
            Check(snap.Files[name].Pending && !snap.Files[name].Staged && cli.Read("show", "HEAD:" + name).Contains("line 38"), "partial commit leaves other hunk");
            Run(Req("undo", "", "history", firstId));
            Check(snap.head == initial && snap.Files[name].Staged && snap.Files[name].Pending && Read(name) == updates, "undo local commit retains index and disk");
            var toStage = Req("stage");
            toStage.paths = new[] { name, other };
            Run(toStage);
            Commit("提交两处修订", name, other);
            var second = snap.head;
            cli.Write(new[] { "update-ref", "refs/remotes/origin/main", second });
            Reject(() => Run(Req("undo", "", "history", second)), "远端跟踪");
            Run(Req("revert", "", "history", second));
            Check(snap.head != second && Read(name) == baseline && cli.Read("rev-parse", "HEAD^").Trim() == second, "non-destructive revert");
            var hist = Req("restore", name, "history", second);
            Check(View(hist).canRestore, "history can restore");
            Run(hist);
            Check(Read(name) == updates && !snap.Files[name].Staged, "history restore touches only worktree");
            restore = Req("restore", name);
            View(restore);
            Run(restore);
            File.Delete(Full(other));
            snap = repo.Refresh();
            restore = Req("restore", other);
            View(restore);
            Run(restore);
            Check(Read(other) == "另一个内容\n", "restore deleted file");

            const string renamed = "模块 B/新名.txt";
            cli.Write(new[] { "mv", "--", other, renamed });
            snap = repo.Refresh();
            Check(snap.Files[renamed].Old == other && View(Req("diff", renamed, "index")).text.Contains("rename from"), "staged rename");
            Run(Req("unstage", renamed));
            Check(snap.Files.ContainsKey(other) && !snap.Files.Values.Any(f => f.Staged), "unstage both sides of rename");
            toStage = Req("stage");
            toStage.paths = new[] { other, renamed };
            Run(toStage);
            Commit("改名", renamed);
            Check(Raw(Req("changed", "", "history", snap.head)).Contains("R100\0" + other + "\0" + renamed), "history rename");
            Check(Raw(Req("log", renamed)).Contains("初始版本"), "history follows renamed file");
            File.WriteAllBytes(Full("data.bin"), new byte[] { 0, 1, 2, 3 });
            snap = repo.Refresh();
            var binary = Req("restore", "data.bin");
            var bin = View(binary);
            Check(!bin.canRestore && !bin.canHunk && bin.text.Contains("Binary files"), "binary and untracked file protection");
            Reject(() => Run(binary), "不支持");
            Reject(() => Run(Req("stage", "../outside")), "项目已经改变");
            var staleIndex = Req("stage", "data.bin");
            cli.Write(new[] { "add", "--", "data.bin" });
            Reject(() => Run(staleIndex), "项目已经改变");
            Check(File.Exists(Full("data.bin")), "stale index is rejected");
        }

        public static int Main()
        {
            Console.OutputEncoding = Git.Utf8;
            try
            {
                Cases();
                Console.WriteLine("PASS: " + count);
                var target = Path.GetFullPath(Git.Data);
                if (Path.GetDirectoryName(target).TrimEnd('\\').Equals(Path.GetTempPath().TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)
                    && Path.GetFileName(target).StartsWith("ZhiLan-Checks-", StringComparison.Ordinal))
                {
                    foreach (string item in Directory.GetFiles(target, "*", SearchOption.AllDirectories))
                    { File.SetAttributes(item, FileAttributes.Normal); }
                    Directory.Delete(target, true);
                }
                return 0;
            }
            catch (Exception e) { Console.Error.WriteLine(e.ToString() + "\nTest directory: " + Git.Data); return 1; }
        }
    }
}
