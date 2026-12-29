// 外部工具只能接收两份临时副本，仓库文件和索引从不作为可写参数。@author liy
using System;
using System.IO;
using System.Text.RegularExpressions;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        // 清理时只处理本次创建的确切文件。工具仍占用副本时保留，关闭窗口时再重试。
        internal sealed class ComparisonCopies : IDisposable
        {
            internal string Left, Right, Folder;

            private static void Release(string path)
            {
                if (!String.IsNullOrEmpty(path) && File.Exists(path) &&
                    (File.GetAttributes(path) & FileAttributes.ReparsePoint) == 0)
                {
                    File.SetAttributes(path, FileAttributes.Normal);
                    File.Delete(path);
                }
            }

            public void Dispose()
            {
                try
                {
                    if (String.IsNullOrEmpty(Folder) || !Directory.Exists(Folder) ||
                        (File.GetAttributes(Folder) & FileAttributes.ReparsePoint) != 0) { return; }
                    Release(Left);
                    Release(Right);
                    Directory.Delete(Folder, false);
                }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }

        internal ComparisonCopies PrepareComparison(Request req)
        {
            var entry = VersionEntry(req);
            const int limit = 64 * 1024 * 1024;
            var left = ReadSide(req, entry, true, limit);
            var right = ReadSide(req, entry, false, limit);
            string ext = Path.GetExtension(entry.Path);
            if (!Regex.IsMatch(ext, @"^\.[0-9a-zA-Z]{1,12}$") ||
                Regex.IsMatch(ext, @"^\.(exe|cmd|bat|ps1|scr|com|cpl|dll|msi|lnk|hta|url|vbs)$", RegexOptions.IgnoreCase))
            { ext = ".txt"; }
            var pair = new ComparisonCopies();
            pair.Folder = Path.Combine(Git.Data, "External", Guid.NewGuid().ToString("N"));
            try
            {
                Directory.CreateDirectory(pair.Folder);
                pair.Left = Path.Combine(pair.Folder, (left == null ? "before-absent" : "before") + ext);
                pair.Right = Path.Combine(pair.Folder, (right == null ? "after-absent" : "after") + ext);
                File.WriteAllBytes(pair.Left, left ?? new byte[0]);
                File.WriteAllBytes(pair.Right, right ?? new byte[0]);
                File.SetAttributes(pair.Left, FileAttributes.ReadOnly);
                File.SetAttributes(pair.Right, FileAttributes.ReadOnly);
                return pair;
            }
            catch { pair.Dispose(); throw; }
        }
    }
}
