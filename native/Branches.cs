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
        // 只克隆到明确指定的新目录。父目录必须存在，已有文件夹一律不复用。
        internal static string Clone(string source, string destination)
        {
            if (String.IsNullOrWhiteSpace(destination) || !System.Text.RegularExpressions.Regex.IsMatch(destination, @"^[A-Za-z]:[\\/]"))
            { throw new InvalidOperationException("请选择完整的新目录路径。"); }
            string path = System.IO.Path.GetFullPath(destination.Trim()).TrimEnd('\\', '/');
            string parent = System.IO.Path.GetDirectoryName(path);
            if (!System.IO.Directory.Exists(parent) || System.IO.Directory.Exists(path) || System.IO.File.Exists(path))
            { throw new InvalidOperationException("上级目录必须存在，目标目录须尚未创建。"); }
            string args = Engine.Run(new { parser = "clone", source = source ?? "", path });
            var result = new Git(parent).Exec(Engine.Codec().Deserialize<string[]>(args), write: true);
            try { result.Require(); }
            catch (InvalidOperationException ex) { throw new InvalidOperationException(CleanNetworkMessage(ex.Message)); }
            return path;
        }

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
