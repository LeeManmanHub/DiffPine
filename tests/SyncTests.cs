// 两个工作区与一个本地裸仓库，验证同步行为和失败时的保护。@author liy
using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;

namespace DiffPine
{
    internal static partial class SyncTests
    {
        private static Git alice, bob, server;
        private static Repository repo;
        private static int count;
        private static string root;

        private static void Check(bool ok, string name)
        {
            if (!ok) { throw new Exception("FAIL " + name); }
            Console.WriteLine("ok {0,2}  {1}", ++count, name);
        }

        private static void Reject(Action action, string reason)
        {
            try { action(); }
            catch (InvalidOperationException ex)
            {
                if (!ex.Message.Contains(reason)) { throw; }
                Check(true, "拒绝 " + reason);
                return;
            }
            throw new Exception("未拒绝 " + reason);
        }

        private static Git Init(string name, bool bare = false)
        {
            string dir = Path.Combine(root, name);
            Directory.CreateDirectory(dir);
            var git = new Git(dir);
            var args = new List<string> { "init", "-q", "-b", "main" };
            if (bare) { args.Add("--bare"); }
            git.Write(args);
            if (!bare)
            {
                git.Write(new[] { "config", "user.name", "测试 " + name });
                git.Write(new[] { "config", "user.email", "fixture@example.invalid" });
                git.Write(new[] { "config", "core.autocrlf", "false" });
            }
            return git;
        }

        private static void Put(Git git, string name, string text)
        {
            string file = Path.Combine(git.Root, name);
            Directory.CreateDirectory(Path.GetDirectoryName(file));
            File.WriteAllText(file, text + "\n", Git.Utf8);
        }

        private static string Commit(Git git, string name, string text)
        {
            Put(git, name, text);
            git.Write(new[] { "add", "--", name });
            git.Write(new[] { "commit", "-q", "-m", text });
            return Id(git);
        }

        private static string Id(Git git, string reference = "HEAD")
        { return git.Read("rev-parse", "--verify", reference).Trim(); }

        private static string Disk(string name)
        { return File.ReadAllText(Path.Combine(alice.Root, name), Git.Utf8).TrimEnd('\r','\n'); }

        private static Request RequestFor(string action)
        {
            var snap = repo.Refresh();
            return new Request { repo = repo.Root, token = snap.token, action = action };
        }

        private static BranchList List()
        { return (BranchList)repo.Dispatch(RequestFor("branches")); }

        private static Request RemoteRequest(string action, string remote = "origin")
        {
            var req = RequestFor(action);
            req.remote = remote;
            req.version = List().remotes.First(r => r.name == remote).version;
            return req;
        }

        private static SyncPlan Plan(string direction, string branch = "main", bool track = false, string remote = "origin")
        {
            var req = RemoteRequest("syncPreview",remote);
            req.target = branch;
            req.kind = direction;
            req.track = track;
            return (SyncPlan)repo.Dispatch(req);
        }

        private static Snapshot Result(Request req)
        {
            object response = repo.Dispatch(req);
            return (Snapshot)response.GetType().GetProperty("snapshot").GetValue(response);
        }

        private static Snapshot Apply(SyncPlan plan)
        {
            return Result(new Request { repo = repo.Root, token = plan.snapshot.token, action = "syncApply", ticket = plan.ticket });
        }

        private static Request BranchRequest(string kind, string name, string source = "")
        {
            var req = RequestFor("switch");
            req.kind = kind;
            req.target = name;
            req.source = source;
            req.remote = "origin";
            if (kind == "new") { req.oid = Id(alice); }
            else if (kind == "remote") { req.oid = Id(alice, "refs/remotes/origin/" + source); }
            else { req.oid = Id(alice, "refs/heads/" + name); }
            return req;
        }

        private static Snapshot Switch(string kind, string name, string source = "")
        { return Result(BranchRequest(kind, name, source)); }

        private static void PublishFromBob(string name, string content)
        {
            Commit(bob, name, content);
            bob.Write(new[] { "push", "origin", "HEAD:refs/heads/main" });
        }

        private static void RemoteCases()
        {
            server = Init("远端项目 [1].git", true);
            alice = Init("本地 A");
            bob = Init("协作 B");
            repo = new Repository(alice.Root);
            Check(List().remotes.Count == 0 && List().branch == "main", "空仓库可列分支");
            alice.Write(new[] { "remote", "add", "origin", server.Root });
            bob.Write(new[] { "remote", "add", "origin", server.Root });
            Reject(() => Plan("push"), "首次提交");
            string start = Commit(alice, "src/首页.txt", "初始提交");
            var publish = Plan("push", track:true);
            Check(publish.mode == "publish" && publish.outgoing == 1 && publish.raw.Contains("初始提交"), "首次发布预览");
            Check(server.Read("for-each-ref", "refs/heads") == "", "预览未写入远端");
            Apply(publish);
            var branches = List();
            Check(Id(server) == start && branches.upstream == "origin" && branches.target == "main", "首次推送自动关联上游");
            Check(Plan("pull").mode == "current" && Plan("push").mode == "current", "一致时不提交");
            bob.Write(new[] { "fetch", "origin" });
            bob.Write(new[] { "switch", "--track", "-c", "main", "origin/main" });
            PublishFromBob("src/首页.txt", "协作提交一");
            string peer = Id(bob);
            var pull = Plan("pull");
            Check(pull.mode == "pull" && pull.incoming == 1 && pull.tip == peer && Id(alice) == start, "拉取预览不动 HEAD");
            Check(Disk("src/首页.txt") == "初始提交" && pull.raw.Contains("协作提交一"), "核对远端内容");
            Apply(pull);
            Check(Id(alice) == peer && Disk("src/首页.txt") == "协作提交一", "快进到预览提交");
            Reject(() => Apply(pull), "已经改变");

            string local = Commit(alice, "src/本地.txt", "本地新功能");
            Put(alice, "draft.md", "未跟踪草稿");
            Put(alice, "staged.md", "暂存中");
            alice.Write(new[] { "add", "--", "staged.md" });
            var push = Plan("push");
            Check(push.mode == "push" && push.outgoing == 1 && push.raw.Contains("本地新功能"), "只推送已提交内容");
            Apply(push);
            Check(Id(server) == local && !server.Read("ls-tree", "-r", "HEAD").Contains("staged.md") &&
                repo.Refresh().Files["staged.md"].Staged && Disk("draft.md") == "未跟踪草稿", "保留暂存和未跟踪数据");
            alice.Write(new[] { "commit", "-q", "-m", "本地第二笔" });
            var expired = Plan("push");
            Commit(alice, "draft.md", "本地第三笔");
            Reject(() => Apply(expired), "已经改变");
            Check(Id(server) == local, "旧预览没有发出新提交");
            var full = Plan("push");
            Check(full.outgoing == 2, "多笔提交计数");
            Apply(full);
            bob.Write(new[] { "pull", "--ff-only", "origin", "main" });
            PublishFromBob("other.txt", "同事的修改");
            string diverged = Commit(alice, "mine.txt", "本地修改");
            Reject(() => Plan("push"), "先拉取");
            var merge = Plan("pull");
            Check(merge.mode == "merge" && merge.incoming == 1 && merge.outgoing == 1 && Id(alice) == diverged, "分叉可预演且需确认");
            Apply(merge);
            Check(Id(alice,"HEAD^1") == diverged && Id(alice,"HEAD^2") == Id(bob) && Disk("other.txt") == "同事的修改", "保留双亲的合并");
            Apply(Plan("push"));
            bob.Write(new[] { "pull", "--ff-only", "origin", "main" });
            PublishFromBob("src/首页.txt", "冲突远端");
            Put(alice, "src/首页.txt", "未提交本地");
            var collision = Plan("pull");
            Check(collision.mode == "blocked" && collision.ticket == "" && Disk("src/首页.txt") == "未提交本地", "保护未提交的同一路径");
            string conflict = Commit(alice, "src/首页.txt", "冲突本地");
            var blocked = Plan("pull");
            Check(blocked.mode == "resolve" && blocked.ticket != "" && blocked.notice.Contains("冲突") && Id(alice) == conflict && repo.Refresh().state == "", "冲突预演不留合并状态");
            var stale = new Request { repo = repo.Root, token = blocked.snapshot.token, action = "syncApply", ticket = "not-approved" };
            Reject(() => Result(stale), "预览已失效");
            Check(Disk("src/首页.txt") == "冲突本地", "冲突时不写工作区");
        }

        private static void BranchCases()
        {
            const string feature = "feature/筛选-v2";
            string main = Id(alice);
            Put(alice,"scratch.md","未提交");
            Check(Switch("new", feature).branch == feature && Disk("scratch.md") == "未提交", "带未提交改动新建中文分支");
            string tip = Commit(alice,"scratch.md","已完成");
            var firstPush = Plan("push",feature,true);
            Apply(firstPush);
            Check(Id(server, "refs/heads/" + feature) == tip && List().target == feature, "新分支首推");
            Check(server.Read("for-each-ref","--format=%(refname)","refs/heads/").Split('\n').Length == 3, "没有推送其他分支");
            Put(alice,"src/首页.txt","应携带的编辑");
            Check(Switch("local", "main").head == main && Disk("src/首页.txt") == "应携带的编辑", "切换时保留无关改动");
            Put(alice,"scratch.md","不可覆盖");
            Reject(() => Switch("local",feature),"目标版本也修改");
            Check(Disk("scratch.md") == "不可覆盖" && Id(alice)==main,"切换失败保留原路径内容");
            Commit(alice,"scratch.md","保留本地内容");
            Commit(alice,"src/首页.txt","应携带的编辑");
            bob.Write(new[] { "switch", "-c", "team/releases/v1" });
            string published = Commit(bob, "team.txt","团队版本");
            bob.Write(new[] { "push", "origin", "HEAD:refs/heads/team/releases/v1" });
            string before = Id(alice);
            Result(RemoteRequest("fetch"));
            Check(Id(alice) == before && List().others.Any(b => b.remote == "origin" && b.name == "team/releases/v1"), "获取远端分支不动当前工作区");
            var tracked = Switch("remote","release-review","team/releases/v1");
            Check(tracked.head == published && List().target == "team/releases/v1" && List().upstream=="origin", "远端分支另起本地名称并跟踪");
            Check(Disk("team.txt") == "团队版本", "远端检出内容正确");
            Reject(() => Switch("new","-B"),"有效的分支");
            Reject(() => Switch("new","@{-1}"),"有效的分支");
            Reject(() => Switch("new","bad..name"),"分支名称无效");
            Reject(() => Switch("new","main"),"同名分支");
            var req = BranchRequest("local","main");
            alice.Write(new[] { "update-ref","refs/heads/main", tip, before });
            Reject(() => Result(req),"目标分支已变化");
            var worktree = Path.Combine(root,"关联工作树");
            alice.Write(new[] { "worktree","add","-q",worktree,"main" });
            Check(List().locals.First(b => b.name=="main").occupied,"识别其他工作树占用");
            Reject(() => Switch("local","main"),"另一个工作树");
            alice.Write(new[] { "switch","--detach","HEAD" });
            Check(List().branch == "", "识别分离 HEAD");
            Reject(() => Plan("push"),"请先切换");
            Check(Switch("local","release-review").head==published,"可从分离 HEAD 回到本地分支");
        }

        private static void GuardCases()
        {
            var dummy = Init("备用仓库.git", true);
            var draft = Plan("push","new-target");
            alice.Write(new[] { "remote", "set-url", "--push", "origin", dummy.Root });
            Reject(() => Apply(draft), "远端配置已变化");
            Check(dummy.Read("for-each-ref") == "", "预览后换地址不会误推");
            alice.Write(new[] { "remote","set-url","--add","--push","origin",server.Root });
            Reject(() => Plan("push","new-target"),"多个推送地址");
            alice.Write(new[] { "config","--unset-all","remote.origin.pushurl" });
            alice.Write(new[] { "config","remote.origin.mirror","true" });
            Reject(() => Plan("push","mirror"),"镜像远端");
            alice.Write(new[] { "config","--unset","remote.origin.mirror" });
            var fake = RemoteRequest("syncPreview");
            fake.kind="push"; fake.remote=dummy.Root; fake.target="main";
            Reject(() => repo.Dispatch(fake),"已配置的远端");
            Reject(() => Plan("pull","missing-branch"), "没有这个分支");
            Check(Repository.DisplayRemote("https://demo:secret@host/repo.git?access_token=123") == "https://host/repo.git", "隐藏地址中的凭据和参数");
            Check(!Repository.CleanNetworkMessage("fatal: https://alice:pass@test/repo.git?key=foo").Contains("pass"), "错误信息也隐藏凭据");
            string remoteRef="team/releases/v1";
            Commit(alice, "after.txt","先预览");
            var racing = Plan("push",remoteRef);
            string peer = Commit(bob,"another.txt","同时提交");
            bob.Write(new[] { "push", "origin", "HEAD:refs/heads/" + remoteRef });
            Reject(() => Apply(racing),"先拉取");
            Check(Id(server, "refs/heads/" + remoteRef)==peer,"不覆盖并发推送");
        }

        // 远端已有同版本、本地忽略文件、过期预览与用户自定义推送配置。
        private static void EdgeCases()
        {
            server = Init("额外演练.git", true);
            alice = Init("额外工作区");
            bob = Init("额外协作端");
            repo = new Repository(alice.Root);
            string initial = Commit(alice, ".gitignore", "cache.txt");
            // 先创建远端分支，再配置 origin，避免部分 Git 版本按相同 URL 自动更新跟踪引用。@author liy
            alice.Write(new[] { "push", server.Root, "HEAD:refs/heads/ready" });
            alice.Write(new[] { "remote", "add", "origin", server.Root });
            Check(alice.Read("for-each-ref", "refs/remotes/") == "", "已有远端分支但本机尚无跟踪记录");
            var existing = Plan("push","ready",true);
            Check(existing.mode == "track" && existing.outgoing == 0, "相同提交只需设置上游");
            Apply(existing);
            Check(Id(alice, "@{upstream}") == initial && List().target == "ready", "补齐跟踪引用后建立上游");
            alice.Write(new[] { "remote", "add", "TeamFork", server.Root });
            alice.Write(new[] { "config", "remote.pushDefault", "TeamFork" });
            var split = List();
            Check(split.preferredPush == "TeamFork" && split.upstream == "origin", "不同的拉取和推送远端");
            alice.Write(new[] { "config", "branch.main.pushRemote", "origin" });
            Check(List().preferredPush == "origin", "优先使用当前分支的推送远端");
            Check(Repository.DisplayRemote("https://me:secret@host/team@demo/repo.git?token=m") == "https://host/team@demo/repo.git", "脱敏保留地址中的团队路径");
            bob.Write(new[] { "remote", "add", "origin", server.Root });
            bob.Write(new[] { "fetch", "origin" });
            bob.Write(new[] { "switch", "--track", "-c", "ready", "origin/ready" });
            Put(bob, "cache.txt", "远端文件");
            bob.Write(new[] { "add", "-f", "--", "cache.txt" });
            bob.Write(new[] { "commit", "-q", "-m", "添加同名文件" });
            bob.Write(new[] { "push", "origin", "HEAD:refs/heads/ready" });
            Put(alice, "cache.txt", "本地忽略文件");
            var incoming = Plan("pull","ready");
            Check(List().locals.Single().delta == "[behind 1]", "列表显示本地分支落后数量");
            Reject(() => Apply(incoming), "overwritten");
            Check(Id(alice) == initial && Disk("cache.txt") == "本地忽略文件", "拉取不会覆盖本地忽略的同名文件");
            Reject(() => Switch("remote", "other", "ready"), "overwritten");
            Check(Disk("cache.txt") == "本地忽略文件" && List().branch == "main", "切换失败后忽略文件和原分支不变");
            var old = Plan("push", "time-check");
            old.expires = DateTime.UtcNow.AddSeconds(-1);
            Reject(() => Apply(old), "预览已失效");
            var next = Plan("push","already-checked");
            Plan("push","replaced");
            Reject(() => Apply(next), "预览已失效");
            alice.Write(new[] { "config", "remote.origin.push", "+refs/heads/*:refs/heads/*" });
            alice.Write(new[] { "config", "push.followTags", "true" });
            alice.Write(new[] { "tag", "-a", "-m", "本地标签", "sample" });
            Apply(Plan("push","only-target"));
            Check(server.Read("for-each-ref","refs/tags","refs/heads/main","refs/heads/replaced") == "" &&
                Id(server,"refs/heads/only-target") == initial, "推送不会带上其他分支和自动跟随的标签");
        }

        public static int Main(string[] args)
        {
            Console.OutputEncoding = Git.Utf8;
            root = Git.Data;
            Environment.SetEnvironmentVariable("GIT_ALLOW_PROTOCOL","file");
            Environment.SetEnvironmentVariable("GIT_CONFIG_GLOBAL",Path.Combine(root,"empty.gitconfig"));
            Environment.SetEnvironmentVariable("GIT_CONFIG_NOSYSTEM","1");
            try
            {
                if (!args.Contains("--conflict-only"))
                {
                    RemoteCases();
                    BranchCases();
                    GuardCases();
                    EdgeCases();
                }
                ConflictCases();
                var path = Path.GetFullPath(root);
                if (Path.GetDirectoryName(path).TrimEnd('\\').Equals(Path.GetTempPath().TrimEnd('\\'),StringComparison.OrdinalIgnoreCase) &&
                    Path.GetFileName(path).StartsWith("DiffPine-Checks-",StringComparison.Ordinal))
                {
                    foreach (string item in Directory.GetFiles(path, "*", SearchOption.AllDirectories))
                    { File.SetAttributes(item, FileAttributes.Normal); }
                    Directory.Delete(path, true);
                }
                Console.WriteLine("PASS sync: " + count);
                return 0;
            }
            catch (Exception ex) { Console.Error.WriteLine(ex + "\nTest location: " + root); return 1; }
        }
    }
}
