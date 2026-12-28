// 分支列表的窗口协议与网络地址脱敏。@author liy
using System;
using System.Collections.Generic;
using System.Linq;

namespace DiffPine
{
    internal sealed class BranchInfo
    {
        public string name = "", oid = "", remote = "", target = "", subject = "", delta = "";
        public bool here = false, occupied = false;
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
    }
}
