// DiffPine 的 WinForms 窗口。WebView2 只承载本地编译后的 MoonBit 界面。@author liy
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace DiffPine
{
    internal sealed partial class Desktop : Form
    {
        // WebView2 以来源隔离本地存储。沿用旧的虚拟主机以保留偏好、已阅标记和提交草稿。
        private const string AppHost = "app.zhilan.test";
        private const string AppUrl = "https://" + AppHost + "/index.html";
        private readonly WebView2 browser = new WebView2();
        private readonly string initial;
        private readonly SemaphoreSlim gate = new SemaphoreSlim(1, 1);
        private Repository repo;
        private RepositoryMonitor monitor;
        private readonly System.Windows.Forms.Timer watchTimer = new System.Windows.Forms.Timer { Interval = 300 };
        private bool modifying, mergeEdited, closeRequested;
        private readonly System.Collections.Generic.List<Repository.ComparisonCopies> copies =
            new System.Collections.Generic.List<Repository.ComparisonCopies>();

        // 只接受用户在本机选择的程序，不从仓库配置或页面命令读取启动参数。
        private static string ToolFile { get { return Path.Combine(Git.Data, "external-diff.txt"); } }

        private static string DiffTool()
        {
            string path = File.Exists(ToolFile) ? File.ReadAllText(ToolFile, Git.Strict) : "";
            if (path.Length < 4 || path[1] != ':' || path[2] != '\\' ||
                !path.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || !File.Exists(path)) { return ""; }
            return path;
        }

        private string ChooseTool()
        {
            using (var picker = new OpenFileDialog { Title = "选择可信的双文件对比程序", Filter = "Windows 应用程序|*.exe",
                CheckFileExists = true, RestoreDirectory = true, Multiselect = false })
            {
                if (picker.ShowDialog(this) != DialogResult.OK) { return DiffTool(); }
                string path = Path.GetFullPath(picker.FileName);
                if (path.Length < 4 || path[1] != ':' || !path.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
                { throw new InvalidOperationException("请选择本机的对比工具 .exe。"); }
                Directory.CreateDirectory(Git.Data);
                File.WriteAllText(ToolFile, path, Git.Strict);
                return path;
            }
        }

        private async Task<object> StartComparison(Request req)
        {
            string tool = DiffTool();
            if (tool == "" || tool != req.target) { throw new InvalidOperationException("请重新确认外部对比程序。"); }
            var pair = await Task.Run(() => repo.PrepareComparison(req));
            try
            {
                using (var child = Process.Start(new ProcessStartInfo(tool, Git.Arg(pair.Left) + " " + Git.Arg(pair.Right))
                    { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(tool) }))
                {
                    // 单实例编辑器会把参数转交现有进程，副本保留到 DiffPine 退出。
                    copies.Add(pair);
                }
                return new { path = pair.Folder };
            }
            catch { pair.Dispose(); throw; }
        }

        [STAThread]
        public static void Main(string[] args)
        {
#if PORTABLE
            // 便携版无窗口自检只加载随包组件，不打开任何仓库或 WebView2 用户配置。@author liy
            if (args.Length == 1 && args[0] == "--diffpine-portable-check")
            {
                try
                {
                    string dir = AppDomain.CurrentDomain.BaseDirectory;
                    if (String.IsNullOrEmpty(CoreWebView2Environment.GetAvailableBrowserVersionString())) { Environment.ExitCode = 2; return; }
                    if (Engine.Run(new { parser = "changes", text = "" }) != "[]") { Environment.ExitCode = 3; return; }
                    new Git(dir).Exec(new[] { "--version" }).Require();
                    if (!File.Exists(Path.Combine(dir, "ui", "index.html"))) { Environment.ExitCode = 4; }
                }
                catch (Exception) { Environment.ExitCode = 5; }
                return;
            }
#endif
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new Desktop(args.Length > 0 ? args[0] : ""));
        }

        internal Desktop(string location)
        {
            initial = location;
            Text = "DiffPine";
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            BackColor = Color.FromArgb(247, 249, 251);
            StartPosition = FormStartPosition.CenterScreen;
            var area = Screen.FromPoint(Cursor.Position).WorkingArea;
            // 按显示缩放比例布局，避免 150% DPI 上的代码区域只剩几行。
            float zoom;
            using (var metrics = Graphics.FromHwnd(IntPtr.Zero)) { zoom = metrics.DpiX / 96f; }
            MinimumSize = new Size(Math.Min(area.Width, (int)(920 * zoom)), Math.Min(area.Height, (int)(605 * zoom)));
            Size = new Size(Math.Min((int)(area.Width * .94), (int)(1430 * zoom)),
                Math.Min((int)(area.Height * .93), (int)(910 * zoom)));
            browser.Dock = DockStyle.Fill;
            browser.AllowExternalDrop = false;
            Controls.Add(browser);
            Shown += Initialize;
            watchTimer.Tick += (sender, args) => {
                if (!modifying && monitor != null && monitor.Take())
                { Post(Serializer().Serialize(new { id = 0, command = "watch" })); }
            };
            FormClosed += (sender, args) => { watchTimer.Dispose(); if (monitor != null) { monitor.Dispose(); } foreach (var pair in copies) { pair.Dispose(); } };
            FormClosing += (sender, e) =>
            {
                if (modifying && e.CloseReason == CloseReason.UserClosing)
                {
                    e.Cancel = true;
                    MessageBox.Show(this, "正在执行 Git 操作，请等它完成后再关闭。", "DiffPine");
                }
                else if (mergeEdited && e.CloseReason == CloseReason.UserClosing)
                {
                    // 原生关窗也必须等到用户确认放弃，或本机草稿真正落盘。
                    e.Cancel = true;
                    closeRequested = true;
                    Post(Serializer().Serialize(new { id = 0, command = "exit" }));
                }
            };
#if GUI_TEST
            CreateFixture();
            initial = "";
            ConfigureChecks();
#endif
        }

        private async void Initialize(object sender, EventArgs e)
        {
            try
            {
                if (!File.Exists(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "DiffPineCore.dll")))
                { throw new FileNotFoundException("缺少 DiffPineCore.dll，请完整解压便携包后再启动 DiffPine。"); }
                var env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(Git.Data, "WebView2"));
                await browser.EnsureCoreWebView2Async(env);
                var web = browser.CoreWebView2;
                web.Settings.AreDevToolsEnabled = false;
                web.Settings.AreDefaultContextMenusEnabled = false;
                web.Settings.IsStatusBarEnabled = false;
                web.Settings.AreHostObjectsAllowed = false;
                web.Settings.IsWebMessageEnabled = true;
                web.Settings.AreBrowserAcceleratorKeysEnabled = false;
                web.Settings.IsZoomControlEnabled = false;
                web.Settings.IsSwipeNavigationEnabled = false;
                web.Settings.IsBuiltInErrorPageEnabled = false;
                web.Settings.IsGeneralAutofillEnabled = false;
                web.Settings.IsPasswordAutosaveEnabled = false;
                web.SetVirtualHostNameToFolderMapping(AppHost, Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "ui"), CoreWebView2HostResourceAccessKind.Deny);
                web.NewWindowRequested += (s, msg) => { msg.Handled = true; };
                web.PermissionRequested += (s, msg) => { msg.State = CoreWebView2PermissionState.Deny; };
                web.DownloadStarting += (s, msg) => { msg.Cancel = true; };
                web.NavigationStarting += (s, msg) => { if (msg.Uri != AppUrl) { msg.Cancel = true; } };
                web.WebMessageReceived += Receive;
                web.NavigationCompleted += (s, msg) =>
                {
                    if (!msg.IsSuccess) { MessageBox.Show(this, "无法打开界面，请确认已完整解压程序及 ui 文件夹。\n" + msg.WebErrorStatus, "DiffPine"); }
#if GUI_TEST
                    else { RunChecks(); }
#endif
                };
                web.Navigate(AppUrl);
            }
            catch (WebView2RuntimeNotFoundException)
            {
                if (MessageBox.Show(this, "这台电脑缺少 Microsoft Edge WebView2 运行时。是否打开微软官方下载页？安装后请重新打开 DiffPine。",
                    "DiffPine", MessageBoxButtons.YesNo, MessageBoxIcon.Information) == DialogResult.Yes)
                {
                    const string download = "https://developer.microsoft.com/microsoft-edge/webview2/#download";
                    try { Process.Start(new ProcessStartInfo(download) { UseShellExecute = true }); }
                    catch (System.ComponentModel.Win32Exception) { MessageBox.Show(this, download, "DiffPine"); }
                }
                Close();
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, "启动失败，请检查 Microsoft Edge WebView2 运行时及程序文件。\n\n" + ex.Message, "DiffPine");
                Close();
            }
        }

        private static JavaScriptSerializer Serializer()
        { return new JavaScriptSerializer { MaxJsonLength = 64 * 1024 * 1024, RecursionLimit = 24 }; }

        // 文件选择和剪贴板留在 STA 线程，Git 进程和序列化在后台运行。
        private async Task<object> Execute(Request req)
        {
            switch (req.action)
            {
                case "ready": return new { initial, git = Git.Exe ?? "" };
                case "toolInfo": return new { path = DiffTool() };
                case "chooseTool":
                    await Task.Yield();
                    return new { path = ChooseTool() };
                case "forgetTool":
                    if (File.Exists(ToolFile)) { File.Delete(ToolFile); }
                    return new { path = "" };
                case "pick":
                    // 先退出 WebView2 的消息栈，再进入 Windows 模态循环。
                    await Task.Yield();
                    return new { path = Picker.Select(this) };
                case "copy":
                    if (!String.IsNullOrEmpty(req.path)) { Clipboard.SetText(req.path); }
                    return new { };
                case "clone":
                    modifying = true;
                    return new { path = await Task.Run(() => Repository.Clone(req.source, req.path)) };
                case "overview": return await Task.Run(() => Repository.Overview(req.path));
                case "open":
                    var next = await Task.Run(() => new Repository(req.path));
                    RepositoryMonitor listener = null;
                    // 网络盘可能没有监听权限，仍允许手动刷新。先监听再读取快照，避免打开时漏事件。
                    try { listener = await Task.Run(() => next.MonitorChanges()); }
                    catch (Exception) { Post(Serializer().Serialize(new { id = 0, command = "watch-unavailable" })); }
                    Snapshot snap;
                    try { snap = await Task.Run(() => next.Refresh()); }
                    catch { if (listener != null) { listener.Dispose(); } throw; }
                    if (monitor != null) { monitor.Dispose(); }
                    monitor = listener;
                    watchTimer.Enabled = monitor != null;
                    repo = next;
                    Text = snap.name + "  ·  DiffPine";
                    return snap;
            }
            if (repo == null || req.repo != repo.Root) { throw new InvalidOperationException("请重新打开仓库。"); }
            if (req.action == "externalDiff") { return await StartComparison(req); }
            if (req.action == "reveal")
            {
                var args = await Task.Run(() => repo.RevealArguments(req));
                Process.Start(new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"), args) { UseShellExecute = false });
                return new { };
            }
            if (req.action == "folder")
            {
                string path = repo.Root;
                if (req.kind == "backup") { path = repo.RecoveryRoot; Directory.CreateDirectory(path); }
                Process.Start(new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"), Git.Arg(path)) { UseShellExecute = false });
                return new { };
            }
            switch (req.action)
            {
                case "blame": case "pictures": case "scanDiff": case "pageDiff": case "trees": case "graph": case "historyRefs":
                case "revisionInfo": case "compare": case "backupDiff": case "shelves": case "shelfFiles":
                case "rollbackPreview": case "refresh": case "diff": case "changed": case "log": case "records": case "branches": case "conflict": break;
                default: modifying = true; break;
            }
            return await Task.Run(() => repo.Dispatch(req));
        }

        // 串行处理请求。输入、输出都使用 WebMessage，禁止网页直接调用系统对象。
        private async void Receive(object sender, CoreWebView2WebMessageReceivedEventArgs e)
        {
            if (e.Source != AppUrl || browser.Source == null || browser.Source.AbsoluteUri != AppUrl) { return; }
            Request req;
            try { req = Serializer().Deserialize<Request>(e.TryGetWebMessageAsString()); }
            catch (Exception) { return; }
            if (req == null) { return; }
            if (req.id == 0 && req.action == "editorState")
            {
                mergeEdited = req.kind == "dirty";
                if (closeRequested && req.kind == "exit" && !modifying)
                { BeginInvoke(new Action(Close)); }
                closeRequested = false;
                return;
            }
            if (req.id <= 0) { return; }
            await gate.WaitAsync();
            try
            {
                object result = await Execute(req);
                string response = await Task.Run(() => Serializer().Serialize(new { req.id, ok = true, data = result }));
                Post(response);
            }
            catch (Exception ex)
            {
                Post(Serializer().Serialize(new { req.id, ok = false, data = ex.GetBaseException().Message }));
            }
            finally { modifying = false; gate.Release(); }
        }

        private void Post(string response)
        {
            if (!IsDisposed && !browser.IsDisposed && browser.CoreWebView2 != null && browser.Source.AbsoluteUri == AppUrl)
            { browser.CoreWebView2.PostWebMessageAsString(response); }
        }
    }
}
