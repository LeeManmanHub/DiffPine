// 真实 Git 冲突索引、应用与放弃操作的隔离回归。@author liy
using System;
using System.IO;
using System.Linq;

namespace DiffPine
{
    internal static partial class SyncTests
    {
        private static ConflictData Document(string path)
        {
            var request = RequestFor("conflict");
            request.path = path;
            return (ConflictData)repo.Dispatch(request);
        }

        private static Request Resolution(ConflictData file, string kind = "manual", string text = "")
        {
            var request = RequestFor("resolve");
            request.path = file.path;
            request.kind = kind;
            request.version = file.version;
            request.message = text;
            return request;
        }

        private static Request EndOperation(bool abort = false)
        {
            var request = RequestFor(abort ? "abortMerge" : "finishMerge");
            request.paths = repo.Refresh().Files.Values.Where(f => abort ? f.X != "?" && f.Y != "?" : f.Staged)
                .Select(f => f.Path).ToArray();
            request.message = "合并已确认的工作";
            return request;
        }

        private static void FreshMerge(string label)
        {
            alice = Init(label + "-工作区");
            server = Init(label + "-远端.git", true);
            bob = Init(label + "-协作端");
            repo = new Repository(alice.Root);
            alice.Write(new[] { "remote", "add", "origin", server.Root });
            bob.Write(new[] { "remote", "add", "origin", server.Root });
        }

        private static void ShareBase()
        {
            alice.Write(new[] { "push", "-qu", "origin", "main" });
            bob.Write(new[] { "fetch", "-q", "origin" });
            bob.Write(new[] { "switch", "-q", "--track", "-c", "main", "origin/main" });
        }

        private static void ConflictCases()
        {
            FreshMerge("三栏");
            string name = "src/模块 [1]/index.js";
            string other = "src/模块 2/index.js";
            const string mid = "\n// 一\n// 二\n// 三\n// 四\n";
            string basis = "let price = 5" + mid + "let size = 10" + mid + "console.log('base')";
            Commit(alice, name, basis);
            Commit(alice, other, "初始");
            ShareBase();
            Commit(bob,name,basis.Replace("5","8").Replace("10","30").Replace("base","remote"));
            PublishFromBob(other,"传入");
            string mine = Commit(alice,name,basis.Replace("5","6").Replace("10","25"));
            mine = Commit(alice,other,"当前");
            var plan = Plan("pull");
            Check(plan.mode == "resolve" && plan.incoming == 2 && plan.ticket != "" && Id(alice)==mine, "冲突预演只提供确认入口");
            var live = Apply(plan);
            Check(live.operation=="merge" && live.mergeHead==Id(bob) && live.Files.Values.Count(f=>f.Conflict)==2, "显式开始合并后接管两个冲突");
            Reject(() => Result(EndOperation()), "未解决");
            var doc = Document(name);
            Check(doc.text && doc.marked && doc.ancestor==basis+"\n" && doc.left.Contains("6") && doc.right.Contains("30") &&
                doc.rightName == "origin/main", "读取三份索引原文及来源分支");
            Check(doc.leftEdits.Count==2 && doc.rightEdits.Count==3 && doc.leftEdits[1][0]==5 && doc.leftEdits[1][1]==1, "Git 返回独立改动范围");
            Reject(()=>Result(Resolution(doc,"manual",doc.working)), "冲突标记");
            var draft = Resolution(doc,"manual","{\"text\":\"草稿\"}");
            draft.action = "saveDraft";
            repo.Dispatch(draft);
            repo = new Repository(alice.Root);
            Check(Document(name).draft == draft.message && Disk(name).Contains("<<<<<<<"), "草稿跨重启保留且不覆盖工作区");
            var current = Document(name);
            string path = Path.Combine(alice.Root,name);
            var time = File.GetLastWriteTimeUtc(path);
            File.WriteAllText(path,current.working.Replace("let","val"),Git.Utf8);
            File.SetLastWriteTimeUtc(path,time);
            Reject(()=>Result(Resolution(current,"manual","旧结果")), "被修改");
            Check(Disk(name).Contains("val price"),"保留外部同长度同时间的修改");
            var newer = Document(name);
            Check(newer.draft=="","不同工作区版本不会误载旧草稿");
            string result = "const 说明 = '本地与远端 ✓';\n// 手动编辑";
            var saved = Result(Resolution(newer,"manual",result));
            Check(saved.Files[other].Conflict && !saved.Files[name].Conflict && alice.Read("show",":"+name)==result &&
                File.ReadAllText(path,Git.Utf8)==result,"只暂存当前文件，精确保留中文与末行无换行");
            Check(Directory.GetFiles(repo.RecoveryRoot,"original.bin",SearchOption.AllDirectories).Any(f=>File.ReadAllText(f).Contains("val price")), "覆盖前备份冲突原文");
            var second = Document(other);
            Result(Resolution(second,"right"));
            Check(Disk(other)=="传入" && Id(alice,":"+other)==second.rightId,"整份采用右侧保持对象一致");
            var finish = EndOperation();
            finish.paths = new string[0];
            Reject(()=>Result(finish), "清单");
            var completed = Result(EndOperation());
            Check(completed.operation=="" && completed.Files.Count==0 && Id(alice,"HEAD^1")==mine && Id(alice,"HEAD^2")==Id(bob),
                "完成合并提交，保留双方历史");
            Check(Id(server)==Id(bob),"完成合并不会自动推送");
            Reject(()=>Result(EndOperation(true)),"没有可以中止");

            FreshMerge("删除");
            Commit(alice,"本地删.txt","原始一");
            Commit(alice,"对方删.txt","原始二");
            ShareBase();
            alice.Write(new[] {"rm","-q","--","本地删.txt"});
            Commit(alice,"对方删.txt","已修改");
            bob.Write(new[] {"rm","-q","--","对方删.txt"});
            PublishFromBob("本地删.txt","协作修改");
            Apply(Plan("pull"));
            var absent = Document("本地删.txt");
            Check(!absent.leftExists && absent.rightExists && absent.baseExists, "区分删除与空文件");
            var deletion = Resolution(absent,"left");
            Reject(()=>Result(deletion),"删除文件");
            deletion.confirmDelete = true;
            Result(deletion);
            Check(!File.Exists(Path.Combine(alice.Root,absent.path)),"明确确认后按所选侧删除");
            Result(Resolution(Document("对方删.txt"),"left"));
            Check(Disk("对方删.txt")=="已修改","保留修改侧的完整文件");
            var cancelled = Result(EndOperation(true));
            Check(cancelled.state == "" && cancelled.Files.Count==0 && Disk("对方删.txt")=="已修改","未提交时仍可中止并恢复原分支");

            FreshMerge("二进制");
            Commit(alice, "first","根");
            ShareBase();
            Put(alice,"conflict.bin","A\0one");
            alice.Write(new[] { "add", "--", "conflict.bin" });
            Commit(alice,"双方新增.txt","甲");
            Put(bob,"conflict.bin","B\0two");
            bob.Write(new[] { "add", "--", "conflict.bin" });
            PublishFromBob("双方新增.txt","乙");
            Apply(Plan("pull"));
            var bin = Document("conflict.bin");
            Check(!bin.text && bin.leftExists && bin.rightExists,"二进制只允许选择整份");
            Reject(()=>Result(Resolution(bin,"manual","伪文本")), "手动写入");
            Result(Resolution(bin,"right"));
            Check(Id(alice,":conflict.bin")==bin.rightId && Disk("conflict.bin")=="B\0two","整份采纳二进制不破坏字节");
            var both = Document("双方新增.txt");
            Check(!both.baseExists && both.leftEdits[0][1]==0 && both.leftEdits[0][3]==1,"双方新增没有共同祖先文件");
            string originalId = Id(alice);
            Put(alice,"个人笔记.txt","保留");
            Result(EndOperation(true));
            Check(Id(alice)==originalId && Disk("个人笔记.txt")=="保留" && Disk("conflict.bin")=="A\0one","中止合并保留未跟踪文件");
            ConflictRebase();
            ConflictSequencer();
            LocalMergeCases();
        }

        private static SyncPlan LocalPlan(string name, string tip)
        {
            var req = RequestFor("syncPreview");
            req.kind = "local"; req.target = name; req.oid = tip;
            return (SyncPlan)repo.Dispatch(req);
        }

        // 在完全没有远端的仓库内预演和合入，旧计划不得引用随后变化的分支。
        private static void LocalMergeCases()
        {
            alice = Init("本地合并");
            repo = new Repository(alice.Root);
            string start = Commit(alice,"base.txt","起点");
            alice.Write(new[] { "switch","-q","-c","review" });
            string tip = Commit(alice,"added.txt","增加代码");
            alice.Write(new[] { "switch","-q","main" });
            Reject(()=>LocalPlan("review",start),"预览已失效");
            Reject(()=>LocalPlan("main",start),"另一个本地分支");
            var preview = LocalPlan("review",tip);
            Check(preview.mode=="pull" && !preview.track && Id(alice)==start,"无远端也能预演本地快进");
            alice.Write(new[] { "branch","-f","review",start });
            Reject(()=>Apply(preview),"预览已失效");
            alice.Write(new[] { "branch","-f","review",tip });
            var ff = Apply(LocalPlan("review",tip));
            Check(ff.head==tip && ff.branch=="main" && ff.operation=="","快进合入仍停在当前分支");
            Check(LocalPlan("review",tip).ticket=="","已包含的分支不会重复合并");
            alice.Write(new[] { "switch","-q","review" });
            tip = Commit(alice,"feature.txt","分支代码");
            alice.Write(new[] { "switch","-q","main" });
            string mine = Commit(alice,"different.txt","主线代码");
            var plan = LocalPlan("review",tip);
            var merged = Apply(plan);
            Check(plan.mode=="merge" && merged.operation=="merge" && merged.head==mine &&
                merged.Files["feature.txt"].Staged,"无冲突的分叉合并仍保留暂存检查机会");
            var done = Result(EndOperation());
            Check(done.operation=="" && Id(alice,"HEAD^1")==mine && Id(alice,"HEAD^2")==tip &&
                Id(alice,"review")==tip && alice.Read("remote")=="","确认双亲历史后不改来源和远端");
        }

        // 其它工具发起的拣选、反向提交、补丁及 stash 冲突，都使用真实未合并索引。
        private static void ConflictSequencer()
        {
            alice = Init("顺序冲突");
            repo = new Repository(alice.Root);
            const string path = "review.txt";
            Commit(alice,path,"共同祖先");
            alice.Write(new[] { "switch","-q","-c","patch" });
            string patch = Commit(alice,path,"补丁行");
            var mail = alice.Exec(new[] { "format-patch","-1","--stdout",patch }).Require().Bytes;
            alice.Write(new[] { "switch","-q","main" });
            Commit(alice,path,"原分支改动");
            alice.Exec(new[] { "cherry-pick",patch },write:true).Require(1);
            var picked = Document(path);
            Check(repo.Refresh().operation == "cherry-pick" && picked.left=="原分支改动\n" && picked.right=="补丁行\n",
                "拣选冲突区分当前分支和补丁提交");
            Result(Resolution(picked,"manual","合入补丁\n"));
            Check(Result(EndOperation()).operation == "" && Disk(path)=="合入补丁","确认后继续拣选");
            string toRevert = Id(alice);
            Commit(alice,path,"后续改动");
            alice.Exec(new[] { "revert","--no-edit",toRevert },write:true).Require(1);
            var inverse = Document(path);
            Check(repo.Refresh().operation=="revert" && inverse.right=="原分支改动\n","反向提交右栏为逆向修改");
            Result(Resolution(inverse,"right"));
            Check(Result(EndOperation()).operation=="" && Disk(path)=="原分支改动","继续冲突中的反向提交");
            alice.Exec(new[] { "am","--3way" },mail,write:true).Require(128,1);
            var apply = Document(path);
            Check(repo.Refresh().operation=="am" && apply.left=="原分支改动\n" && apply.right=="补丁行\n","邮件补丁区分本地和传入");
            Result(Resolution(apply,"manual","审阅后的补丁\n"));
            Check(Result(EndOperation()).operation=="" && Disk(path)=="审阅后的补丁","确认后继续应用补丁");
            Put(alice,path,"临时保存");
            alice.Write(new[] { "stash","push","--quiet","--",path });
            var refId = Commit(alice,path,"新提交");
            alice.Exec(new[] { "stash","apply" },write:true).Require(1);
            var stashed = Document(path);
            Check(repo.Refresh().operation=="index" && stashed.left=="新提交\n" && stashed.right=="临时保存\n","暂存堆冲突只处理索引");
            var resolved = Result(Resolution(stashed,"right"));
            Check(resolved.operation=="" && resolved.Files[path].Staged && Id(alice)==refId && Disk(path)=="临时保存",
                "无进行中操作时回到普通暂存状态，不创建额外提交");
        }

        private static void ConflictRebase()
        {
            alice = Init("外部变基");
            repo = new Repository(alice.Root);
            string path = "example.txt";
            Commit(alice,path,"base");
            alice.Write(new[] { "switch","-q","-c","work" });
            Commit(alice,path,"我的本地提交");
            alice.Write(new[] { "switch","-q","main" });
            Commit(alice,path,"上游内容");
            alice.Write(new[] { "switch","-q","work" });
            alice.Exec(new[] { "rebase","main" },write:true).Require(1);
            var data = Document(path);
            Check(repo.Refresh().operation=="rebase" && data.left.Contains("我的本地") && data.right.Contains("上游"),"变基按用户视角显示双方");
            Result(Resolution(data,"left"));
            var snap = Result(EndOperation());
            Check(snap.state=="" && snap.branch=="work" && Disk(path)=="我的本地提交", "变基选左侧并继续重放");
        }
    }
}
