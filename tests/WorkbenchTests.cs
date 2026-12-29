// 仅在测试模式生成的独立目录里执行，覆盖审阅、历史写入与分离工作区。@author liy
using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Collections.Generic;

namespace DiffPine
{
    internal static class WorkbenchTests
    {
        private static string root;
        private static Repository repo;
        private static Git git;
        private static Snapshot snap;
        private static int count;

        private static void Check(bool condition, string title)
        {
            if (!condition) { throw new InvalidOperationException("FAIL " + title); }
            Console.WriteLine("ok {0,2}  {1}", ++count, title);
        }

        private static void Denied(Action action, string expected)
        {
            try { action(); }
            catch (InvalidOperationException error)
            {
                Check(error.Message.Contains(expected), "拦截 " + expected + " / " + error.Message);
                return;
            }
            throw new InvalidOperationException("未拦截 " + expected);
        }

        private static void Init(string name)
        {
            root = Path.Combine(Git.Data, name);
            Directory.CreateDirectory(root);
            git = new Git(root);
            git.Write(new[] { "init", "-b", "main" });
            git.Write(new[] { "config", "user.name", "DiffPine QA" });
            git.Write(new[] { "config", "user.email", "review@example.invalid" });
            git.Write(new[] { "config", "core.autocrlf", "false" });
            repo = new Repository(root);
        }

        private static void Put(string name, string value)
        {
            var file = Path.Combine(root, name);
            Directory.CreateDirectory(Path.GetDirectoryName(file));
            File.WriteAllText(file, value, Git.Strict);
        }

        private static string Disk(string name) { return File.ReadAllText(Path.Combine(root, name), Git.Strict); }
        private static string Stage(string name) { return git.Read("show", ":" + name); }

        private static string Commit(string title)
        {
            git.Write(new[] { "add", "-A" });
            git.Write(new[] { "commit", "-m", title });
            snap = repo.Refresh();
            return snap.head;
        }

        private static Request Ask(string action, string path = "", string kind = "work")
        {
            return new Request { repo = root, token = snap.token, action = action, path = path, kind = kind };
        }

        private static Dictionary<string, object> Data(Request req)
        {
            var json = Engine.Codec();
            return json.Deserialize<Dictionary<string, object>>(json.Serialize(repo.Dispatch(req)));
        }

        private static void Run(Request req)
        {
            object result = repo.Dispatch(req);
            snap = (Snapshot)result.GetType().GetProperty("snapshot").GetValue(result, null);
        }

        private static Request Preview(string op, string target, string message = "", bool staged = false)
        {
            var req = Ask("historyPreview", "", op);
            req.target = target;
            req.message = message;
            req.track = staged;
            req.version = (string)Data(req)["version"];
            req.action = "historyApply";
            return req;
        }

        private static void Review()
        {
            Init("目录审阅");
            const string a = "orders/[id].txt", b = "orders/i.txt", fresh = "orders/新文件.txt";
            Put(a, "旧\n");
            Put(b, "保留\n");
            Put(".gitignore", "*.tmp\n");
            Commit("订单起点");
            Put("users/readme.txt", "另一个模块\n");
            Commit("用户模块");
            Check(((string)Data(Ask("log", "orders", "folder"))["raw"]).Contains("订单起点") &&
                !((string)Data(Ask("log", "orders", "folder"))["raw"]).Contains("用户模块"), "目录历史按精确路径隔离");
            var search = Ask("log");
            search.query = "代码:另一个模块";
            Check(((string)Data(search)["raw"]).Contains("用户模块"), "按增删代码搜索历史");
            using (var watch = repo.MonitorChanges())
            {
                for (int i = 0; i < 100; i++) { Put(b, "并发保存 " + i + "\n"); }
                Check(SpinWait.SpinUntil(watch.Take, 5000) && !watch.Take(), "百次保存合并刷新信号");
            }
            Put(a, "暂存版\n");
            git.Write(new[] { "add", "--", a });
            Put(a, "暂存版   \r\n");
            Put("orders/save.tmp", "本机");
            Put(fresh, "一\r\n二\r\n三");
            snap = repo.Refresh();
            var hidden = Ask("diff", a);
            hidden.space = "all";
            var view = (Preview)repo.Dispatch(hidden);
            Check(!view.canHunk && !view.canLines && !view.text.Contains("@@") && view.notice != "", "忽略空白时禁止局部操作");
            var drop = Ask("discardFiles", "orders");
            drop.paths = new[] { a, fresh };
            Denied(() => Run(drop), "目录清单");
            Check(Disk(a) == "暂存版   \r\n", "预检失败不丢弃");
            drop.paths = new[] { a };
            Run(drop);
            Check(Disk(a) == "暂存版\n" && Stage(a) == Disk(a) && Disk(b) == "并发保存 99\n" &&
                Disk("orders/save.tmp") == "本机" && Disk(fresh).Contains("三"), "限定目录丢弃保持索引、新文件、同名和忽略文件");
            var diff = Ask("backupDiff");
            diff.ticket = Directory.GetDirectories(repo.RecoveryRoot).Select(Path.GetFileName).OrderByDescending(x => x).First();
            Check(((Preview)repo.Dispatch(diff)).text.Contains("+暂存版   "), "可比较最新原始备份");
            var line = Ask("diff", fresh);
            view = (Preview)repo.Dispatch(line);
            Check(view.canLines && !view.canHunk, "新文件支持选行");
            line.action = "lines";
            line.paths = new[] { "+1", "+3" };
            line.version = view.version;
            Run(line);
            Check(Stage(fresh) == "一\r\n三" && Disk(fresh) == "一\r\n二\r\n三", "只添加新文件部分行，原件无变化");
            var undo = Ask("diff", fresh, "index");
            undo.version = ((Preview)repo.Dispatch(undo)).version;
            undo.action = "lines";
            undo.paths = new[] { "+2" };
            Run(undo);
            Check(Stage(fresh) == "一\r\n" && Disk(fresh).EndsWith("三"), "取消暂存新增行不改磁盘");
        }

        private static void Shelves()
        {
            Init("临时保存");
            const string a = "src/任务 A.txt", b = "src/任务 B.txt", c = "src/[临时].txt";
            Put(a, "A"); Put(b, "B"); Commit("起点");
            Put(a, "A1"); Put(b, "B1");
            git.Write(new[] { "add", "--", a, b });
            Put(a, "A2"); Put(b, "B2"); Put(c, "未跟踪");
            snap = repo.Refresh();
            var save = Ask("shelfSave", "", "selected");
            save.paths = new[] { a, c };
            save.track = true;
            save.message = "指定任务";
            Run(save);
            Check(Stage(b) == "B1" && Disk(b) == "B2" && !File.Exists(Path.Combine(root, c)) &&
                Stage(a) == "A" && Disk(a) == "A", "只临时保存 A 和选中的新文件");
            string id = git.Read("rev-parse", "refs/stash").Trim();
            Check(git.Read("show", id + "^2:" + b) == "B" && git.Read("show", id + ":" + b) == "B", "Stash 的索引和磁盘都不夹带任务 B");
            var restore = Ask("shelfApply");
            restore.oid = id;
            restore.track = true;
            Run(restore);
            Check(Stage(b) == "B1" && Disk(b) == "B2" && Stage(a) == "A1" && Disk(a) == "A2" && Disk(c) == "未跟踪",
                "同一起点下恢复局部保存，保留不相交改动");
            restore.token = snap.token;
            Denied(() => Run(restore), "请先提交");
        }

        private static void History()
        {
            Init("历史操作");
            Put("base", "base\n");
            string start = Commit("起点");
            git.Write(new[] { "switch", "-c", "topic" });
            Put("first", "one\n"); Commit("不拣选");
            Put("second", "two\n"); string selected = Commit("只选第二条");
            git.Write(new[] { "tag", "v-demo" });
            git.Write(new[] { "switch", "main" });
            Put("here", "保留"); string own = Commit("本地提交");
            var graph = Data(Ask("graph"));
            Check(((string)graph["raw"]).Contains(selected) && ((string)graph["names"]).Contains("refs/tags/v-demo"), "图中包含其他分支和标签");
            Check(((string)Data(Ask("graph","","reflog"))["raw"]).Contains("commit"),"读取引用日志");
            var range = Ask("compare");
            range.source = "main"; range.target = "v-demo";
            var changes = Data(range);
            Check(((string)changes["raw"]).Contains("D\0here") && ((string)changes["raw"]).Contains("A\0second"), "比较分支与标签");
            range.track = true;
            changes = Data(range);
            Check((string)changes["base"] == start && !((string)changes["raw"]).Contains("here"), "共同祖先比较只显示来源的改动");
            var preview = Ask("diff", "second", "history");
            preview.oid = selected; preview.source = start;
            var view = (Preview)repo.Dispatch(preview);
            Check(!view.canRestore && view.text.Contains("+two"), "任意版本的文件对比只读");
            var branch = Preview("branch", selected, "恢复/历史");
            Run(branch);
            Check(git.Read("rev-parse","恢复/历史").Trim() == selected && snap.head == own, "从旧引用新建分支不切换");
            Run(Preview("pick", selected));
            Check(git.Read("show","HEAD:second") == "two\n" && !File.Exists(Path.Combine(root, "first")), "只拣选一条提交");
            Denied(() => Preview("pick",selected), "相同");
            Put("here","暂存"); git.Write(new[] { "add","here" });
            snap = repo.Refresh();
            var amend = Preview("amend",snap.head,"只改说明");
            Run(amend);
            Check(git.Read("show","HEAD:here") == "保留" && Stage("here") == "暂存" &&
                git.Read("log","-1","--format=%s").Trim() == "只改说明", "修订说明独立于索引");
            Run(Preview("amend",snap.head,"纳入暂存",true));
            Check(snap.raw == "" && git.Read("show","HEAD:here") == "暂存", "明确纳入完整暂存区");
            var rebase = Preview("rebase","topic");
            git.Write(new[] { "branch","-f","topic",start });
            Denied(() => Run(rebase), "目标版本");
            git.Write(new[] { "branch","-f","topic",selected });
            snap = repo.Refresh();
            Run(Preview("rebase","topic"));
            Check(snap.branch == "main" && git.Exec(new[] { "merge-base","--is-ancestor",selected,"HEAD" }).Code == 0 &&
                Disk("here") == "暂存", "线性变基重放到所选目标");
            git.Write(new[] { "tag","published" });
            Denied(() => Preview("amend",snap.head,"已共享"), "远端跟踪分支或标签");
        }

        // 预览得到的树应与实际提交完全一致，第二项的行号即使发生平移仍能安全定位。
        private static Request Plan(string path, string kind, string key)
        {
            var req = Ask("planPreview", "", "plan");
            req.query = Engine.Codec().Serialize(new[] {
                new { path, kind, parts = new[] { key }, context = 3, stamp = "assigned" }
            });
            req.paths = new[] { path };
            req.message = "计划 " + key.Substring(0, 5);
            return req;
        }

        private static void Plans()
        {
            Init("计划");
            string a = "订单/Service.java", b = "无关.txt";
            string middle = String.Join("\n", Enumerable.Range(0, 35)) + "\n";
            string initial = "旧一\n" + middle + "旧二\n";
            string first = "新一\n新增一行\n" + middle + "旧二\n";
            string both = "新一\n新增一行\n" + middle + "新二\n";
            Put(a, initial); Put(b, "base\n"); Commit("起点");
            Put(a, both); Put(b, "其他任务\n");
            git.Write(new[] { "add","--",b });
            snap = repo.Refresh();
            var view = (Preview)repo.Dispatch(Ask("diff", a));
            Check(view.blockKeys.Length == 2 && snap.author.Contains("review@example.invalid"),"计划分块与作者身份");
            var op = Plan(a,"work",view.blockKeys[0]);
            var tree = Data(op);
            Check(Stage(a) == initial && Stage(b) == "其他任务\n" && Disk(a) == both, "计划预览不改索引");
            var exact = Ask("diff",a,"history");
            exact.source = (string)tree["base"];
            exact.oid = (string)tree["target"];
            string patch = ((Preview)repo.Dispatch(exact)).text;
            Check(patch.Contains("+新一") && !patch.Contains("新二"), "提交计划的预览只含目标区块");
            op.action = "commit"; op.version = (string)tree["version"];
            git.Write(new[] { "config","user.name","另一个身份" });
            Denied(() => Run(op), "项目已经改变");
            git.Write(new[] { "config","user.name","DiffPine QA" });
            snap = repo.Refresh();
            Run(op);
            Check(git.Read("show","HEAD:"+a) == first && Stage(a)==first && Disk(a)==both && Stage(b)=="其他任务\n" &&
                git.Read("show","HEAD:"+b)=="base\n", "任务一准确提交，剩余区块留在磁盘且其他索引未动");
            var second = Plan(a,"work",view.blockKeys[1]);
            second.version = (string)Data(second)["version"];
            second.action = "commit";
            Run(second);
            Check(git.Read("show","HEAD:"+a)==both && Stage(a)==both && snap.Files.Count==1, "首块增行不影响第二个计划的匹配");
            Put(a,initial); git.Write(new[] { "add",a });
            Put(a,initial+"磁盘未暂存\n");
            snap = repo.Refresh();
            view = (Preview)repo.Dispatch(Ask("diff",a,"index"));
            var indexed = Plan(a,"index",view.blockKeys[0]);
            indexed.version=(string)Data(indexed)["version"];
            indexed.action="commit";
            Run(indexed);
            Check(git.Read("show","HEAD:"+a)=="旧一\n"+middle+"新二\n" && Stage(a)==initial &&
                Disk(a).EndsWith("磁盘未暂存\n"),"只提交索引中的一个区块，剩余暂存与工作区分离");
            var bad = Plan(a,"index","nonexistent");
            Denied(()=>Data(bad),"区块已变化");

            // 工作区的第二块与已暂存的第一块可交换，先提交工作区块后仍应保留第一块的暂存记录。
            Put(a,initial); Commit("混合拆分起点");
            Put(a,first); git.Write(new[] { "add", a });
            Put(a,both); Put(b,"暂存的另一个任务\n"); git.Write(new[] { "add", b });
            snap = repo.Refresh();
            string firstKey = ((Preview)repo.Dispatch(Ask("diff",a,"index"))).blockKeys[0];
            var mixed = Plan(a,"work",((Preview)repo.Dispatch(Ask("diff",a))).blockKeys[0]);
            tree = Data(mixed);
            Check(Stage(a) == first && Disk(a) == both && git.Read("show",tree["target"]+":"+a)=="旧一\n"+middle+"新二\n",
                "分离同一文件中独立的暂存和未暂存区块，预览不改变真实索引");
            mixed.action="commit"; mixed.version = (string)tree["version"];
            Run(mixed);
            Check(git.Read("show","HEAD:"+a)=="旧一\n"+middle+"新二\n" && Stage(a)==both && Disk(a)==both && Stage(b)=="暂存的另一个任务\n",
                "只提交未暂存区块后，保留已暂存区块、磁盘和其他任务");
            var retained = Plan(a,"index",firstKey);
            retained.version = (string)Data(retained)["version"];
            retained.action = "commit";
            Run(retained);
            Check(git.Read("show","HEAD:"+a)==both && Stage(a)==both && Disk(a)==both, "原有暂存区块仍可按原计划独立提交");

            // 同一行依赖暂存结果，无法仅提交第二次修改。
            Put(a,first); git.Write(new[] { "add",a });
            Put(a,first.Replace("旧二","再改二"));
            snap=repo.Refresh();
            var overlap=Plan(a,"work",((Preview)repo.Dispatch(Ask("diff",a))).blockKeys[0]);
            Denied(()=>Data(overlap),"无法单独提交");
            Check(Stage(a)==first && git.Read("show","HEAD:"+a)==both && Disk(a).Contains("再改二"), "拆分失败时暂存、磁盘和提交全部保持原样");
        }

        // 所有工作树都位于当前测试临时根，验证读取另一个仓库不会切换现有仓库。
        private static void Trees()
        {
            Init("主仓库");
            Put("文件.txt", "原始\n");
            Put(".gitignore", "*.tmp\n");
            string head = Commit("工作树起点");
            string path = Path.Combine(Git.Data, "并行 任务");
            var create = Ask("treeEdit", path, "create");
            create.target = "feature/test";
            create.oid = head;
            var inside = Ask("treeEdit", Path.Combine(root, "nested"), "create");
            inside.target = create.target; inside.oid = head;
            Denied(() => Run(inside), "现有仓库");
            Run(create);
            var json = Engine.Codec();
            var paths = json.Deserialize<Dictionary<string,object>[]>(json.Serialize(repo.Dispatch(Ask("trees"))));
            Check(paths.Length == 2 && (bool)paths[0]["main"] && !(bool)paths[1]["locked"] &&
                (string)paths[1]["branch"] == create.target, "登记关联工作树和独立分支");
            var other = Repository.Overview(path);
            Check(other.head == head && other.branch == create.target && snap.branch == "main", "跨仓库概览独立于当前仓库");
            string relative = (string)paths[1]["path"];
            Action<string> edit = op => {
                var req = Ask("treeEdit", relative, op);
                req.oid = head; req.target = create.target; Run(req);
            };
            edit("lock");
            Denied(() => edit("remove"), "锁定");
            edit("unlock");
            string untracked = Path.Combine(path, "new.tmp");
            File.WriteAllText(untracked, "不能删除", Git.Strict);
            Denied(() => edit("remove"), "忽略文件");
            File.Delete(untracked);
            string tracked = Path.Combine(path, "文件.txt");
            File.WriteAllText(tracked, "变更\n", Git.Strict);
            Denied(() => edit("remove"), "修改");
            Check(Repository.Overview(path).Files.Count == 1 && repo.Refresh().Files.Count == 0, "每个工作树单独统计待审文件");
            File.WriteAllText(tracked, "原始\n", Git.Strict);
            edit("remove");
            Check(!Directory.Exists(path) && git.Read("rev-parse", create.target).Trim() == head, "只清理干净工作树，分支仍保留");
            create.track = true; create.token = snap.token;
            Run(create);
            Check(File.Exists(tracked), "可用已有本地分支再建工作树");
            var current = new Repository(path);
            var state = current.Refresh();
            Denied(() => current.Dispatch(new Request { action = "treeEdit", repo = state.root, token = state.token,
                kind = "remove", path = relative, oid = head, target = create.target }), "当前工作树");
            edit("remove");
        }

        // 对比左右两侧内容并验证读取中途磁盘改写不会拼出不存在的版本。
        private static void Versions()
        {
            Init("版本读取");
            const string a = "文件夹/逐行中文.txt", pic = "前端/图片.png";
            var image = Convert.FromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=");
            Put(a, "首行\n中间\n末尾\n");
            Put(pic, "");
            File.WriteAllBytes(Path.Combine(root, pic), image);
            string baseId = Commit("最初的代码");
            Put(a, "首行\n暂存\n末尾\n");
            git.Write(new[] { "add", a });
            Put(a, "首行\n磁盘\n末尾\n");
            File.WriteAllBytes(Path.Combine(root, pic), image.Concat(new byte[] { 42 }).ToArray());
            snap = repo.Refresh();
            var left = Data(Ask("blame", a, "index"));
            var right = Data(Ask("blame", a));
            Check(((string)left["raw"]).Contains("\t暂存") && !((string)left["raw"]).Contains("磁盘") &&
                ((string)right["raw"]).Contains(baseId) && ((string)right["raw"]).Contains("\t磁盘"), "逐行归属区分暂存、磁盘和已提交内容");
            string temp;
            using (var pair = repo.PrepareComparison(Ask("diff", a)))
            {
                temp = pair.Folder;
                Check(File.ReadAllText(pair.Left).Contains("暂存") && File.ReadAllText(pair.Right).Contains("磁盘") &&
                    (File.GetAttributes(pair.Right) & FileAttributes.ReadOnly) != 0, "外部工具只收到两份隔离的只读副本");
            }
            Check(!Directory.Exists(temp) && Stage(a).Contains("暂存") && Disk(a).Contains("磁盘"), "关闭后只清理临时副本");
            var pictures = Data(Ask("pictures", pic));
            Check((string)pictures["left"] == "data:image/png;base64," + Convert.ToBase64String(image) &&
                (string)pictures["right"] != (string)pictures["left"], "图片前后版本分别来自索引和磁盘");
            var log = Ask("blame",a,"history");
            log.oid = baseId;
            Check(((string)Data(log)["raw"]).Contains("\t中间"), "从历史版本读取归属");
            File.Delete(Path.Combine(root, a));
            File.Delete(Path.Combine(root, pic));
            string removed = Commit("删除示例");
            log = Ask("blame", a, "history"); log.oid = removed;
            Check((bool)Data(log)["removed"] && ((string)Data(log)["raw"]).Contains(baseId), "追溯删除之前的父版本");
            log.action = "pictures"; log.path = pic;
            Check((int)Data(log)["after"] == -1 && (int)Data(log)["before"] == image.Length, "删除图像的缺失侧不会与空文件混淆");
            const string b = "巨大变更.txt";
            string chunk = String.Concat(Enumerable.Repeat("中文与换行🎈", 16000));
            Put(b, chunk + "\n" + String.Concat(Enumerable.Repeat("逐行阅读\n", 24500)));
            snap = repo.Refresh();
            Check(((Preview)repo.Dispatch(Ask("diff", b))).paged, "大差异显示分段入口");
            var page = Ask("pageDiff", b);
            var expected = git.Exec(new[] { "diff", "--no-index", "--no-color", "--", "/dev/null", b }).Require(1).Text;
            var read = new System.Text.StringBuilder();
            for (int i = 0; i < 90; i++)
            {
                var part = Data(page);
                read.Append((string)part["text"]);
                page.version = (string)part["version"];
                page.skip = (int)part["next"];
                if (page.skip >= Convert.ToInt32(part["total"])) { break; }
            }
            Check(read.ToString() == expected && read.ToString().Contains(chunk), "逐段拼回超长行、多字节字符和 24,500 行文本");
            Put(b, chunk + "\n已改写\n");
            page.skip = 120;
            Denied(() => Data(page), "翻页期间");
        }

        // 由工作台主动发起，验证冲突暂停、中止、继续和旧预览失效。
        private static void OperationConflicts()
        {
            Init("主动重放");
            const string path = "review.txt";
            Put(path, "共同起点\n");
            Commit("原始版本");
            git.Write(new[] { "switch", "-c", "incoming" });
            Put(path, "目标分支修改\n");
            string incoming = Commit("传入代码");
            git.Write(new[] { "switch", "main" });
            Put(path, "本地分支修改\n");
            string original = Commit("保留本地");
            var pick = Preview("pick", incoming);
            pick.version = "过期";
            Denied(() => Run(pick), "预览已变化");
            Run(Preview("pick", incoming));
            Check(snap.operation == "cherry-pick" && snap.Files[path].Conflict, "主动拣选暂停在三栏冲突入口");
            var item = (ConflictData)repo.Dispatch(Ask("conflict", path));
            Check(item.left == "本地分支修改\n" && item.right == "目标分支修改\n", "拣选左右两侧来源正确");
            var abort = Ask("abortMerge"); abort.paths = new[] { path }; Run(abort);
            Check(snap.head == original && snap.operation == "" && Disk(path) == "本地分支修改\n", "中止拣选回到原分支，不改写提交");
            Run(Preview("rebase", incoming));
            item = (ConflictData)repo.Dispatch(Ask("conflict", path));
            Check(snap.operation == "rebase" && item.left == "本地分支修改\n" && item.right == "目标分支修改\n",
                "主动变基冲突仍保持左本地右目标");
            var resolve = Ask("resolve", path, "manual");
            resolve.version = item.version; resolve.message = "核对后的合并结果\n"; Run(resolve);
            var finish = Ask("finishMerge"); finish.paths = new[] { path }; Run(finish);
            Check(snap.branch == "main" && snap.operation == "" && git.Read("rev-parse", "HEAD^").Trim() == incoming &&
                Disk(path) == "核对后的合并结果\n", "完成冲突解决并继续变基");
            git.Write(new[] { "switch", "-c", "other" });
            Put("右边.txt", "右边\n");
            string second = Commit("第二父");
            git.Write(new[] { "switch", "main" });
            Put("左边.txt", "左边\n");
            string first = Commit("第一父");
            git.Write(new[] { "merge", "--no-ff", "--no-edit", "other" });
            snap = repo.Refresh();
            var compare = Ask("compare");
            compare.target = snap.head;
            compare.source = first;
            var a = (string)Data(compare)["raw"];
            compare.source = second;
            var b = (string)Data(compare)["raw"];
            Check(a.Contains("右边.txt") && !a.Contains("左边.txt") && b.Contains("左边.txt") && !b.Contains("右边.txt"),
                "合并提交两个父版本的文件清单分离");
            var view = Ask("diff", "左边.txt", "history"); view.source = second; view.oid = snap.head;
            Check(((Preview)repo.Dispatch(view)).text.Contains("+左边"), "第二父版本正文使用正确基线");
        }

        // 验证真实索引、磁盘、恢复副本和右键预览的版本限制。@author liy
        private static Request Rollback(string path, bool remove = false)
        {
            snap = repo.Refresh();
            var req = Ask("rollbackPreview", path);
            req.version = (string)Data(req)["version"];
            req.action = "rollback";
            req.confirmDelete = remove;
            return req;
        }

        private static void Rollbacks()
        {
            Init("回滚");
            const string a = "src/[id].java", keep = "src/i.java", fresh = "src/新增 文件.java";
            Put(a, "原始\n"); Put(keep, "其他\n");
            string head = Commit("回滚基线");
            Put(keep, "其他暂存\n"); git.Write(new[] { "add", "--", keep });
            Put(keep, "其他磁盘\n");
            Put(a, "只修改\n");
            var blocked = Rollback(a, true);
            Denied(() => Run(blocked), "项目已经改变");
            Check(Disk(a) == "只修改\n", "不能对已跟踪文件使用删除选项");
            Run(Rollback(a));
            Check(!snap.Files.ContainsKey(a) && Disk(a) == "原始\n", "未暂存修改直接回滚");
            Put(a, "已暂存\n"); git.Write(new[] { "add", "--", a });
            Run(Rollback(a));
            Check(!snap.Files.ContainsKey(a) && Stage(a) == Disk(a) && Disk(a) == "原始\n", "暂存修改直接回滚");
            Put(a, "独立暂存\n"); git.Write(new[] { "add", "--", a });
            Put(a, "独立磁盘\n");
            Run(Rollback(a));
            Check(!snap.Files.ContainsKey(a) && Disk(a) == "原始\n", "同一路径的两层修改一并回滚");
            var backups = Directory.GetDirectories(repo.RecoveryRoot).Select(folder =>
                Engine.Codec().Deserialize<Recovery>(File.ReadAllText(Path.Combine(folder,"record.json"), Git.Strict))).ToArray();
            var rec = Ask("recover");
            rec.ticket = backups.Single(r => r.index && r.before == Git.Digest("独立暂存\n")).ticket;
            Run(rec);
            rec = Ask("recover");
            rec.ticket = backups.Single(r => !r.index && r.before == Git.Digest("独立磁盘\n")).ticket;
            Run(rec);
            Check(Stage(a) == "独立暂存\n" && Disk(a) == "独立磁盘\n", "回滚前的暂存和磁盘版本可分别找回");
            File.Delete(Path.Combine(root, a));
            Run(Rollback(a));
            Check(!snap.Files.ContainsKey(a) && Disk(a) == "原始\n", "暂存修改后本地删除可以恢复");
            File.Delete(Path.Combine(root, a));
            Run(Rollback(a));
            Check(!snap.Files.ContainsKey(a) && Disk(a) == "原始\n", "未暂存删除可以恢复");
            git.Write(new[] { "rm", "--", a });
            Run(Rollback(a));
            Check(!snap.Files.ContainsKey(a) && Disk(a) == "原始\n", "已暂存删除可以直接恢复");
            git.Write(new[] { "rm", "--", a });
            Put(a, "同名新内容\n");
            Run(Rollback(a));
            Check(Disk(a) == "原始\n" && !snap.Files.ContainsKey(a), "暂存删除后重建同名文件按已跟踪路径回滚");
            Put(fresh, "未跟踪\r\n");
            Run(Rollback(fresh));
            Check(Disk(fresh) == "未跟踪\r\n" && snap.Files[fresh].X == "?", "未跟踪新增默认保留原始内容");
            var old = Rollback(fresh, true);
            Put(fresh, "后续修改\r\n");
            Denied(() => Run(old), "项目已经改变");
            Check(Disk(fresh) == "后续修改\r\n", "预览过期禁止删除");
            Run(Rollback(fresh, true));
            Check(!File.Exists(Path.Combine(root, fresh)), "明确选择后移除未跟踪文件");
            rec = Ask("recover");
            rec.ticket = Directory.GetDirectories(repo.RecoveryRoot).Select(Path.GetFileName).OrderByDescending(x => x).First();
            Run(rec);
            Check(Disk(fresh) == "后续修改\r\n", "删除的新增文件可原样找回");
            Put(fresh, "暂存新文件\n"); git.Write(new[] { "add", "--", fresh });
            Put(fresh, "暂存后又编辑\n");
            Run(Rollback(fresh));
            Check(Disk(fresh) == "暂存后又编辑\n" && snap.Files[fresh].X == "?", "部分暂存新文件保留磁盘最新版本");
            git.Write(new[] { "add", "--", fresh });
            File.Delete(Path.Combine(root, fresh));
            Run(Rollback(fresh));
            Check(Disk(fresh) == "暂存后又编辑\n" && snap.Files[fresh].X == "?", "新增暂存后文件丢失默认取回唯一暂存版本");
            git.Write(new[] { "add", "--", fresh });
            Run(Rollback(fresh, true));
            Check(!snap.Files.ContainsKey(fresh) && !File.Exists(Path.Combine(root, fresh)), "已暂存新增可选删除本地文件");
            Check(Disk(keep) == "其他磁盘\n" && Stage(keep) == "其他暂存\n" && snap.head == head, "无关路径、分支提交保持原样");
            Init("首次提交前回滚");
            Put(fresh, "未提交\n"); git.Write(new[] { "add", "--", fresh });
            Run(Rollback(fresh));
            Check(Disk(fresh) == "未提交\n" && snap.Files[fresh].X == "?", "首次提交前的新增文件同样保留");
            // 用普通文件占住测试仓库的备份目录，确保备份失败时不会先撤销暂存或删除原件。
            git.Write(new[] { "add", "--", fresh });
            var remove = Rollback(fresh, true);
            Directory.CreateDirectory(Path.GetDirectoryName(repo.RecoveryRoot));
            File.WriteAllText(repo.RecoveryRoot, "备份目录不可用", Git.Strict);
            bool stopped = false;
            try { Run(remove); }
            catch (InvalidOperationException) { stopped = true; }
            catch (IOException) { stopped = true; }
            Check(stopped && Disk(fresh) == "未提交\n" && Stage(fresh) == Disk(fresh), "备份受阻时保留磁盘和暂存内容");
        }

        public static void Main()
        {
            Environment.SetEnvironmentVariable("GIT_ALLOW_PROTOCOL", "file");
            Environment.SetEnvironmentVariable("GIT_CONFIG_GLOBAL", Path.Combine(Git.Data, "empty.gitconfig"));
            Environment.SetEnvironmentVariable("GIT_CONFIG_NOSYSTEM", "1");
            try { Rollbacks(); OperationConflicts(); Versions(); Trees(); Plans(); Review(); Shelves(); History(); }
            catch (Exception error) { Console.Error.WriteLine(error); Environment.ExitCode = 1; return; }
            Console.WriteLine("PASS workbench: " + count);
        }
    }
}
