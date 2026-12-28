// 拉取、推送与预览。只允许明确指定的单一远端和分支，每次执行都绑定预览时的版本。@author liy
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace ZhiLan
{
    internal sealed class SyncPlan
    {
        public Snapshot snapshot;
        public string ticket = "", branch = "", remote = "", target = "", direction = "", mode = "", notice = "", raw = "", tip = "";
        public int incoming, outgoing;
        public bool track;
        internal string version, original, previousUpstream;
        internal DateTime expires;
    }

    internal sealed partial class Repository
    {
        private SyncPlan pendingSync;
        private const string InvalidPlan = "本次同步预览已失效，请重新检查远端。";

        // 避免将带用户信息、访问令牌或查询串的远端 URL 返回给界面。
        internal static string CleanNetworkMessage(string detail)
        {
            string safe = Regex.Replace(detail ?? "", @"(?i)\b(?:https?|ssh|git|file)://[^\s'""<>]+", match => DisplayRemote(match.Value));
            if (Regex.IsMatch(safe, @"(?i)authentication failed|permission denied|could not read username|terminal prompts disabled|user interactivity|credential.*disabled"))
            { return "认证失败。请检查本机 Git 凭据或 SSH 密钥以及仓库权限。"; }
            if (Regex.IsMatch(safe, @"(?i)could not resolve|connection timed out|failed to connect|connection refused|network is unreachable"))
            { return "无法连接到远端，请检查网络和仓库地址。"; }
            if (Regex.IsMatch(safe, @"(?i)non-fast-forward|fetch first|stale info"))
            { return "远端有本地尚未包含的提交，请先拉取。未强制推送。"; }
            if (safe.Contains("couldn't find remote ref")) { return "远端上没有这个分支，请检查分支名称或先推送新分支。"; }
            if (safe.Contains("does not appear to be a git repository")) { return "无法找到远端仓库，请检查本机 Git 远端配置。"; }
            return safe;
        }

        private Result Network(IEnumerable<string> args)
        {
            try { return git.Exec(args, write: true).Require(); }
            catch (InvalidOperationException ex) { throw new InvalidOperationException(CleanNetworkMessage(ex.Message)); }
        }

        private static string TrackingName(string remote, string branch)
        { return RemotePrefix + remote + "/" + branch; }

        // 显式映射到 refs/remotes，不更新用户分支、标签、子模块或 FETCH_HEAD。
        private void FetchHeads(string remote, string target)
        {
            string tracking = TrackingName(remote, target);
            if (target != "*" && git.Exec(new[] { "symbolic-ref", "-q", tracking }).Code == 0)
            { throw new InvalidOperationException("目标跟踪引用不是普通分支，已停止。"); }
            string refspec = "+" + LocalPrefix + target + ":" + tracking;
            Network(new[] { "fetch", "--no-tags", "--no-prune", "--no-prune-tags", "--no-recurse-submodules", "--no-write-fetch-head",
                "--no-auto-maintenance", "--refmap=", "--", remote, refspec });
        }

        private string FetchBranches(Request req)
        {
            var info = RequireRemote(req.remote, req.version);
            FetchHeads(info.name, "*");
            return "已获取 " + info.name + " 的分支信息，本地分支未切换";
        }

        private string PreviewLog(string range)
        {
            return git.Read("log", "-z", "--max-count=10", "--no-notes", "--no-show-signature",
                "--format=%H%x00%P%x00%an%x00%at000%x00%s", range, "--");
        }

        private int CountRange(string range)
        { return Int32.Parse(git.Read("rev-list", "--count", range, "--").Trim()); }

        // 用 dry-run 查询真实 push URL 的状态，避免把本地缓存中的 remote-tracking ref 当成远端现状。
        // 真实推送传入的是已批准提交的完整 OID，即使新提交恰好产生也不会被一起发送。
        private string PushRemote(SyncPlan plan, bool preview)
        {
            var args = new List<string> { "-c", "remote." + plan.remote + ".mirror=false", "-c", "push.autoSetupRemote=false",
                "push", "--porcelain", "--no-follow-tags", "--recurse-submodules=no", "--no-force" };
            if (preview) { args.Add("--dry-run"); args.Add("--no-verify"); }
            args.AddRange(new[] { "--", plan.remote, Oid(plan.original) + ":" + LocalPrefix + plan.target });
            var result = git.Exec(args, write: true);
            string text = Git.Utf8.GetString(result.Bytes);
            var records = Lines(text).Select(s => s.Split('\t')).Where(parts => parts.Length == 3 &&
                parts[1].EndsWith(":" + LocalPrefix + plan.target, StringComparison.Ordinal)).ToArray();
            if (result.Code != 0 || records.Length != 1)
            {
                var output = String.Join("\n", records.Select(p => p[2])) + "\n" + result.Error;
                string problem = CleanNetworkMessage(output.Trim());
                throw new InvalidOperationException(problem == "" ? "远端未确认推送结果，请刷新后再次检查。" :
                    problem.Substring(0, Math.Min(problem.Length, 1500)));
            }
            string flag = records[0][0];
            if (flag == "*") { return ""; }
            if (flag == "=") { return plan.original; }
            var match = Regex.Match(records[0][2], @"\A([0-9a-f]+)\.\.([0-9a-f]+)(?:\s|$)");
            if (flag != " " || !match.Success || !plan.original.StartsWith(match.Groups[2].Value, StringComparison.Ordinal))
            { throw new InvalidOperationException("无法确认远端的快进状态，请刷新检查。"); }
            return git.Read("rev-parse", "--verify", match.Groups[1].Value + "^{commit}").Trim();
        }

        private void InspectPush(SyncPlan plan, RemoteInfo info)
        {
            if (info.blocked != "") { throw new InvalidOperationException(info.blocked); }
            plan.tip = PushRemote(plan, true);
            if (plan.tip == plan.original)
            {
                plan.mode = plan.track ? "track" : "current";
                plan.notice = "远端已经包含当前提交。";
                return;
            }
            string range = plan.tip == "" ? plan.original : Oid(plan.tip) + ".." + plan.original;
            plan.outgoing = CountRange(range);
            plan.raw = PreviewLog(range);
            plan.mode = plan.tip == "" ? "publish" : "push";
            plan.notice = plan.tip == "" ? "将在远端创建新分支。下方列出当前分支可达的提交，不代表要重新上传全部对象。" :
                "只推送所列范围内的提交，不包含未提交或仅暂存的改动。";
        }

        private void InspectPull(SyncPlan plan)
        {
            FetchHeads(plan.remote, plan.target);
            string reference = TrackingName(plan.remote, plan.target);
            plan.tip = Oid(git.Read("rev-parse", "--verify", reference + "^{commit}").Trim());
            InspectIncoming(plan);
        }

        // 本地分支与远端拉取共用同一条预演路径。只看本地分支时不会读取或联系远端。
        private void InspectIncoming(SyncPlan plan)
        {
            bool local = plan.direction == "local";
            plan.incoming = CountRange(plan.original + ".." + plan.tip);
            plan.outgoing = CountRange(plan.tip + ".." + plan.original);
            if (plan.incoming == 0)
            {
                plan.mode = plan.track ? "track" : "current";
                plan.notice = local ? "当前分支已包含所选本地分支的全部提交。" :
                    plan.outgoing == 0 ? "本地和远端已经同步。" : "本地已经包含远端所有提交，可以直接推送。";
                return;
            }
            plan.raw = PreviewLog(plan.original + ".." + plan.tip);
            if (plan.outgoing == 0)
            {
                plan.mode = "pull";
                plan.notice = local ? "可快进合并到当前分支，不切换分支，不创建额外提交。" : "可以快进更新，不产生新的合并提交。";
                try { CheckLocalOverlap(plan.tip); }
                catch (InvalidOperationException ex) { plan.mode = "blocked"; plan.notice = ex.Message; }
                return;
            }
            if (current.Files.Count != 0)
            {
                plan.mode = "blocked";
                plan.notice = "双方都有新提交。请先处理本地改动，再预演合并。";
                return;
            }
            if (git.Exec(new[] { "merge-base", plan.original, plan.tip }).Code != 0)
            {
                plan.mode = "blocked";
                plan.notice = "未找到共同祖先，请检查分支，或补全浅克隆历史。";
                return;
            }
            // merge-tree 只写入临时对象，不修改工作区、索引和分支。
            var trial = git.Exec(new[] { "merge-tree", "--write-tree", "--name-only", plan.original, plan.tip }, write: true);
            if (trial.Code == 1)
            {
                plan.mode = "resolve";
                var paths = Lines(trial.Text.Split(new[] { "\n\n" }, StringSplitOptions.None)[0]).Skip(1).Take(5);
                plan.notice = "预演发现冲突。确认后进入合并状态，逐个解决冲突，再单独确认提交。\n" + String.Join("\n", paths);
                return;
            }
            trial.Require();
            plan.mode = "merge";
            plan.notice = local ? "两个分支都有新提交。预演未发现冲突，合并后先检查暂存内容，再确认创建合并提交。" :
                "本地和远端都有新提交。预演没有发现冲突，确认后会在本地创建合并提交，保留双方历史。";
        }

        private string UpstreamConfig(string branch)
        {
            var settings = new RefSettings(git);
            return settings.All("branch." + branch + ".remote") + "\0" + settings.All("branch." + branch + ".merge");
        }

        // 拉取检查会更新远端跟踪引用，故返回新快照。期间若有本地编辑则废弃预览。
        private SyncPlan InspectSync(Request req)
        {
            pendingSync = null;
            bool local = req.kind == "local";
            var info = local ? null : RequireRemote(req.remote, req.version);
            string branch = CurrentBranch();
            if (branch == "" || current.head == "") { throw new InvalidOperationException("请先切换到本地分支并创建首次提交。"); }
            var plan = new SyncPlan {
                branch = branch, original = current.head, version = local ? "" : info.version, remote = local ? "" : info.name,
                direction = req.kind, target = CheckBranch(req.target), previousUpstream = local ? "" : UpstreamConfig(branch),
                track = !local && req.track
            };
            var initial = current;
            if (req.kind == "push") { InspectPush(plan, info); }
            else if (req.kind == "pull") { InspectPull(plan); }
            else if (local)
            {
                if (branch == plan.target) { throw new InvalidOperationException("请选择另一个本地分支。"); }
                plan.tip = Oid(git.Read("rev-parse", "--verify", LocalPrefix + plan.target + "^{commit}").Trim());
                if (plan.tip != req.oid) { throw new InvalidOperationException(InvalidPlan); }
                InspectIncoming(plan);
            }
            else { throw new InvalidOperationException("同步类型无效。"); }
            plan.snapshot = Refresh();
            if (initial.head != current.head || initial.raw != current.raw || initial.branch != current.branch || initial.state != current.state ||
                initial.stamps.Any(p => !current.stamps.ContainsKey(p.Key) || current.stamps[p.Key] != p.Value))
            { throw new InvalidOperationException(Stale); }
            if (plan.mode != "current" && plan.mode != "blocked")
            {
                plan.ticket = Guid.NewGuid().ToString("N");
                plan.expires = DateTime.UtcNow.AddMinutes(10);
                pendingSync = plan;
            }
            return plan;
        }

        private string SetTracking(SyncPlan plan, string note)
        {
            if (!plan.track) { return note; }
            string name = TrackingName(plan.remote, plan.target);
            if (CurrentBranch() != plan.branch || UpstreamConfig(plan.branch) != plan.previousUpstream)
            { return note + "。分支配置有变化，未更改上游。"; }
            var changed = git.Exec(new[] { "branch", "--set-upstream-to=" + name, "--", plan.branch }, write: true);
            if (changed.Code != 0) { return note + "。未能设置上游，请检查远端的 fetch 映射。"; }
            return note + "，已设置上游 " + plan.remote + "/" + plan.target;
        }

        // 只执行由本机暂存的单次计划，网页不能在确认时替换目标或提交。
        private string ApplySync(Request req)
        {
            var plan = pendingSync;
            pendingSync = null;
            if (plan == null || plan.ticket != req.ticket || plan.expires < DateTime.UtcNow || plan.snapshot.token != req.token ||
                CurrentBranch() != plan.branch || current.head != plan.original ||
                (plan.direction != "local" && UpstreamConfig(plan.branch) != plan.previousUpstream))
            { throw new InvalidOperationException(InvalidPlan); }
            if (plan.direction == "local") { return ApplyIncoming(plan, req, LocalPrefix + plan.target); }
            var info = RequireRemote(plan.remote, plan.version);
            if (plan.mode == "track")
            {
                // 远端已经有同一提交时，push --dry-run 不会补齐本机缺失的跟踪引用。
                // 获取所选分支后仅在目标仍然相符时建立关联，不产生重复推送。
                var tracking = TrackingName(plan.remote, plan.target);
                if (plan.direction == "push")
                {
                    if (info.blocked != "" || PushRemote(plan, true) != plan.tip) { throw new InvalidOperationException(InvalidPlan); }
                    var cached = git.Exec(new[] { "rev-parse", "--verify", "--quiet", tracking }).Require(0, 1);
                    if (cached.Text.Trim() != plan.tip) { FetchHeads(plan.remote, plan.target); }
                }
                if (git.Read("rev-parse", "--verify", tracking).Trim() != plan.tip || Head() != plan.original)
                { throw new InvalidOperationException(InvalidPlan); }
                return SetTracking(plan, "无需传输新提交");
            }
            if (plan.direction == "push")
            {
                if (info.blocked != "" || PushRemote(plan, true) != plan.tip) { throw new InvalidOperationException(InvalidPlan); }
                Verify(req, true);
                RequireRemote(plan.remote, plan.version);
                PushRemote(plan, false);
                return SetTracking(plan, "已推送到 " + plan.remote + "/" + plan.target);
            }
            return ApplyIncoming(plan, req, TrackingName(plan.remote, plan.target));
        }

        private string ApplyIncoming(SyncPlan plan, Request req, string reference)
        {
            if (git.Read("rev-parse", "--verify", reference).Trim() != plan.tip) { throw new InvalidOperationException(InvalidPlan); }
            bool local = plan.direction == "local";
            string source = local ? plan.target : plan.remote + "/" + plan.target;
            bool resolving = plan.mode == "resolve";
            bool merge = plan.mode == "merge" || resolving;
            if (merge && current.Files.Count != 0) { throw new InvalidOperationException(Stale); }
            if (!merge) { CheckLocalOverlap(plan.tip); }
            Verify(req, true);
            // 禁止隐式 stash 及覆盖被忽略的文件。只合并已展示的确定对象。
            var args = new List<string> { "-c", "branch." + plan.branch + ".mergeOptions=", "-c", "submodule.recurse=false",
                "merge", merge ? "--no-ff" : "--ff-only", "--no-edit", "--no-autostash", "--no-overwrite-ignore", "--no-stat" };
            if (merge) { args.AddRange(new[] { "-m", "Merge " + source + " into " + plan.branch }); }
            bool review = resolving || (local && merge);
            if (review) { args.Add("--no-commit"); }
            args.Add(Oid(plan.tip));
            if (review)
            {
                var result = git.Exec(args, write: true);
                // 只有 Git 已写入正确的 MERGE_HEAD，且索引存在未合并条目，才接管退出码 1。
                if (result.Code != 0 && !(result.Code == 1 && OperationValue("MERGE_HEAD") == plan.tip &&
                    git.Read("ls-files", "--unmerged", "-z").Length > 0)) { result.Require(); }
                if (OperationValue("MERGE_HEAD") != plan.tip) { throw new InvalidOperationException("合并状态已变化，请刷新核对。"); }
                RememberMergeSource(plan);
                return "已进入合并，尚未提交";
            }
            git.Write(args);
            if (local) { return "已快进合并本地分支 " + source + "，未推送"; }
            return SetTracking(plan, merge ? "已合并远端改动并保留双方历史" : "已拉取 " + plan.incoming + " 条提交");
        }
    }
}
