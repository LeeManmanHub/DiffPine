// 用不可见的宿主和全新的 WebView2 配置验证随包首页、最近记录与移除操作。@author liy
using Microsoft.Web.WebView2.Core;
using System;
using System.Collections.Generic;
using System.IO;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

internal static class PortableView
{
    private static Task Navigate(CoreWebView2 page)
    {
        var loaded = new TaskCompletionSource<bool>();
        EventHandler<CoreWebView2NavigationCompletedEventArgs> handler = null;
        handler = (sender, args) =>
        {
            page.NavigationCompleted -= handler;
            if (args.IsSuccess) { loaded.SetResult(true); }
            else { loaded.SetException(new IOException(args.WebErrorStatus.ToString())); }
        };
        page.NavigationCompleted += handler;
        page.Navigate("https://app.zhilan.test/index.html");
        return loaded.Task;
    }

    private static async Task Check(CoreWebView2 page, string script)
    {
        if (await page.ExecuteScriptAsync(script) != "true") { throw new InvalidOperationException(script); }
    }

    // 仅回放只读状态。输入发送到隐藏的 WebView2，不移动系统鼠标，也不访问本机仓库。@author liy
    private static async Task CheckListDrag(CoreWebView2Controller controller)
    {
        controller.AllowExternalDrop = false;
        controller.ShouldDetectMonitorScaleChanges = false;
        controller.RasterizationScale = 1;
        controller.Bounds = new System.Drawing.Rectangle(0, 0, 1240, 800);
        var page = controller.CoreWebView2;
        var json = new JavaScriptSerializer();
        const string root = "C:/sample/列表测试";
        page.WebMessageReceived += (sender, args) =>
        {
            var request = json.Deserialize<Dictionary<string, object>>(args.TryGetWebMessageAsString());
            int id = (int)request["id"];
            object data;
            switch ((string)request["action"])
            {
                case "ready": data = new { initial = root, git = "fixture" }; break;
                case "open":
                    data = new { root, name = "列表测试", branch = "main", tracking = "", head = new string('a',40),
                        state = "", operation = "", mergeHead = "", mergeMessage = "", author = "", token = "fixture",
                        raw = " M api/api.iml\0", stamps = new object(), indexStamps = new object() };
                    break;
                case "diff":
                    data = new { text = "", notice = "测试", version = "1", canHunk = false, canRestore = false,
                        canLines = false, paged = false, blockKeys = new string[0] };
                    break;
                default: return;
            }
            page.PostWebMessageAsString(json.Serialize(new { id, ok = true, data }));
        };
        // 不可见窗口暂停绘制，避免侧栏入场动画停在视口外。
        await page.CallDevToolsProtocolMethodAsync("Emulation.setEmulatedMedia", "{\"features\":[{\"name\":\"prefers-reduced-motion\",\"value\":\"reduce\"}]}");
        await Navigate(page);
        const string source = "[data-action=select][data-cl-source]";
        const string target = "[data-cl-target] b";
        for (int i = 0; i < 100; i++)
        {
            if (await page.ExecuteScriptAsync("!!document.querySelector('" + source + "')") == "true") { break; }
            await Task.Delay(30);
        }
        await Check(page, "!!document.querySelector('" + source + "') && !document.querySelector('" + source + "').draggable");
        await SendMouse(page, source, "mousePressed");
        await SendMouse(page, ".cl-head.active", "mouseMoved");
        await SendMouse(page, target, "mouseMoved");
        await Check(page, "document.querySelector('.cl-over b')?.innerText === '暂不提交' && document.querySelector('.cl-drag-badge')?.innerText === '移至 暂不提交'");
        await SendMouse(page, target, "mouseReleased");
        await Check(page, "!document.querySelector('.cl-drag-badge,[data-cl-source]') && document.querySelector('[data-cl-target] .cl-toggle span').textContent === '1'");
        await page.ExecuteScriptAsync("document.querySelector('[data-cl-target] button').click()");
        await Check(page, "document.querySelector('[data-cl-source][data-action=select]')?.dataset.value === 'api/api.iml'");
        Console.WriteLine("PASS WebView2 关闭外部拖入时，按下、移动、高亮、松手移入暂不提交");
    }

    private static async Task SendMouse(CoreWebView2 page, string selector, string type)
    {
        // 按布局换算坐标，命中标题内的文字和图标也应能移动。
        string point = await page.ExecuteScriptAsync("(()=>{const r=document.querySelector('" + selector + "').getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2}})()");
        var json = new JavaScriptSerializer();
        var pos = json.Deserialize<Dictionary<string, double>>(point);
        var input = new { type, x = pos["x"], y = pos["y"], button = "left", buttons = type == "mouseReleased" ? 0 : 1, clickCount = type == "mouseMoved" ? 0 : 1 };
        await page.CallDevToolsProtocolMethodAsync("Input.dispatchMouseEvent", json.Serialize(input));
    }

    [STAThread]
    private static int Main(string[] args)
    {
        int exit = 1;
        using (var parent = new Control())
        using (var timeout = new Timer { Interval = 40000 })
        {
            var handle = parent.Handle;
            timeout.Tick += (s, e) => Application.ExitThread();
            timeout.Start();
            parent.BeginInvoke(new Action(async () =>
            {
                CoreWebView2Controller controller = null;
                try
                {
                    var env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "profile"));
                    controller = await env.CreateCoreWebView2ControllerAsync(handle);
                    controller.IsVisible = false;
                    var page = controller.CoreWebView2;
                    page.SetVirtualHostNameToFolderMapping("app.zhilan.test", args[0], CoreWebView2HostResourceAccessKind.Deny);
                    await Navigate(page);
                    await Check(page, "!!document.querySelector('.recents') && !localStorage.getItem('zhilan:recent')");
                    await page.ExecuteScriptAsync("window.diffpine.save('recent', JSON.stringify(['C:/sample/测试项目']))");
                    await Navigate(page);
                    await Check(page, "document.querySelector('.recent').textContent.includes('测试项目')");
                    await page.ExecuteScriptAsync("document.querySelector('.recent .forget').click()");
                    await Check(page, "localStorage.getItem('zhilan:recent') === '[]' && !document.querySelector('.recent')");
                    Console.WriteLine("PASS WebView2 界面、独立最近列表、重新加载与移除");
                    await CheckListDrag(controller);
                    exit = 0;
                }
                catch (Exception ex) { Console.Error.WriteLine(ex); }
                finally
                {
                    if (controller != null) { controller.Close(); }
                    Application.ExitThread();
                }
            }));
            Application.Run();
        }
        return exit;
    }
}
