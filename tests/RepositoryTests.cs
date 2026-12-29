// 用独立的本地样例仓库验证 Git 写操作。@author liy
using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Web.Script.Serialization;

namespace DiffPine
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
            // 使用隔离目录验证首次运行、从旧版升级和两份数据并存的选择。
            string profiles = Path.Combine(Git.Data, "profiles");
            string current = Path.Combine(profiles, "DiffPine");
            string previous = Path.Combine(profiles, "ZhiLanGit");
            Check(Git.DataDirectory(profiles) == current, "fresh DiffPine profile");
            Directory.CreateDirectory(Path.Combine(previous, "MergeDrafts"));
            Check(Git.DataDirectory(profiles) == previous, "preserve existing profile on upgrade");
            Directory.CreateDirectory(current);
            Check(Git.DataDirectory(profiles) == current, "respect existing DiffPine profile");
            Environment.SetEnvironmentVariable("GIT_CONFIG_GLOBAL", Path.Combine(Git.Data, "empty.gitconfig"));
            Environment.SetEnvironmentVariable("GIT_CONFIG_NOSYSTEM", "1");
            cli = new Git(root);
            cli.Write(new[] { "init", "-b", "main" });
            cli.Write(new[] { "config", "user.name", "DiffPine QA" });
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
            // 标准输入的字节应与文件完全一致，包含 UTF-8 控制台下的首字节。@author liy
            string blob = cli.Exec(new[] { "hash-object", "--stdin" }, File.ReadAllBytes(Full(other))).Require().Text;
            Check(blob == cli.Read("hash-object", "--no-filters", "--", other), "Git stdin preserves UTF-8 bytes");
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

        // Windows 常见的 CRLF、无末尾换行、超大文件、不可见索引更新和工作树。
        private static void WindowsCases()
        {
            root = Path.Combine(Git.Data, "Windows CRLF");
            Directory.CreateDirectory(root);
            cli = new Git(root);
            cli.Write(new[] { "init", "-b", "main" });
            cli.Write(new[] { "config", "user.name", "DiffPine QA" });
            cli.Write(new[] { "config", "user.email", "checks@example.invalid" });
            cli.Write(new[] { "config", "core.autocrlf", "true" });
            repo = new Repository(root);
            const string eof = "子目录/测试 'a' - [1] 🚀.txt";
            const string keep = "index.vue";
            string baseline = String.Join("\r\n", Enumerable.Range(1,40).Select(i => "line" + i));
            string after = baseline.Replace("line3\r\n", "third\r\n").Replace("line40", "forty");
            Put(eof, baseline);
            Put(keep, "first\r\n");
            cli.Write(new[] { "add", "-A" });
            cli.Write(new[] { "commit", "-m", "初始换行" });
            Put(eof, after);
            snap = repo.Refresh();
            var stage = Req("hunk", eof);
            var p = View(stage);
            Check(p.canHunk && p.text.Contains("No newline at end of file"), "CRLF + no final newline");
            stage.hunk = 1;
            Run(stage);
            Check(cli.Read("show", ":" + eof).EndsWith("forty") && cli.Read("show", ":" + eof).Contains("line3\n"), "stage second CRLF hunk");
            var drop = Req("dropHunk", eof);
            View(drop);
            Run(drop);
            Check(Read(eof) == baseline.Replace("line40","forty"), "discard retains CRLF");
            var recovery = Req("recover");
            recovery.ticket = Record(eof);
            Run(recovery);
            Check(Read(eof) == after, "CRLF recovered byte-identically");

            Put(keep, "用户改动\r\n");
            snap = repo.Refresh();
            Run(Req("stage",keep));
            Put(keep, "新改动\r\n");
            var before = repo.Refresh();
            var req = Req("commit");
            req.token = before.token;
            req.message = "过期的确认";
            req.paths = new[] { keep, eof };
            Put(keep, "别的内容\r\n");
            cli.Write(new[] { "add", "--", keep });
            Put(keep, "新改动\r\n");
            Reject(() => Run(req), "项目已经改变");
            snap = repo.Refresh();
            Check(cli.Read("show", ":" + keep).Contains("别的内容") && Read(keep).Contains("新改动"), "staged content changed with same XY codes");
            Put("big.txt",new string('x', 2*1024*1024+8));
            snap = repo.Refresh();
            var large = View(Req("diff","big.txt"));
            Check(large.notice.Contains("2 MB") && !large.canRestore && !large.canHunk, "large untracked file limit");
            Run(Req("unstage", keep));
            var restoreIndex = Req("recover");
            restoreIndex.ticket = Record(keep);
            Run(restoreIndex);
            Check(cli.Read("show", ":" + keep) == "别的内容\n" && Read(keep) == "新改动\r\n", "recover unique staged version without changing disk");
            Run(Req("unstage", keep));
            var previousTicket = Record(keep);
            Run(Req("stage",keep));
            restoreIndex = Req("recover");
            restoreIndex.ticket = previousTicket;
            Reject(() => Run(restoreIndex), "暂存内容或分支提交已变化");
            Run(Req("unstage",keep));
            cli.Write(new[] { "rm", "--cached", "--", keep });
            snap = repo.Refresh();
            Check(snap.Files[keep].X=="D" && snap.Files[keep].Y=="?" && View(Req("diff",keep)).text.Contains("+新改动"), "untracked path reappears after rm --cached");
            Run(Req("unstage", keep));
            Check(Read(keep)=="新改动\r\n", "unstage removal keeps disk file");
            var child = Path.Combine(Git.Data, "linked branch");
            cli.Write(new[] { "worktree", "add", "-b", "worktree-test", child });
            repo = new Repository(child);
            snap = repo.Refresh();
            Check(snap.branch == "worktree-test" && snap.Files.Count==0, "linked worktree separate HEAD");
            File.WriteAllText(Path.Combine(child, keep), "worktree\r\n",Git.Utf8);
            snap = repo.Refresh();
            Run(Req("stage",keep));
            Commit("只在工作树提交",keep);
            Check(snap.head != cli.Read("rev-parse","HEAD").Trim() && Read(keep)=="新改动\r\n","linked worktree independent commit");
            Check(Raw(Req("log",keep)).Contains("只在工作树提交"), "history path with literal pathspec");
            var author = Req("log");
            author.query = "@DiffPine";
            Check(Raw(author).Contains("只在工作树提交"), "history author filter");
        }

        // 用同一份索引核验逐行、临时保存、远端配置和克隆的边界。@author liy
        private static void WorkspaceCases()
        {
            root = Path.Combine(Git.Data, "新功能");
            Directory.CreateDirectory(root);
            cli = new Git(root);
            cli.Write(new[] { "init", "-b", "main" });
            cli.Write(new[] { "config", "user.name", "liy" });
            cli.Write(new[] { "config", "user.email", "test@example.invalid" });
            cli.Write(new[] { "config", "core.autocrlf", "false" });
            string path = "模块 A/更新.txt";
            string baseline = "甲\n乙\n丙\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n";
            Put(path, baseline);
            cli.Write(new[] { "add", "--", path });
            cli.Write(new[] { "commit", "-m", "initial" });
            repo = new Repository(root);
            string modified = baseline.Replace("甲","新甲").Replace("乙","新乙") + "尾行\n";
            Put(path, modified);
            snap = repo.Refresh();
            var select = Req("lines", path);
            View(select);
            select.paths = new[] {"-1", "+1", "+14"};
            Run(select);
            Check(cli.Read("show", ":"+path) == baseline.Replace("甲","新甲")+"尾行\n" && Read(path)==modified, "按行跨块暂存");
            var stamp = snap.indexStamps[path];
            Put(path,modified+"更新\n");
            snap=repo.Refresh();
            Check(stamp==snap.indexStamps[path], "工作区变化保留索引审阅版本");
            Reject(()=>Run(select),"项目已经改变");
            var reverse = Req("lines", path, "index");
            View(reverse);
            reverse.paths = new[] {"+14"};
            Run(reverse);
            Check(cli.Read("show", ":"+path) == baseline.Replace("甲","新甲") && snap.indexStamps[path]!=stamp,"仅取消选中的新增行");
            var bad = Req("lines",path);
            View(bad);
            bad.paths=new[]{"+9999"};
            Reject(()=>Run(bad),"选中行");
            Put("only-index.txt","只在暂存区");
            cli.Write(new[] { "add", "--", "only-index.txt" });
            File.Delete(Full("only-index.txt"));
            Put("note.txt","临时");
            snap=repo.Refresh();
            var save=Req("shelfSave");
            save.message="订单";
            save.track=true;
            Run(save);
            Check(snap.Files.Count==0 && !File.Exists(Full("note.txt")), "保存包括未跟踪文件");
            string id=cli.Read("rev-parse","refs/stash").Trim();
            Check(Engine.Codec().Serialize(repo.Dispatch(Req("shelves"))).Contains(id),"列出真实记录");
            Check(Engine.Codec().Serialize(repo.Dispatch(Req("shelfFiles","","",id))).Contains("note.txt"),"预览未跟踪文件");
            Check(Engine.Codec().Serialize(repo.Dispatch(Req("shelfFiles","","",id))).Contains("only-index.txt"),"预览只存在于索引的暂存内容");
            var restore=Req("shelfApply","","",id);
            restore.track=true;
            Run(restore);
            Check(Read(path)==modified+"更新\n" && Read("note.txt")=="临时" && cli.Read("show", ":"+path)==baseline.Replace("甲","新甲"),"恢复暂存与工作区");
            Check(cli.Read("rev-parse","refs/stash").Trim()==id,"保留原始 stash");
            Reject(()=>Run(Req("shelfApply","","",id)), "请先提交");
            var remote=Req("remoteEdit","","add");
            remote.remote="demo";
            remote.source=Path.Combine(Git.Data,"本机远端.git");
            Run(remote);
            Check(cli.Read("remote").Trim()=="demo","添加远端");
            var version=((BranchList)repo.Dispatch(Req("branches"))).remotes[0].version;
            var edit=Req("remoteEdit","","fetch");
            edit.remote="demo";edit.version=version;edit.source=Path.Combine(Git.Data,"其他.git");
            Run(edit);
            Check(cli.Read("remote","get-url","demo").Trim()==edit.source,"更新远端");
            Reject(()=>Run(edit),"远端配置已变化");
            var badName = Req("remoteEdit", "", "rename");
            badName.remote = "demo";
            badName.target = "team/test";
            badName.version = ((BranchList)repo.Dispatch(Req("branches"))).remotes[0].version;
            Reject(() => Run(badName), "远端名");
            foreach(string kind in new[]{"push","rename","remove"})
            {
                var op=Req("remoteEdit","",kind);
                var info=((BranchList)repo.Dispatch(Req("branches"))).remotes[0];
                op.remote=info.name;op.version=info.version;op.target="team";op.source=remote.source;
                Run(op);
                Check(kind=="remove" ? cli.Read("remote").Trim()=="" : kind=="rename" ? cli.Read("remote").Trim()=="team" :
                    cli.Read("remote","get-url","--push","demo").Trim()==remote.source,"管理远端 "+kind);
            }
            var destination=Path.Combine(Git.Data,"克隆 副本");
            Reject(()=>Repository.Clone("ext::invalid",destination),"有效的仓库地址");
            Reject(()=>Repository.Clone("https://user:password@example.invalid/a",destination),"凭据");
            Repository.Clone(root,destination);
            Check(new Repository(destination).Refresh().head==snap.head && !File.Exists(Path.Combine(destination,"note.txt")), "只克隆提交内容");
            Reject(()=>Repository.Clone(root,destination),"目标目录");
            CheckpointCases(path);
        }

        // 整个演练使用临时仓库和独立的测试数据目录。
        private static void CheckpointCases(string path)
        {
            var original = Read(path);
            string mark = snap.stamps[path];
            var time = File.GetLastWriteTimeUtc(Full(path));
            File.SetLastWriteTimeUtc(Full(path),time.AddSeconds(1));
            Check(repo.Refresh().stamps[path] == mark, "只改变时间不作废内容审阅");
            Put(path,original.Replace("新甲","新丙"));
            File.SetLastWriteTimeUtc(Full(path),time);
            Check(repo.Refresh().stamps[path] != mark,"同大小、同时间的文件改动会触发复查");
            Put(path,original);
            snap = repo.Refresh();
            var index = cli.Read("ls-files","--stage");
            var create = Req("pointCreate");
            create.context = 32;
            create.paths = new[] { "note.txt" };
            create.message = "开发前";
            repo.Dispatch(create);
            var dir = Directory.GetDirectories(Path.Combine(Git.Data, "Checkpoints"))[0];
            string first = Path.GetFileName(Directory.GetDirectories(dir).Single());
            Check(!Engine.Codec().Deserialize<Point>(File.ReadAllText(Path.Combine(dir,first,"point.json"))).entries.ContainsKey("note.txt"), "检查点排除规则");
            Put(path, original.Replace("新甲","第一处").Replace("更新","第二处"));
            Put("note.txt","保留");
            Put("模块 A/新建.txt","新增");
            snap = repo.Refresh();
            create.token = snap.token;
            create.message = "第二版";
            repo.Dispatch(create);
            var second = Directory.GetDirectories(dir).Select(Path.GetFileName).Single(x => x != first);
            var compare = Req("pointCompare");
            compare.source = first;
            compare.target = second;
            var pair = repo.Dispatch(compare);
            var data = Engine.Codec().Serialize(pair);
            Check(data.Contains("新建.txt") && data.Contains("更新.txt") && !data.Contains("note.txt"), "两次检查点比较");
            var diff = Req("pointDiff",path);
            diff.ticket = (string)pair.GetType().GetProperty("ticket").GetValue(pair);
            Check(!((Preview)repo.Dispatch(diff)).canRestore,"历史对比只读");
            compare.target = "";
            Func<string> ticket = () => {
                compare.token = snap.token;
                var state = repo.Dispatch(compare);
                return (string)state.GetType().GetProperty("ticket").GetValue(state);
            };
            diff.ticket = ticket();
            var view = (Preview)repo.Dispatch(diff);
            Check(view.canHunk && view.text.Contains("第一处"),"读取工作区与检查点差异");
            var block = Req("pointRestore",path,"block");
            block.ticket = diff.ticket;
            block.version = view.version;
            Run(block);
            Check(Read(path) == original.Replace("更新","第二处"), "恢复单个区块保留其他修改");
            var folder = Req("pointRestore",path);
            folder.paths = new[] {path,"模块 A/新建.txt"};
            folder.ticket = ticket();
            Reject(() => Run(folder), "需要确认");
            folder.confirmDelete = true;
            Put(path,"外部改动");
            Reject(() => Run(folder), "项目已经改变");
            Check(Read(path) == "外部改动" && File.Exists(Full("模块 A/新建.txt")), "过期比较不会覆盖文件");
            snap = repo.Refresh();
            folder.token = snap.token;
            folder.ticket = ticket();
            Run(folder);
            Check(Read(path) == original && !File.Exists(Full("模块 A/新建.txt")) && Read("note.txt") == "保留", "目录恢复与排除");
            Check(cli.Read("ls-files","--stage") == index, "检查点不会改变索引");
            var drop = Req("pointDelete");
            drop.paths = new[] {first};
            repo.Dispatch(drop);
            Check(Directory.GetDirectories(dir).Length == 1, "只清理指定记录");
        }

        // 选择性提交只在测试目录中运行，独立读取 HEAD、真实暂存区及工作区。@author liy
        private static void SelectionCases()
        {
            root = Path.Combine(Git.Data, "选择提交");
            Directory.CreateDirectory(root);
            cli = new Git(root);
            cli.Write(new[] { "init", "-b", "main" });
            cli.Write(new[] { "config", "user.name", "DiffPine QA" });
            cli.Write(new[] { "config", "user.email", "checks@example.invalid" });
            cli.Write(new[] { "config", "core.autocrlf", "false" });
            const string keep = "待办 [1].js", old = "原文件.txt", next = "改名.txt", other = "--notes";
            Put(keep, "cached\n");
            Put(old, "old\n");
            Put(other, "base\n");
            cli.Write(new[] { "add", "--", keep, old });
            Put(keep, "work\n");
            repo = new Repository(root);
            snap = repo.Refresh();
            var first = Req("commit", old, "selected");
            first.paths = new[] { old, other };
            first.message = "首次只提交所选文件";
            Run(first);
            Check(cli.Read("ls-tree","--name-only","HEAD").Contains(other) && cli.Read("show","HEAD:"+old)=="old\n" &&
                snap.Files.Count==1 && snap.Files[keep].Staged && snap.Files[keep].Pending, "首次提交可混选未跟踪和已暂存文件");
            Check(cli.Read("show",":"+keep)=="cached\n" && Read(keep)=="work\n","排除的暂存文件及后续修改均保留");
            cli.Write(new[] { "mv", "--", old, next });
            File.Delete(Full(other));
            snap = repo.Refresh();
            var rename = Req("commit", next, "selected");
            rename.message = "只提交重命名和删除";
            rename.paths = new[] { next, other };
            Run(rename);
            Check(cli.Read("ls-tree","--name-only","HEAD").Trim()==next && snap.Files.Count==1 &&
                snap.Files[keep].Staged && cli.Read("show",":"+keep)=="cached\n", "重命名及工作区删除同时提交，未选条目不变");
            var stale = Req("commit", keep, "selected");
            stale.message = "不得提交过期请求";
            Put(keep, "changed later\n");
            Reject(() => Run(stale), "项目已经改变");
            snap = repo.Refresh();
            var blocked = Req("commit", keep, "selected");
            blocked.message = "模拟钩子拒绝提交";
            string before = snap.head;
            string original = cli.Read("ls-files","--stage");
            Put(".git/hooks/pre-commit", "#!/bin/sh\nexit 1\n");
            bool rejected = false;
            try { Run(blocked); }
            catch (InvalidOperationException) { rejected = true; }
            Check(rejected && cli.Read("rev-parse","HEAD").Trim()==before && cli.Read("ls-files","--stage")==original &&
                Read(keep)=="changed later\n", "钩子拒绝后不改变 HEAD、索引和工作区");
            Check(Directory.GetFiles(Full(".git"),"diffpine-index-*").Length==0, "成功和失败后均清理临时索引");
        }

        public static int Main()
        {
            Console.OutputEncoding = Git.Utf8;
            try
            {
                Cases();
                WindowsCases();
                WorkspaceCases();
                SelectionCases();
                Console.WriteLine("PASS: " + count);
                var target = Path.GetFullPath(Git.Data);
                if (Path.GetDirectoryName(target).TrimEnd('\\').Equals(Path.GetTempPath().TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)
                    && Path.GetFileName(target).StartsWith("DiffPine-Checks-", StringComparison.Ordinal))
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
