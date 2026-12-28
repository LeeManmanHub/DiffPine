# 枝览 Git · Windows

用目录树审阅本地仓库的工作区、暂存区和提交历史。支持按目录、按文件或按区块暂存，单栏和双栏差异、已阅标记、提交确认、恢复原始文件、撤销本地提交和创建反向提交。顶部可切换、新建、检出分支，获取远端分支，预览并确认拉取或推送。

[快速上手与安全边界](docs/快速上手.md)

本地分支列表支持预览并合入当前分支，无需绑定远端。发生冲突时与拉取共用同一套处理流程。

0.3.0 增加三栏合并。左侧本地、右侧传入，中间可以编辑完整代码。支持逐块选择、按顺序保留双方、简单冲突建议、撤销重做、离线草稿、双栏对比、逐文件暂存和最终确认。可调整强调色、目录密度、字号、换行、列宽和自动合入行为。

## 实现

- `app/` 是 MoonBit 主程序，负责 Git 状态与历史解析、目录聚合、筛选、差异行配对、行内高亮、视图、审阅状态、分支筛选、同步目标选择和确认流程。编译为 JS 目标。
- `native/` 是 .NET Framework 窗口与本机 Git 适配层，使用 WinForms、WebView2、Windows 文件夹选择器及标准 Git 命令。按路径限制操作、校验预览和创建本地恢复记录。
- `ui/` 提供 DOM 与 WebView2 消息适配、图标和样式，无需本地 HTTP 服务，勾选状态直接反映 Git 索引。
- `app/merge_blocks.mbt` 根据共同祖先和 Git 变更范围划分区块并生成简单冲突建议。`merge_ui.mbt`、`merge_queue.mbt` 和 `merge_editor.mbt` 负责冲突列表、批量草稿和提交确认。
- `editor/` 提供 CodeMirror 6 三栏编辑、合入操作与两两对比。`model.js` 使用文本锚点和编辑器的同一份撤销历史，`workspace.js` 负责联动、分隔线和操作带，`view.js` 负责语法、实际折行高度与占位行。运行时完全离线，依赖许可证随包附在 `Editor-LICENSES.txt`。
- `native/ConflictFile.cs` 读取未合并索引的多个版本，`Resolve.cs` 校验快照并备份、应用单个文件，`MergeOperation.cs` 负责继续或中止已进行的 Git 操作。
- `tests/` 通过新建的临时仓库做真实 Git 集成测试。桌面测试专用代码只在单独的测试构建中启用。

## 构建与检查

开发环境为 Windows x64、PowerShell 7、Git for Windows、MoonBit CLI 和 Node.js、.NET Framework 4.8 以及 WebView2 运行时。开发时使用 MoonBit CLI 0.1.20261218、moonc 1.0.0-rc3、Git 2.52.0.windows.1。首次构建会从 NuGet 下载并校验指定版本的 WebView2 SDK。

```powershell
moon check --target js
moon test --target js
npm ci --prefix ./editor --ignore-scripts --no-fund --no-audit
./build.ps1 -Check -Zip
```

正式版输出到 `release/ZhiLanGit/`。通过 `-CacheDir` 可使用独立工具缓存。若缓存中有 `moon/bin/moon.exe`，脚本会优先使用它。

```powershell
./build.ps1 -GuiTest
$proc = Start-Process -FilePath (Resolve-Path '.qa/app/ZhiLanGit.exe').Path -WindowStyle Hidden -PassThru
$proc.WaitForExit()
Get-Content .qa/results/result.txt
```

桌面测试在独立的临时目录中创建合成提交和文件，依次检查选择文件、暂存、提交、恢复、历史、长行和大目录。结果最后一行应为 PASS 和检查数量。

## 不占用前台的测试

优先运行 `moon test --target js` 和 `./build.ps1 -Check -Zip`。它们无需操作用户的桌面。原生写操作测试使用独立的临时 Git 仓库，包含 CRLF、中文路径、部分暂存、历史恢复、工作树和过期状态检查。`SyncTests.cs` 用两个临时工作区和本地裸仓库验证分支切换、首次推送、快进、分叉合并预演、冲突和远端并发变化，测试只允许 file 协议。

已有便携包时，运行 `./scripts/Test-Browser.ps1`。它会先解压并逐文件比较 SHA-256，录制全新样例仓库中的只读响应，输出一个 `file://` 测试页地址。用 Ego 后台任务页打开这个地址即可验证实际发布的 MoonBit 代码和界面。以下是基本验收路径。

1. 工作区应显示 6 个改动。输入 `index.vue` 出现两个文件，输入 `users index.vue` 只保留一个。连续输入“审阅”“审阅清单”，再清空搜索，输入焦点应一直留在搜索框。
2. 选择订单页的 `index.vue`，切换双栏，能看到分页和筛选改动。再选用户页的同名文件，已暂存与未暂存两份差异应不同。
3. 提交预览中只有重命名的模型文件和部分暂存的用户页。历史中有三条记录，选择最早的提交，两个同名文件应打开各自的内容。
4. 点分支名或按 `Ctrl+B`，本地列表应有三个分支，可搜索“订单”。远端列表包含 `origin/team/mobile`。选择分支后应提示未提交文件数，返回后保留搜索词。
5. 预览推送当前分支应有 1 条待发送提交。拉取选择 `main` 并检查更新，应出现 1 条团队提交和快进说明。

提交条目可以点开。选择某条后应显示该提交的目录树和真实差异，“返回”回到原来的同步确认页。

测试页没有可调用系统命令的服务，不开放 Git 写入、真实系统对话框或实时搜索后端。测试适配文件只写入 `.qa`，不会进入正式包。

还可在专用测试缓存安装一次 jsdom，运行真实 Git 与发布版界面的联合回归。测试由 Node.js 载入编译后的 MoonBit 和前端适配层，通过标准输入输出与专用临时宿主交换消息，不开放端口。它会实际切换临时分支并读写本地模拟远端，不需要 WebView2 窗口。该测试依赖不会进入便携包。

```powershell
$cache = Join-Path $env:LOCALAPPDATA 'ZhiLanGit-build'
npm install --prefix "$cache/tests-js" --ignore-scripts --no-fund --no-audit --save-exact jsdom@26.1.0
./scripts/Test-Flow.ps1 -CacheDir $cache
./scripts/Test-Flow.ps1 -CacheDir $cache -Merge
./scripts/Test-Browser.ps1 -Merge
```

若需要独立演练环境，运行 `./scripts/New-Sample.ps1`。脚本只创建新的本地样例，已有同名目录时会停止。默认样例无远端。运行 `./scripts/New-Sample.ps1 -WithRemote` 可在 `release/分支同步试用` 创建另一份样例，唯一远端为其 `.git/演练远端.git`。先推送当前分支，再切换到 `main` 拉取协作说明，也可以从远端检出 `team/mobile`。

`Test-Flow.ps1 -Merge` 会建立分叉的工作区和裸仓库，经由真实的拉取预演、合并、草稿恢复、手动编辑、暂存和双亲提交校验端到端行为。`Test-Browser.ps1 -Merge` 用录制的只读结果验证视觉和键盘交互，不会接收真实 Git 写入。`./scripts/New-ConflictSample.ps1 -StartMerge` 单独生成一份可自己操作的合并冲突试用仓库，已有目录不会覆盖。

本项目源码、发布目录和样例仓库相互隔离。发布物、临时仓库和编译缓存都在忽略清单内。
