// 宿主只向窗口传递公开字段，完整计划绑定十分钟单次票据。@author liy
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace DiffPine
{
    internal sealed class SyncPlan
    {
        public Snapshot snapshot;
        public string ticket = "", branch = "", remote = "", target = "", direction = "", mode = "", notice = "", raw = "", tip = "";
        public int incoming = 0, outgoing = 0;
        public bool track = false;
        internal string secret, original;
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

        // 预演过程中只允许远端跟踪引用改变。工作区、分支和本地文件有变动就撤销预览。
        private SyncPlan InspectSync(Request req)
        {
            pendingSync = null;
            var initial = current;
            string payload = Execute(req);
            var plan = Engine.Codec().Deserialize<SyncPlan>(payload);
            plan.secret = payload;
            plan.original = initial.head;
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

        private string ApplySync(Request req)
        {
            var plan = pendingSync;
            pendingSync = null;
            if (plan == null || plan.ticket != req.ticket || plan.expires < DateTime.UtcNow || plan.snapshot.token != req.token)
            { throw new InvalidOperationException(InvalidPlan); }
            return Execute(req, plan);
        }
    }
}
