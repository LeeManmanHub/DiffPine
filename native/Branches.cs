// 分支清单、远端选择和分支切换。所有外部参数均通过本机 Git 的参数列表传递。@author liy
using System;
using System.Collections.Generic;
using System.Linq;

namespace ZhiLan
{
    internal sealed class BranchInfo
    {
        public string name = "", oid = "", remote = "", target = "", subject = "", delta = "";
        public bool here, occupied;
    }

    internal sealed class RemoteInfo
    {
        public string name = "", fetch = "", push = "", version = "", blocked = "";
    }

    internal sealed class BranchList
    {
        public List<BranchInfo> locals = new List<BranchInfo>();
        public List<BranchInfo> others = new List<BranchInfo>();
        public List<RemoteInfo> remotes = new List<RemoteInfo>();
        public string branch = "", upstream = "", target = "", preferredPush = "";
    }

    internal sealed partial class Repository
    {
        private const string LocalPrefix = "refs/heads/";
        private const string RemotePrefix = "refs/remotes/";

        // 只读分支同步相关键，一次取回多值 fetch 映射。保留分支和远端名的大小写。
        private sealed class RefSettings
        {
            private readonly Dictionary<string, List<string>> values = new Dictionary<string, List<string>>(StringComparer.Ordinal);

            internal RefSettings(Git source)
            {
                const string pattern = @"^(remote\.pushdefault|branch\..*\.(merge|remote|pushremote)|remote\..*\.(mirror|fetch))$";
                string raw = source.Exec(new[] { "config", "--null", "--get-regexp", pattern }).Require(0, 1).Text;
                foreach (string item in raw.Split(Git.Zero, StringSplitOptions.RemoveEmptyEntries))
                {
                    int split = item.IndexOf('\n');
                    string key = split < 0 ? item : item.Substring(0, split);
                    List<string> entries;
                    if (!values.TryGetValue(key, out entries)) { values[key] = entries = new List<string>(); }
                    entries.Add(split < 0 ? "true" : item.Substring(split + 1));
                }
            }

            internal string Get(string key)
            {
                List<string> entries;
                return values.TryGetValue(key, out entries) ? entries.Last() : "";
            }

            internal string All(string key)
            {
                List<string> entries;
                return values.TryGetValue(key, out entries) ? String.Join("\0", entries) : "";
            }
        }

        private static string[] Lines(string text)
        { return text.Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries); }

        // 只向 WebView 提供脱敏后的地址。远端地址变动会使旧的预览失效。
        internal static string DisplayRemote(string url)
        {
            if (String.IsNullOrEmpty(url)) { return ""; }
            var value = url.Split('?', '#')[0];
            int protocol = value.IndexOf("://", StringComparison.Ordinal);
            if (protocol > 0)
            {
                string prefix = value.Substring(0, protocol + 3);
                string rest = value.Substring(protocol + 3);
                int end = rest.IndexOf('/');
                int at = (end < 0 ? rest : rest.Substring(0, end)).LastIndexOf('@');
                return prefix + (at >= 0 ? rest.Substring(at + 1) : rest);
            }
            int host = value.IndexOf(':');
            int user = (host < 0 ? value : value.Substring(0, host)).LastIndexOf('@');
            if (user >= 0 && !value.Substring(0, user).Contains("/")) { return value.Substring(user + 1); }
            return value;
        }

        private string[] RemoteNames()
        {
            // 不能把无效的配置名或用户传入的 URL 当成远端参数。
            return Lines(git.Read("remote")).Where(n => !n.StartsWith("-", StringComparison.Ordinal) &&
                !n.Contains(":") && !n.Contains("\\") && !n.Any(Char.IsControl) && !n.Contains("..") &&
                !n.StartsWith("/", StringComparison.Ordinal) && n != ".").Distinct(StringComparer.Ordinal).ToArray();
        }

        private RemoteInfo DescribeRemote(string name, RefSettings settings)
        {
            var fetch = Lines(git.Read("remote", "get-url", "--all", "--", name));
            var push = Lines(git.Read("remote", "get-url", "--push", "--all", "--", name));
            string prefix = "remote." + name + ".";
            string mirror = settings.Get(prefix + "mirror");
            if (mirror != "")
            {
                // 包括 Git 允许的非标准布尔值，交给 Git 自己解释。
                mirror = git.Exec(new[] { "config", "--bool", "--get", prefix + "mirror" }).Require().Text.Trim();
            }
            string mapping = settings.All(prefix + "fetch");
            string blocked = "";
            if (push.Length != 1) { blocked = "该远端有多个推送地址，请先在 Git 配置中明确唯一目标。"; }
            if (mirror == "true") { blocked = "镜像远端可能改写其他分支，已禁止从此处推送。"; }
            if (fetch.Length == 0) { throw new InvalidOperationException("远端没有可用的拉取地址。"); }
            return new RemoteInfo {
                name = name, fetch = DisplayRemote(fetch[0]), push = DisplayRemote(push.FirstOrDefault()), blocked = blocked,
                version = Git.Digest(name + "\0" + String.Join("\n", fetch) + "\0" + String.Join("\n", push) + "\0" + mirror + "\0" + mapping)
            };
        }

        private RemoteInfo RequireRemote(string name, string version)
        {
            if (!RemoteNames().Contains(name, StringComparer.Ordinal))
            { throw new InvalidOperationException("请从当前仓库已配置的远端中选择。"); }
            RemoteInfo info = DescribeRemote(name, new RefSettings(git));
            if (info.version != version) { throw new InvalidOperationException("远端配置已变化，请重新打开同步窗口。"); }
            return info;
        }

        private string CurrentBranch()
        {
            var result = git.Exec(new[] { "symbolic-ref", "--quiet", "HEAD" }).Require(0, 1);
            string value = result.Text.TrimEnd('\r', '\n');
            return value.StartsWith(LocalPrefix, StringComparison.Ordinal) ? value.Substring(LocalPrefix.Length) : "";
        }

        // 从完整 ref 名区分具有相同简称的本地分支、远端分支和标签。
        private BranchList Branches()
        {
            var list = new BranchList { branch = CurrentBranch() };
            string[] remotes = RemoteNames().OrderByDescending(r => r.Length).ToArray();
            var settings = remotes.Length == 0 ? null : new RefSettings(git);
            foreach (string name in remotes.OrderBy(n => n, StringComparer.OrdinalIgnoreCase))
            { list.remotes.Add(DescribeRemote(name, settings)); }
            if (list.branch != "" && remotes.Length != 0)
            {
                string prefix = "branch." + list.branch + ".";
                string merge = settings.Get(prefix + "merge");
                list.upstream = settings.Get(prefix + "remote");
                list.target = merge.StartsWith(LocalPrefix, StringComparison.Ordinal) ? merge.Substring(LocalPrefix.Length) : "";
                string configuredPush = settings.Get(prefix + "pushremote");
                if (configuredPush == "") { configuredPush = settings.Get("remote.pushdefault"); }
                list.preferredPush = remotes.Contains(configuredPush) ? configuredPush : "";
            }
            const string format = "%(refname)%00%(objectname)%00%(symref)%00%(upstream:remotename)%00%(upstream:remoteref)%00%(worktreepath)%00%(subject)%00%(upstream:track)";
            string raw = git.Read("for-each-ref", "--sort=-committerdate", "--format=" + format, LocalPrefix, RemotePrefix);
            foreach (string line in Lines(raw))
            {
                string[] parts = line.Split(Git.Zero);
                if (parts.Length != 8 || parts[2] != "") { continue; }
                string reference = parts[0];
                var item = new BranchInfo { oid = parts[1], subject = parts[6], delta = parts[7].TrimEnd('\r') };
                if (reference.StartsWith(LocalPrefix, StringComparison.Ordinal))
                {
                    item.name = reference.Substring(LocalPrefix.Length);
                    item.here = item.name == list.branch;
                    item.occupied = !item.here && parts[5] != "";
                    item.remote = parts[3];
                    item.target = parts[4].StartsWith(LocalPrefix, StringComparison.Ordinal) ? parts[4].Substring(LocalPrefix.Length) : "";
                    list.locals.Add(item);
                }
                else if (reference.StartsWith(RemotePrefix, StringComparison.Ordinal))
                {
                    string shortName = reference.Substring(RemotePrefix.Length);
                    string remote = remotes.FirstOrDefault(r => shortName.StartsWith(r + "/", StringComparison.Ordinal));
                    if (remote == null) { continue; }
                    item.remote = remote;
                    item.name = shortName.Substring(remote.Length + 1);
                    if (item.name != "HEAD") { list.others.Add(item); }
                }
            }
            return list;
        }

        // check-ref-format --branch 会展开 @{-1}，这里只接受原样返回的字面名称。
        private string CheckBranch(string name)
        {
            if (String.IsNullOrWhiteSpace(name) || name.StartsWith("-", StringComparison.Ordinal) ||
                name.StartsWith("refs/", StringComparison.Ordinal) || name.Contains("@{") || name == "@" ||
                name.Equals("HEAD", StringComparison.OrdinalIgnoreCase) || name.Any(Char.IsControl) || name.Length > 1024)
            { throw new InvalidOperationException("请输入有效的分支简称，例如 feature/order-list。"); }
            var test = git.Exec(new[] { "check-ref-format", "--branch", name });
            if (test.Code != 0 || test.Text.TrimEnd('\r','\n') != name)
            { throw new InvalidOperationException("分支名称无效，不能包含空格、连续的点或 Git 保留符号。"); }
            return name;
        }

        private string SwitchBranch(Request req)
        {
            string target = CheckBranch(req.target);
            var list = Branches();
            if (list.branch == target) { throw new InvalidOperationException("已经位于该分支。"); }
            BranchInfo local = list.locals.FirstOrDefault(b => b.name == target);
            var args = new List<string> { "switch", "--no-guess", "--no-merge", "--no-overwrite-ignore", "--no-recurse-submodules" };
            string next;
            if (req.kind == "local")
            {
                if (local == null || local.oid != req.oid) { throw new InvalidOperationException("目标分支已变化，请刷新后重新选择。"); }
                if (local.occupied) { throw new InvalidOperationException("该分支已在另一个工作树中检出。"); }
                next = local.oid;
                args.AddRange(new[] { "--", target });
            }
            else
            {
                if (list.locals.Any(b => b.name.Equals(target, StringComparison.OrdinalIgnoreCase)))
                { throw new InvalidOperationException("本地已存在同名分支，请直接切换或选择其他名称。"); }
                if (req.kind == "remote")
                {
                    var origin = list.others.FirstOrDefault(b => b.name == req.source && b.remote == req.remote);
                    if (origin == null || origin.oid != req.oid) { throw new InvalidOperationException("远端跟踪分支已变化，请重新选择。"); }
                    next = origin.oid;
                    args.AddRange(new[] { "--track=direct", "-c", target, "--", RemotePrefix + origin.remote + "/" + origin.name });
                }
                else if (req.kind == "new" && current.head != "" && current.head == req.oid)
                {
                    next = current.head;
                    args.AddRange(new[] { "--no-track", "-c", target, "--", next });
                }
                else { throw new InvalidOperationException("请从有效的提交或分支创建。"); }
            }
            // 切换前复核已展示的分支版本，Git 继续负责冲突与未跟踪文件保护。
            if (next != current.head) { CheckLocalOverlap(next); }
            Verify(req, true);
            git.Write(args);
            return "已切换到 " + target;
        }

        // 分支目标也改过的路径需要先处理。本地其他改动交由 Git 保留，绝不强制检出。
        private void CheckLocalOverlap(string next)
        {
            if (current.Files.Count == 0) { return; }
            if (current.head == "") { throw new InvalidOperationException("请先处理尚未提交的初始文件。"); }
            var local = new HashSet<string>(current.Files.Values.SelectMany(f => f.Pair()), StringComparer.OrdinalIgnoreCase);
            var paths = git.Read("diff", "--no-ext-diff", "--no-textconv", "--name-only", "-z", "--no-renames", current.head, Oid(next), "--");
            string hit = paths.Split(Git.Zero).FirstOrDefault(p => local.Contains(p));
            if (hit != null)
            { throw new InvalidOperationException("目标版本也修改了 " + hit + "，已保留本地改动。请先提交或处理该文件。"); }
        }
    }
}
