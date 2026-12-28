// 仅编译到独立测试版，使用自建样例仓库和独立的 WebView2 数据目录。@author liy
#if GUI_TEST
using Microsoft.Web.WebView2.Core;
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace DiffPine
{
    internal sealed partial class Desktop
    {
        private readonly string qaDir = Path.GetFullPath(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "../results"));
        private const string Sample = "apps/web/src/views/orders/index.vue";
        private const string Other = "apps/web/src/views/users/index.vue";
        private const string Added = "docs/审阅步骤.md";
        private const string Removed = "service/src/cache/LegacyCache.java";
        private Git fixture;
        private string original, working;
        private int checks;

        private void ConfigureChecks()
        {
            Directory.CreateDirectory(qaDir);
            File.WriteAllText(Path.Combine(qaDir, "result.txt"), "RUNNING\n" + Git.Data + "\n", Git.Utf8);
            StartPosition = FormStartPosition.Manual;
            Location = new Point(-5000, -3000);
            ShowInTaskbar = false;
            ClientSize = new Size(2010, 1200);
        }

        private void Create(string name, string text)
        {
            var path = Path.Combine(fixture.Root, name);
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            File.WriteAllText(path, text, Git.Utf8);
        }

        // 每次新建唯一目录。所有真实写操作限定在此测试仓库内。
        private string CreateFixture()
        {
            Environment.SetEnvironmentVariable("GIT_CONFIG_GLOBAL", Path.Combine(Git.Data, "empty.gitconfig"));
            Environment.SetEnvironmentVariable("GIT_CONFIG_NOSYSTEM", "1");
            string path = Path.Combine(Git.Data, "lakehouse-console");
            Directory.CreateDirectory(path);
            fixture = new Git(path);
            fixture.Write(new[] { "init", "-b", "feature/order-filter" });
            fixture.Write(new[] { "config", "user.name", "DiffPine测试" });
            fixture.Write(new[] { "config", "user.email", "example@example.invalid" });
            fixture.Write(new[] { "config", "core.autocrlf", "false" });
            original = "<script setup lang=\"ts\">\nimport { computed, ref } from 'vue'\nimport { getOrders } from '@/api/orders'\n\nconst pageSize = ref(10)\nconst keyword = ref('')\nconst loading = ref(false)\n\nasync function refresh() {\n  loading.value = true\n  try {\n    await getOrders({ pageSize: pageSize.value })\n  } finally {\n    loading.value = false\n  }\n}\n\nconst countLabel = computed(() => '共 ' + pageSize.value + ' 条')\n</script>\n\n<template>\n  <OrderList :loading=\"loading\" />\n</template>\n";
            working = original.Replace("ref(10)", "ref(25)").Replace("const keyword = ref('')", "const keyword = ref('')\nconst status = ref('active')")
                .Replace("await getOrders({ pageSize: pageSize.value })", "await getOrders({\n      pageSize: pageSize.value,\n      keyword: keyword.value.trim(),\n      status: status.value,\n    })")
                .Replace("<OrderList :loading=\"loading\" />","<SearchBar v-model=\"keyword\" @search=\"refresh\" />\n  <OrderList :loading=\"loading\" :status=\"status\" />");
            Create(Sample, original);
            Create(Other, "<template>用户详情</template>\n");
            Create("apps/web/src/styles/list.css", ".table { padding: 16px; }\n");
            Create("apps/web/src/api/orders.ts", "export const getOrders = () => []\n");
            Create("service/src/OrderService.java", "class OrderService {}\n");
            Create(Removed,"class LegacyCache {}\n");
            Create("service/src/model/Order.java","class Order {}\n");
            Create("README.md","# Console\n");
            fixture.Write(new[] { "add", "-A" });
            fixture.Write(new[] { "commit", "-m", "feat(订单): 建立基础订单列表与用户页面" });
            Create("docs/使用说明.md", "示例文档\n");
            Create("apps/web/package.json","{\"version\": \"1.0\"}\n");
            fixture.Write(new[] { "add", "-A" });
            fixture.Write(new[] { "commit", "-m", "docs(项目): 补充本地运行说明", "-m", "包含前端安装和启动流程" });
            Create(Other, "<template>用户详情与订单</template>\n");
            fixture.Write(new[] { "add", "--", Other });
            fixture.Write(new[] { "commit", "-m", "feat(用户): 新增关联订单入口" });
            Create(Sample, working);
            Create(Other, "<template>用户详情和最近订单</template>\n");
            Create("apps/web/src/styles/list.css", ".table { padding: 24px; }\n");
            Create("apps/web/src/api/orders.ts", "export const getOrders = async (filter) => fetchOrders(filter)\n");
            Create("service/src/OrderService.java","class OrderService { int count = 30; }\n");
            File.Delete(Path.Combine(path, Removed));
            fixture.Write(new[] { "mv", "--", "service/src/model/Order.java", "service/src/model/OrderModel.java" });
            fixture.Write(new[] { "add", "--", "apps/web/src/api/orders.ts", Other });
            Create(Other, "<template>用户详情和全部订单</template>\n");
            Create(Added, "# 审阅\n\n确认提交内容。\n");
            Create("apps/web/package.json","{\"version\": \"1.1\"}\n");
            Create("README.md","# Console\n\n本地开发\n");
            return path;
        }

        private void LogCheck(string text)
        { File.AppendAllText(Path.Combine(qaDir, "result.txt"), text + "\n", Git.Utf8); }

        private async Task<string> Eval(string expression)
        {
            var raw = await browser.CoreWebView2.ExecuteScriptAsync("(()=>{try{return String(" + expression + ")}catch(e){return 'ERR '+e.message}})()");
            return new JavaScriptSerializer().Deserialize<string>(raw);
        }

        private async Task WaitFor(string expression, string label)
        {
            var clock = Stopwatch.StartNew();
            while (clock.ElapsedMilliseconds < 12000)
            {
                if (await Eval("!document.body.classList.contains('busy') && !!(" + expression + ")") == "true")
                { LogCheck("ok " + (++checks) + " " + label); return; }
                await Task.Delay(80);
            }
            throw new Exception(label + "\n" + expression + "\n" + await Eval("document.body.innerText.slice(0,2000)"));
        }

        private async Task Press(string key, string data = null)
        {
            string selector = "button[data-action=\"" + key + "\"]" + (data == null ? "" : "[data-value=\"" + data + "\"]");
            var literal = new JavaScriptSerializer().Serialize(selector);
            var result = await Eval("document.querySelector(" + literal + ").click()");
            if (result != "undefined") { throw new Exception(selector + ": " + result); }
        }

        private async Task Input(string id, string text)
        {
            var literal = new JavaScriptSerializer().Serialize(text);
            await Eval("(()=>{let e=document.getElementById('" + id + "');e.value=" + literal + ";e.dispatchEvent(new Event('input',{bubbles:true}));return true;})()");
        }

        private async Task Screenshot(string name)
        {
            await Task.Delay(160);
            using (var image = File.Create(Path.Combine(qaDir, name + ".png")))
            { await browser.CoreWebView2.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, image); }
        }

        private void VerifyCheck(bool pass, string label)
        {
            if (!pass) { throw new Exception("Failed: " + label); }
            LogCheck("ok " + (++checks) + " " + label);
        }

        // 操作真正的按钮，再从样例仓库独立读取 HEAD、索引和磁盘。
        private async Task WriteChecks()
        {
            await Press("block-menu", "0");
            await Press("hunk", "0");
            await WaitFor("document.querySelector('.file.active .partial') && document.querySelectorAll('.hunk').length===1", "staged only the first block");
            VerifyCheck(fixture.Read("show", ":" + Sample).Contains("ref(25)") && !fixture.Read("show", ":" + Sample).Contains("SearchBar"), "index has only the chosen hunk");
            await Press("kind", "index");
            await WaitFor("document.querySelector('.diff-scroll')?.innerText.includes('ref(25)')", "switch to staged half");
            await Press("block-menu", "0");
            await Press("hunk", "0");
            await WaitFor("document.querySelectorAll('.hunk').length===2 && !document.querySelector('.file.active .partial')", "unstage from staged preview");
            await Press("block-menu", "1");
            await Press("drop-hunk", "1");
            await WaitFor("document.querySelector('dialog[open] [data-action=confirm]')", "requires confirmation for discarded hunk");
            await Press("confirm");
            await WaitFor("document.querySelectorAll('.hunk').length===1 && document.querySelector('#toast').innerText.includes('回滚')","discarded the second block");
            var sample = Path.Combine(fixture.Root, Sample);
            VerifyCheck(!File.ReadAllText(sample).Contains("SearchBar") && File.ReadAllText(sample).Contains("ref(25)"), "discarded one block on disk");
            await Press("records");
            await WaitFor("document.querySelector('button[data-action=recover]')", "recovery listed");
            await Screenshot("recovery");
            await Press("recover");
            await Press("confirm");
            await WaitFor("document.querySelectorAll('.hunk').length===2 && document.querySelector('#toast').innerText.includes('恢复')", "recovered from backup");
            VerifyCheck(File.ReadAllText(sample) == working, "byte-identical original document");

            await Input("filter", "orders/index.vue");
            await WaitFor("document.querySelectorAll('.file').length===1", "full path filter distinguishes same leaf names");
            await Press("toggle-dir", "");
            await WaitFor("document.querySelector('.file.active .check.on') && document.querySelector('#composer').innerText.includes('4 个')", "filtered folder selects only matching files");
            await Input("message","feat(订单): 提交列表筛选");
            await Press("commit");
            await WaitFor("document.querySelectorAll('.commit-list>div').length===4 && document.querySelector('.commit-list').innerText.includes('仅已暂存部分')","confirmation includes filtered-out staged files");
            await Screenshot("commit");
            await Press("dismiss");
            await Press("tab","index");
            await WaitFor("document.querySelectorAll('.file').length===4 && document.querySelector('#diff-scroll')","staged tree and diff");
            await Screenshot("index");
            string head = fixture.Read("rev-parse","HEAD").Trim();
            await Press("commit");
            await Press("confirm");
            await WaitFor("document.body.dataset.page==='work' && document.querySelector('#toast').innerText.includes('已提交') && document.querySelector('#diff-scroll')", "committed via desktop");
            VerifyCheck(fixture.Read("rev-parse","HEAD").Trim()!=head && fixture.Read("show","HEAD:"+Sample)==working &&
                fixture.Read("show","HEAD:"+Other).Contains("最近订单") && File.ReadAllText(Path.Combine(fixture.Root,Other)).Contains("全部订单"),"commit left unstaged edits alone");
            await Press("tab","history");
            await WaitFor("document.querySelector('.log-item.active')?.innerText.includes('提交列表筛选') && document.querySelector('#diff-scroll')", "new commit in history");
            await Press("undo");
            await Press("confirm");
            await WaitFor("document.body.dataset.page==='work' && document.querySelector('#toast').innerText.includes('已撤销') && document.querySelector('#diff-scroll')","undo through confirmation");
            VerifyCheck(fixture.Read("rev-parse","HEAD").Trim()==head && File.ReadAllText(sample)==working && fixture.Read("show",":"+Sample)==working,"local undo kept index and worktree");
            await Press("select", Other);
            await WaitFor("document.querySelector('.file.active .partial') && document.querySelector('#diff-scroll')","pick partially staged file");
            await Press("file-menu");
            await Press("menu-stage");
            await WaitFor("document.querySelector('dialog[open] [data-action=confirm]')", "partial stage warning");
            await Press("confirm");
            await WaitFor("!document.querySelector('.file.active .partial') && document.querySelector('#diff-scroll')","explicitly stage remaining changes");
            await Press("toggle-dir","");
            await WaitFor("document.querySelector('.section-title .check.on') && document.querySelector('.fresh-file')","selected new document without staging");
            await Input("message", "test(样例): 验证反向提交");
            await Press("commit");
            await Press("confirm");
            await WaitFor("document.querySelector('#review').innerText.includes('工作区干净')", "clean after second submit");
            string submitted = fixture.Read("rev-parse", "HEAD").Trim();
            await Press("tab", "history");
            await WaitFor("document.querySelector('.log-item.active')?.innerText.includes('验证反向提交') && document.querySelector('#diff-scroll')", "clean history view");
            await Press("revert");
            await Press("confirm");
            await WaitFor("document.querySelector('.log-item.active')?.innerText.includes('Revert') && document.querySelector('#diff-scroll')", "safe revert through UI");
            VerifyCheck(fixture.Read("rev-parse","HEAD^").Trim() == submitted && File.ReadAllText(sample)==original, "revert kept original history");
            await Input("log-input","验证反向提交");
            await Press("search-log");
            await WaitFor("document.querySelectorAll('.log-item').length===2 && document.querySelector('#diff-scroll')","search message in history");
            await Press("revision",submitted);
            await WaitFor("document.querySelector('.log-item.active').dataset.value==='" + submitted + "' && document.querySelector('#diff-scroll')", "choose older revision");
            await Press("select",Sample);
            await WaitFor("document.querySelector('.file.active .file-name').dataset.value==='" + Sample + "' && document.querySelector('[data-action=file-menu]') && document.querySelector('#diff-scroll')", "pick historic file");
            await Press("file-menu");
            await Press("menu-restore");
            await Press("confirm");
            await WaitFor("document.body.dataset.page==='work' && document.querySelector('#diff-scroll') && document.querySelectorAll('.file').length===1","restored historical file to worktree");
            VerifyCheck(File.ReadAllText(sample)==working && fixture.Read("show",":"+Sample)==original,"restoring did not change index");
            await Press("file-menu");
            await Press("menu-restore");
            await Press("confirm");
            await WaitFor("document.querySelector('#review').innerText.includes('工作区干净')", "discard file from worktree");
            VerifyCheck(File.ReadAllText(sample)==original, "discard file restored content");
        }

        private async Task LayoutChecks()
        {
            const string longFile = "long-lines.txt";
            Create(longFile, "begin " + new string('x',1300) + " END\n");
            for (int i = 0; i < 1200; i++)
            { Create(String.Format("bulk/module-{0:D2}/index-{1:D4}.vue",i/40,i), "export const x = " + i + "\n"); }
            var clock = Stopwatch.StartNew();
            await Press("refresh");
            await WaitFor("document.querySelectorAll('.file').length===1201 && document.querySelector('.fresh-file') && document.querySelector('#diff-scroll')","ordinary new files in the main tree");
            LogCheck("bulk-open-ms " + clock.ElapsedMilliseconds);
            await Input("filter","module-16 0660");
            await WaitFor("document.querySelectorAll('.file').length===1 && document.querySelector('.file.active')?.innerText.includes('0660')","narrow large tree to one result");
            await Input("filter",longFile);
            await WaitFor("document.querySelector('#split-scroll') && !document.querySelector('#split-scroll').hidden","long line has a shared horizontal scroll");
            await Eval("document.querySelector('#split-scroll').scrollLeft=500");
            await WaitFor("document.querySelector('#diff-scroll').style.getPropertyValue('--code-x')==='-500px'","horizontal offset synchronized");
            VerifyCheck(await Eval("document.querySelector('#diff-scroll').scrollWidth<=document.querySelector('#diff-scroll').clientWidth+2") == "true","left and right column boundaries remain visible");
            await Press("wrap");
            await WaitFor("!document.querySelector('#split-scroll') && document.querySelector('.diff-scroll.wrap')","long lines wrap");
            ClientSize = new Size(1380,850);
            await Task.Delay(140);
            await Screenshot("compact");
            VerifyCheck(await Eval("document.querySelector('header').scrollWidth<=document.body.clientWidth") == "true","header fits compact window");
            await Press("tab","history");
            await WaitFor("document.querySelector('.log-item.active') && document.querySelector('#diff-scroll')","history fits compact window");
            await Screenshot("compact-history");
        }

        private async void RunChecks()
        {
            bool failed = false;
            try
            {
                await WaitFor("document.querySelector('#welcome-path') && document.querySelector('.intro')","welcome");
                await Eval("(()=>{window.qaFailures=[];window.addEventListener('error', e => window.qaFailures.push(e.message));return true;})()");
                await Screenshot("welcome");
                await Press("open");
                await Input("path", Path.Combine(fixture.Root,"apps"));
                await Press("by-path");
                await WaitFor("document.querySelectorAll('.file').length >= 9 && document.querySelector('#diff-scroll')","opened example repository");
                await Press("select", Sample);
                await WaitFor("document.querySelectorAll('.hunk').length >= 2 && document.querySelector('.file.active').innerText.includes('index.vue')","selected orders/index.vue");
                await Screenshot("work");
                await Press("layout","split");
                await WaitFor("document.querySelectorAll('.pair').length > 1","split lines");
                await Screenshot("split");
                await Press("file-menu");
                await Press("menu-seen");
                await WaitFor("document.querySelector('.file.active .seen')", "mark reviewed");
                await Press("tab","history");
                await WaitFor("document.querySelectorAll('.log-item').length === 3 && document.querySelector('#diff-scroll')","loaded history");
                await Screenshot("history");
                await Press("settings");
                await Press("theme");
                await Screenshot("settings");
                await Press("dismiss");
                await Screenshot("dark");
                await Press("tab","work");
                await WaitFor("document.querySelector('.file.active .seen') && document.querySelector('#diff-scroll')","review persisted");
                await Press("open");
                await Screenshot("open");
                await Press("dismiss");
                await WriteChecks();
                await LayoutChecks();
                string failures = await Eval("window.qaFailures.join('|')");
                VerifyCheck(String.IsNullOrEmpty(failures), "no runtime errors across resizing and actions: " + failures);
                LogCheck("PASS " + checks);
            }
            catch (Exception ex)
            {
                LogCheck("FAIL " + ex);
                failed = true;
            }
            if (failed) { try { await Screenshot("failure"); } catch (Exception) { } }
            Close();
        }
    }
}
#endif
