// 工作树的本机路径保护和只读仓库总览。@author liy
using System;
using System.IO;
using System.Linq;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        // 已保存路径被移动后，不能把外层仓库当作原项目。
        internal static Snapshot Overview(string root)
        {
            var item = new Repository(root);
            if (!SameLocation(root, item.Root)) { throw new InvalidOperationException("原项目路径已变化，请重新添加。"); }
            return item.Refresh();
        }

        private static bool SameLocation(string a, string b)
        {
            return String.Equals(Path.GetFullPath(a).TrimEnd('\\'), Path.GetFullPath(b).TrimEnd('\\'), StringComparison.OrdinalIgnoreCase);
        }

        private static string CheckNewTree(Invocation call)
        {
            string path = call.target;
            if (String.IsNullOrWhiteSpace(path) || path.Length < 4 || path[1] != ':' || (path[2] != '\\' && path[2] != '/') ||
                path.StartsWith("\\\\") || path.Trim() != path || path.EndsWith(".") || path.Substring(2).Contains(":"))
            { throw new InvalidOperationException("请填写本机绝对路径和新目录名。"); }
            string full = Path.GetFullPath(path).TrimEnd('\\');
            var parent = Directory.GetParent(full);
            if (parent == null || !parent.Exists || File.Exists(full) || Directory.Exists(full) ||
                Path.GetFileName(full).Equals(".git", StringComparison.OrdinalIgnoreCase))
            { throw new InvalidOperationException("请选择已存在的父目录，目标必须是尚未创建的新目录。"); }
            for (var p = parent; p != null; p = p.Parent)
            {
                if ((p.Attributes & FileAttributes.ReparsePoint) != 0 || call.paths.Any(s => SameLocation(s, p.FullName)) ||
                    File.Exists(Path.Combine(p.FullName, ".git")) || Directory.Exists(Path.Combine(p.FullName, ".git")))
                { throw new InvalidOperationException("请在现有仓库和目录链接之外新建工作树。"); }
            }
            return full;
        }

        private string InspectTree(string location)
        {
            string full = Path.GetFullPath(location);
            if (SameLocation(full, Root) || !File.Exists(Path.Combine(full, ".git")) ||
                (File.GetAttributes(full) & FileAttributes.ReparsePoint) != 0)
            { throw new InvalidOperationException("不能移除当前工作树或目录链接。"); }
            var other = new Repository(full);
            if (!SameLocation(other.Root, full) || other.Operation() != "" ||
                !SameLocation(git.Read("rev-parse","--path-format=absolute","--git-common-dir").TrimEnd('\r','\n'),
                    other.git.Read("rev-parse","--path-format=absolute","--git-common-dir").TrimEnd('\r','\n')))
            { throw new InvalidOperationException("工作树身份或进行中的操作已变化，请重新检查。"); }
            return "";
        }
    }
}
