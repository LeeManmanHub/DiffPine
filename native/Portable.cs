// 单文件启动器独立编译，启动前无需在 EXE 旁边放置任何 DLL。@author liy
#if PORTABLE_LAUNCHER
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Threading;
using System.Windows.Forms;

namespace DiffPine
{
    internal static class Portable
    {
        private static Stream Resource(string name)
        {
            Stream input = Assembly.GetExecutingAssembly().GetManifestResourceStream(name);
            if (input == null) { throw new InvalidDataException("便携包缺少 " + name); }
            return input;
        }

        // 对照 EXE 内的清单逐项验证，拒绝额外的 DLL、配置文件和目录联接。
        private static bool Verify(string dir, string prefix, Dictionary<string, string> files)
        {
            if ((File.GetAttributes(dir) & FileAttributes.ReparsePoint) != 0) { return false; }
            foreach (string path in Directory.EnumerateFileSystemEntries(dir))
            {
                string key = prefix + Path.GetFileName(path);
                var attributes = File.GetAttributes(path);
                if ((attributes & FileAttributes.ReparsePoint) != 0) { return false; }
                if ((attributes & FileAttributes.Directory) != 0)
                {
                    if (!Verify(path, key + "/", files)) { return false; }
                    continue;
                }
                string expected;
                if (!files.TryGetValue(key, out expected)) { return false; }
                using (var sha = SHA256.Create())
                using (var input = File.OpenRead(path))
                {
                    if (BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "") != expected) { return false; }
                }
                files.Remove(key);
            }
            return true;
        }

        private static bool Valid(string dir, string manifest)
        {
            if (!Directory.Exists(dir)) { return false; }
            var files = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (string line in manifest.Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries))
            {
                files.Add(line.Substring(65), line.Substring(0, 64));
            }
            return files.Count > 0 && Verify(dir, "", files) && files.Count == 0;
        }

        // 清单内容决定缓存目录。先展开到唯一目录，验证通过才让其他进程看到它。
        private static string Prepare(string root, string id)
        {
            string manifest;
            using (var reader = new StreamReader(Resource(id + ".sha256"), Git.Strict)) { manifest = reader.ReadToEnd(); }
            string dir = Path.Combine(root, id + "-" + Git.Digest(manifest).Substring(0, 24));
            using (var gate = new Mutex(false, @"Local\DiffPine-" + Git.Digest(dir)))
            {
                try { if (!gate.WaitOne(TimeSpan.FromMinutes(2))) { throw new IOException("等待组件准备超时，请重试。"); } }
                catch (AbandonedMutexException) { /* 前一个进程意外退出，重新检查完整性。 */ }
                try
                {
                    if (Valid(dir, manifest)) { return dir; }
                    string token = Guid.NewGuid().ToString("N");
                    string stage = Path.Combine(root, "new-" + token);
                    using (var zip = new ZipArchive(Resource(id + ".zip"), ZipArchiveMode.Read))
                    {
                        zip.ExtractToDirectory(stage);
                    }
                    if (!Valid(stage, manifest)) { throw new InvalidDataException("组件校验失败，请重新获取 DiffPine 单文件版。"); }
                    // 原目录有异常时保留现场，绝不递归删除未知内容。
                    if (Directory.Exists(dir)) { Directory.Move(dir, Path.Combine(root, "old-" + token)); }
                    Directory.Move(stage, dir);
                    return dir;
                }
                finally { gate.ReleaseMutex(); }
            }
        }

        [STAThread]
        private static int Main(string[] args)
        {
            bool check = args.Length == 1 && args[0] == "--portable-check";
            try
            {
                // 不能创建 DiffPine 用户目录，否则旧版 ZhiLanGit 的最近项目会被遮蔽。
                string root = check ? Path.Combine(Path.GetTempPath(), "DiffPine-Portable-Checks")
                    : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "DiffPinePortable");
                string app = Prepare(root, "app");
                string argument = check ? "--diffpine-portable-check"
                    : args.Length == 0 || args[0] == "" ? "" : Git.Arg(Path.GetFullPath(args[0]));
                var start = new ProcessStartInfo(Path.Combine(app, "DiffPine.exe"), argument)
                {
                    WorkingDirectory = app, UseShellExecute = false
                };
                // 优先保留已有 Git、LFS 和凭据助手。后备路径只在子进程中生效。
                if (check || Git.Exe == null)
                {
                    string cmd = Path.Combine(Prepare(root, "git"), "cmd");
                    start.EnvironmentVariables["PATH"] = cmd + ";" + start.EnvironmentVariables["PATH"];
                }
                using (Process child = Process.Start(start))
                {
                    if (!check) { return 0; }
                    if (!child.WaitForExit(60000)) { return 6; }
                    return child.ExitCode;
                }
            }
            catch (Exception ex)
            {
                if (!check) { MessageBox.Show("无法准备便携版，请检查本机缓存目录的写入权限和剩余空间。\n\n" + ex.Message, "DiffPine"); }
                return 1;
            }
        }
    }
}
#endif
