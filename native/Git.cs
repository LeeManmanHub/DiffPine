// 本机 Git 的命令边界与有限输出读取。@author liy
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;

namespace DiffPine
{
    // 参数由桌面端定义，网页不能提交命令行或可执行文件路径。
    internal sealed class Request
    {
        public int id { get; set; }
        public string action { get; set; }
        public string repo { get; set; }
        public string token { get; set; }
        public string path { get; set; }
        public string[] paths { get; set; }
        public string kind { get; set; }
        public string oid { get; set; }
        public int skip { get; set; }
        public string query { get; set; }
        public int context { get; set; }
        public string space { get; set; }
        public string message { get; set; }
        public string version { get; set; }
        public int hunk { get; set; }
        public string ticket { get; set; }
        public string remote { get; set; }
        public string target { get; set; }
        public string source { get; set; }
        public bool track { get; set; }
        public bool confirmDelete { get; set; }
    }

    // 仅读取必要长度，但始终排空标准流，避免 Git 阻塞。
    internal sealed class Result
    {
        internal int Code;
        internal byte[] Bytes;
        internal bool Truncated;
        internal string Error;
        internal string Text
        {
            get
            {
                if (Truncated) { throw new InvalidOperationException("Git 返回的数据超过限制，请缩小范围后再试。"); }
                try { return Git.Strict.GetString(Bytes); }
                catch (DecoderFallbackException)
                {
                    throw new InvalidOperationException("Git 返回了非 UTF-8 的路径或记录，为避免误操作已中止。");
                }
            }
        }

        internal Result Require(params int[] allowed)
        {
            if (allowed.Length == 0 ? Code == 0 : allowed.Contains(Code)) { return this; }
            string detail = (Error ?? "").Trim();
            if (detail.Length == 0) { detail = Git.Utf8.GetString(Bytes).Trim(); }
            if (detail.Length > 1800) { detail = detail.Substring(0, 1800) + "…"; }
            if (detail.Contains("index.lock")) { detail = "索引正被占用。请等待其他 Git 操作完成并刷新。\n" + detail; }
            if (detail.Contains("Author identity unknown")) { detail = "请先为这个仓库配置 Git 的 user.name 和 user.email。\n" + detail; }
            throw new InvalidOperationException(detail.Length == 0 ? "Git 操作失败，退出码 " + Code : detail);
        }
    }

    internal sealed class Git
    {
        internal static readonly UTF8Encoding Utf8 = new UTF8Encoding(false);
        internal static readonly UTF8Encoding Strict = new UTF8Encoding(false, true);

        // .NET Framework 启动子进程时会立即刷新标准输入的 StreamWriter。
        // 在 UTF-8 控制台下禁用前导码，防止 Git 的首个路径或补丁被加上 BOM。@author liy
        static Git()
        {
            Encoding input = Console.InputEncoding;
            if (input.CodePage == Utf8.CodePage && input.GetPreamble().Length > 0)
            {
                Console.InputEncoding = Utf8;
            }
        }

#if TEST
        internal static readonly string Data = Path.Combine(Path.GetTempPath(), "DiffPine-Checks-" + Guid.NewGuid().ToString("N"));
#else
        internal static readonly string Data = DataDirectory(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData));
#endif
        // 已有安装继续使用原目录，避免复制或移动包含用户代码的备份和 WebView2 配置。
        internal static string DataDirectory(string root)
        {
            string current = Path.Combine(root, "DiffPine");
            string previous = Path.Combine(root, "ZhiLanGit");
            return Directory.Exists(current) || !Directory.Exists(previous) ? current : previous;
        }

        internal static readonly char[] Zero = { '\0' };
        internal static readonly string Exe = FindGit();
        internal readonly string Root;

        internal Git(string root) { Root = root; }

        // 不在项目工作目录搜索 git.exe，避免同名程序遮盖系统 Git。
        private static string FindGit()
        {
            foreach (string part in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(';')
                .Concat(new[] { Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Git", "cmd"),
                  Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "Git", "cmd") }))
            {
                string dir = part.Trim().Trim('"');
                if (dir.Length < 3 || dir[1] != ':' || (dir[2] != '\\' && dir[2] != '/')) { continue; }
                try
                {
                    string file = Path.Combine(dir, "git.exe");
                    if (File.Exists(file)) { return Path.GetFullPath(file); }
                }
                catch (ArgumentException) { }
            }
            return null;
        }

        internal static string Digest(byte[] bytes)
        {
            using (var sha = SHA256.Create()) { return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", ""); }
        }

        internal static string Digest(string text) { return Digest(Utf8.GetBytes(text)); }

        // 适配 CreateProcess 的引号规则，不经过 cmd、PowerShell 或字符串拼接的 shell。
        internal static string Arg(string value)
        {
            if (value == null || value.IndexOf('\0') >= 0) { throw new ArgumentException("参数包含非法字符。"); }
            var result = new StringBuilder("\"");
            int n = 0;
            foreach (char c in value)
            {
                if (c == '\\') { n++; continue; }
                if (c == '"') { result.Append('\\', n * 2 + 1); }
                else { result.Append('\\', n); }
                result.Append(c);
                n = 0;
            }
            return result.Append('\\', n * 2).Append('"').ToString();
        }

        private static byte[] Drain(Stream stream, int limit, Action<byte[], int> consume = null)
        {
            using (var memory = new MemoryStream())
            {
                var buffer = new byte[32768];
                int count;
                while ((count = stream.Read(buffer, 0, buffer.Length)) > 0)
                {
                    if (consume != null) { consume(buffer, count); }
                    int keep = Math.Min(count, limit + 1 - (int)memory.Length);
                    if (keep > 0) { memory.Write(buffer, 0, keep); }
                }
                return memory.ToArray();
            }
        }

        internal Result Exec(IEnumerable<string> args, byte[] input = null, int limit = 24 * 1024 * 1024, bool write = false, string temporaryIndex = null, Action<byte[], int> consume = null)
        {
            if (String.IsNullOrEmpty(Exe)) { throw new InvalidOperationException("未找到 Git for Windows，请先安装 Git 并重新打开 DiffPine。"); }
            var options = new[] { "--no-pager", "--literal-pathspecs", "-c", "core.quotepath=false", "-c", "color.ui=false",
                "-c", "core.fsmonitor=false", "-c", "log.showSignature=false", "-c", "diff.relative=false",
                "-c", "i18n.logOutputEncoding=UTF-8" };
            var start = new ProcessStartInfo(Exe, String.Join(" ", options.Concat(args).Select(Arg)))
            {
                WorkingDirectory = Root, UseShellExecute = false, CreateNoWindow = true,
                RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true
            };
            // 不继承外层仓库或替代索引，避免从 IDE 启动时操作错误的项目。
            foreach (string key in new[] { "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY",
                "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_PREFIX", "GIT_EXTERNAL_DIFF", "GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS",
                "GIT_GLOB_PATHSPECS", "GIT_NOGLOB_PATHSPECS", "GIT_ICASE_PATHSPECS", "GIT_OPTIONAL_LOCKS" })
            { start.EnvironmentVariables.Remove(key); }
            // 仅限本机宿主生成的单次提交索引，不接受界面或父进程指定的路径。@author liy
            if (temporaryIndex != null) { start.EnvironmentVariables["GIT_INDEX_FILE"] = temporaryIndex; }
            start.EnvironmentVariables["GIT_TERMINAL_PROMPT"] = "0";
            start.EnvironmentVariables["GIT_NO_LAZY_FETCH"] = "1";
            // 使用本机已经配置的 SSH 或凭据管理器，后台任务不拉起登录窗口。
            start.EnvironmentVariables["GCM_INTERACTIVE"] = "Never";
            start.EnvironmentVariables["SSH_ASKPASS_REQUIRE"] = "never";
            start.EnvironmentVariables["LC_ALL"] = "C";
            if (!write) { start.EnvironmentVariables["GIT_OPTIONAL_LOCKS"] = "0"; }
            using (var proc = Process.Start(start))
            {
                var output = Task.Run(() => Drain(proc.StandardOutput.BaseStream, limit, consume));
                var errors = Task.Run(() => Drain(proc.StandardError.BaseStream, 65536));
                var stdin = Task.Run(() => {
                    try
                    {
                        using (var stream = proc.StandardInput.BaseStream)
                        {
                            if (input != null) { stream.Write(input, 0, input.Length); }
                        }
                    }
                    catch (IOException) { /* Git 可在读输入前拒绝参数，保留它的错误信息。 */ }
                });
                if (!proc.WaitForExit(write ? 240000 : 55000))
                {
                    try { proc.Kill(); } catch (InvalidOperationException) { }
                    throw new TimeoutException("Git 响应超时，请检查仓库和钩子状态，再刷新确认结果。");
                }
                if (!Task.WaitAll(new Task[] { output, errors, stdin }, 15000))
                { throw new TimeoutException("Git 子进程仍在占用数据流，请刷新确认结果。"); }
                return new Result { Bytes = output.Result, Truncated = output.Result.Length > limit, Code = proc.ExitCode,
                    Error = Utf8.GetString(errors.Result) };
            }
        }

        internal string Read(params string[] args) { return Exec(args).Require().Text; }

        internal void Write(IEnumerable<string> args, byte[] bytes = null)
        { Exec(args, bytes, write: true).Require(); }
    }
}
