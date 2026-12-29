# <img src="ui/diffpine.svg" width="36" alt=""> DiffPine · Windows

用目录树审阅本地仓库的工作区、暂存区和提交历史。支持按目录、按文件、区块或行暂存，单栏和双栏差异、已阅标记、提交确认、恢复原始文件、撤销本地提交和创建反向提交。左侧导航可切换、新建、检出分支，获取远端分支，预览并确认拉取或推送。

[快速上手与安全边界](docs/快速上手.md)

本地分支列表支持预览并合入当前分支，无需绑定远端。发生冲突时与拉取共用同一套处理流程。

0.3.0 增加三栏合并。左侧本地、右侧传入，中间可以编辑完整代码。支持逐块选择、按顺序保留双方、简单冲突建议、撤销重做、离线草稿、双栏对比、逐文件暂存和最终确认。可调整强调色、目录密度、字号、换行、列宽和自动合入行为。

## 1.2.0 多任务与多仓库工作台

- 从左侧的多仓库工作台建立项目组，同时核对本地分支、改动、冲突和上下游进度。各仓库分别审阅与同步。可新建、打开、锁定或移除独立工作树。
- 在文件、目录或差异块上右键加入提交计划。每个计划有自己的草稿和实际提交预览。用独立索引核对同一文件的不同区块，保留其他计划的改动。提交前显示仓库、分支、作者和关联文件提醒，支持本机项目规则与模板。
- 目录显示增改删统计，支持目录历史和批量丢弃。工作区变化自动刷新，各视图分别记住阅读位置。可在改动中搜索文本、忽略空白、对新文件选行暂存、对比恢复备份和按文件临时保存。
- 分支图与引用日志提供提交详情、选择父版本、比较两个版本、从旧提交建分支、拣选、变基和修订最近提交。文件预览支持逐行追溯、图片对照、长差异分段和外部对比工具。
- 保留文件名状态色、明暗外观、可折叠侧栏和三栏合并。检查点继续手动创建。详情见[快速上手](docs/快速上手.md)。

## 0.7.1 弹窗和冲突编辑器

弹窗、设置、三栏合并和只读对比沿用雾蓝侧栏的外观。文件合并进度环跟随每个区块的实际状态，自动合入、手动确认、撤销和重做都会同步更新。进度只表示当前文件内的处理情况，应用结果前仍需核对代码。

## 0.7.0 可收起的导航栏

点左上角的侧栏图标，在完整导航与图标栏之间切换。水面高度代表当前视图的文件审阅进度。浅色和深色外观都支持系统的减少动态效果偏好。

## 0.6.4 提交选择与 Git 暂存分开

勾选框只控制本次提交范围。已暂存的文件默认勾选，取消勾选不会撤销 Git 添加。右键文件或点预览标题栏的“…”执行添加、取消暂存、标为已阅、还原等操作。提交预览按实际勾选显示，部分暂存的文件只提交暂存版本。选择性提交使用一次性索引保留未勾选的暂存内容。

## 0.6.3 右键忽略文件或目录

在工作区或“疑似产物”中右键文件或文件夹，选择“添加到 .gitignore”。核对路径后，规则写入仓库根目录的 `.gitignore`，不删除文件、不自动暂存。已跟踪文件继续显示。

## 0.6.2 新文件直接显示在改动树

普通新文件直接出现在改动树，标记为“未跟踪”。右键“添加到 Git”即可暂存。提交前也会提醒还有哪些普通新文件未加入。只有未跟踪的疑似产物单独收起。之前版本正在运行时，可使用 `./build.ps1 -SideBySide -Zip` 将新版构建至独立版本目录。脚本 Test-Flow 和 Test-Browser 同样支持 `-SideBySide`。

## 0.6.0 增量审阅

- 已阅从文件细化到差异块，目录显示进度。工作区的部分暂存文件分开审阅两个版本，可按已阅后变化、未审阅、已完成切换范围。再次打开项目可接续上次的单文件位置。
- 用项目级路径片段把前端、服务端和脚本归到同一个虚拟模块，在实际目录树和业务视图之间切换。
- 主动创建本地检查点，比较两个版本或与工作区对比，按文件、目录、文本区块恢复。支持排除规则、容量限制和手动确认清理。副本含源码，仅留在本机应用数据目录。
- 合并结果可按决策、行号和相邻重复提示复查，再进入最终暂存清单。

## 0.5.0 的日常工作流

- 点击文件夹名称连续查看目录改动，也可按住 Ctrl 多选文件。连续预览区分暂存与未暂存版本，每批八个文件。
- 单文件模式支持选行暂存和取消暂存。提交预览的已阅记录跟随实际暂存版本，筛选外已勾选的文件会在提交前单列提示。
- 使用 Git Stash 保存和恢复工作，可包含未跟踪文件，恢复时按需还原暂存区，原记录保留。
- 支持克隆后打开、管理远端名称及拉取和推送地址。选择“提交并推送”后先确认本地清单，再预览并确认远端操作。
- 在设置里可修改工作区快捷键。

## 实现

DiffPine 的窗口、任务栏和应用内图标共用 `ui/diffpine.svg`。构建时由 resvg 生成多尺寸 Windows 图标。已有用户继续使用原本机数据目录、WebView2 来源和存储键，保留草稿、恢复记录及界面偏好。

界面与本地引擎都是 MoonBit 程序。便携包无需 Node、MoonBit SDK 或本地 HTTP 服务。升级请完整解压，保留同目录的 `DiffPineCore.dll`、WebView2 文件和 `ui` 目录。

| 目录 | 职责 |
| --- | --- |
| `gitcore/` | 不依赖窗口和进程的 MoonBit 库。解析工作区、提交记录、重命名、未合并索引和差异块，计算三方合并区间与可自动合并的修改。 |
| `engine/` | 编译为 Windows x64 原生代码。决定分支切换、拉取推送、合并、暂存、提交、撤销、反向提交与历史检索的命令和顺序。校验目标引用、索引列表和提交范围。 |
| `app/` | MoonBit 主窗口。组织目录树、差异审阅、历史分页、冲突队列和同步确认。 |
| `shortcuts/` | 主窗口和事件适配层共用的键位规则与偏好校验。 |
| `webview/`、`dom/` | MoonBit 的消息回调、输入法、快捷键、焦点与滚动处理和浏览器接口绑定。 |
| `merger/` | MoonBit 三栏编辑会话。计算选边、忽略、手改、草稿、撤销后的定位、联动滚动、菜单与版本对比。保留 0.3.0 草稿格式。 |
| `editor/` | JavaScript 对接 CodeMirror 6 的事务历史、语法组件、行高测量和绘制。依赖打包到本地，许可证见 `Editor-LICENSES.txt`。 |
| `native/` | WinForms、WebView2 和本地 Git 进程。保留路径约束、预览票据、原始字节、指纹和备份。C 接口仅处理字符串长度和回调生命周期。 |
| `ui/` | 静态 HTML、图标和样式。 |
| `tests/` | 在临时仓库执行真实 Git 操作，验证工作区、分支和本机远端。 |

### 两个运行环境

浏览器只发送已有的操作请求。本机宿主持有预览的完整计划和单次票据，确认时由原生 MoonBit 引擎复核。只有随程序编译的动态库能回调宿主的 Git 进程接口。仓库路径与参数均按字面值传入。应用单个冲突结果会备份并暂存当前文件，合并提交和推送仍分别确认。

`moon build --target js --release` 生成主界面、WebView 桥和合并模块。合并模块以 ESM 格式与 CodeMirror 一起打包。`scripts/Build-Engine.ps1` 编译 `engine` 和 `gitcore` 的原生目标，使用 `moonc link-core` 与 Zig 的 C 编译器生成 DLL。SDK 目录必须包含编译器、头文件、核心库和运行时源码。

### 源码比例复核

`./scripts/Measure-Languages.ps1 -Minimum 80` 在仓库根目录即可运行。沿用 0.3.0 的自有运行时代码行数口径，包含 MoonBit、C#、C 和 JavaScript。排除测试、构建脚本、HTML/CSS、依赖、生成文件、样例和发行物。脚本同时给出更严格的统计，去掉空行和整行注释，将 MoonBit 文件内的嵌入式 JavaScript 行归入 JavaScript。文件字节数单列，不能把行数占比当成 GitHub 的语言统计或比赛评分。

## 构建与检查

开发环境为 Windows x64、PowerShell 7、Git for Windows、MoonBit CLI 和 Node.js、.NET Framework 4.8 以及 WebView2 运行时。开发时使用 MoonBit CLI 0.1.20261218、moonc 1.0.0-rc3、Git 2.52.0.windows.1。首次构建会校验并缓存 WebView2 SDK 和 Zig 0.14.1，工具均放在构建缓存目录。Windows 需要可用的 `tar.exe`。

```powershell
moon check engine --target native
moon check --target js
moon test --target js
npm ci --prefix ./editor --ignore-scripts --no-fund --no-audit
./build.ps1 -Check -Zip
./scripts/Measure-Languages.ps1 -Minimum 80
```

正式版输出到 `release/DiffPine/`。通过 `-CacheDir` 可使用独立工具缓存。若缓存中有 `moon/bin/moon.exe`，脚本会优先使用它。

仅在后台验证时，`./build.ps1 -Preview -Check` 会把独立构建写到 `.qa/preview`，可配合 `./scripts/Test-Flow.ps1 -Preview` 和 `./scripts/Test-Flow.ps1 -Preview -Merge` 运行。正式包与用户打开的工作区均不受影响。

如需额外测试原生窗口，可单独执行以下命令。

```powershell
./build.ps1 -GuiTest
$proc = Start-Process -FilePath (Resolve-Path '.qa/app/DiffPine.exe').Path -WindowStyle Hidden -PassThru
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
$cache = Join-Path $env:LOCALAPPDATA 'DiffPine-build'
npm install --prefix "$cache/tests-js" --ignore-scripts --no-fund --no-audit --save-exact jsdom@26.1.0
./scripts/Test-Flow.ps1 -CacheDir $cache
./scripts/Test-Flow.ps1 -CacheDir $cache -Merge
./scripts/Test-Browser.ps1 -Merge
```

验证独立版本目录与 ZIP 时，使用同一个工具缓存和下列命令。

```powershell
./build.ps1 -CacheDir $cache -Check -SideBySide -Zip
./scripts/Test-Flow.ps1 -CacheDir $cache -SideBySide
./scripts/Test-Flow.ps1 -CacheDir $cache -SideBySide -Merge
./scripts/Test-Flow.ps1 -CacheDir $cache -SideBySide -Workbench
./scripts/Test-Browser.ps1 -SideBySide -Workbench
./scripts/Test-Browser.ps1 -SideBySide -Merge
```

`WorkbenchTests.cs` 覆盖历史改写保护、冲突继续及中止、计划预览与实际提交的一致性、临时保存、工作树移除边界和大文件。`-Workbench` 联合回归在临时 Git 仓库中进一步验证交互和写入结果。浏览器录制使用合成的仓库和图片，外部工具测试只核对副本，不启动第三方程序。

若需要独立演练环境，运行 `./scripts/New-Sample.ps1`。脚本只创建新的本地样例，已有同名目录时会停止。默认样例无远端。运行 `./scripts/New-Sample.ps1 -WithRemote` 可在 `release/分支同步试用` 创建另一份样例，唯一远端为其 `.git/演练远端.git`。先推送当前分支，再切换到 `main` 拉取协作说明，也可以从远端检出 `team/mobile`。

`Test-Flow.ps1 -Merge` 会建立分叉的工作区和裸仓库，经由真实的拉取预演、合并、草稿恢复、手动编辑、暂存和双亲提交校验端到端行为。`Test-Browser.ps1 -Merge` 用录制的只读结果验证视觉和键盘交互，不会接收真实 Git 写入。`./scripts/New-ConflictSample.ps1 -StartMerge` 单独生成一份可自己操作的合并冲突试用仓库，已有目录不会覆盖。

本项目源码、发布目录和样例仓库相互隔离。发布物、临时仓库和编译缓存都在忽略清单内。
