// 用不可见的宿主和全新的 WebView2 配置验证随包首页、最近记录与移除操作。@author liy
using Microsoft.Web.WebView2.Core;
using System;
using System.IO;
using System.Threading.Tasks;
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
