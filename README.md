# 枝览 Git · Windows

用目录树审阅本地仓库的工作区、暂存区和提交历史。支持按目录、按文件或按区块暂存，单栏和双栏差异、已阅标记、提交确认、恢复原始文件、撤销本地提交和创建反向提交。

[快速上手与安全边界](docs/快速上手.md)

## 实现

- `app/` 是 MoonBit 主程序，负责 Git 状态与历史解析、目录聚合、筛选、差异行配对、行内高亮、视图、审阅状态和操作流程。编译为 JS 目标。
- `native/` 是 .NET Framework 窗口与本机 Git 适配层，使用 WinForms、WebView2、Windows 文件夹选择器及标准 Git 命令。按路径限制操作、校验预览和创建本地恢复记录。
- `ui/` 提供 DOM 与 WebView2 消息适配、图标和样式，无本地 HTTP 服务。心智模型与 Git 自身的索引一致。
- `tests/` 通过新建的临时仓库做真实 Git 集成测试。桌面测试专用代码只在单独的测试构建中启用。

## 构建与检查

开发环境为 Windows x64、PowerShell 7、Git for Windows、MoonBit CLI 和 Node.js、.NET Framework 4.8 以及 WebView2 运行时。开发时使用 MoonBit CLI 0.1.20261218、moonc 1.0.0-rc3、Git 2.52.0.windows.1。首次构建会从 NuGet 下载并校验指定版本的 WebView2 SDK。

```powershell
moon check --target js
moon test --target js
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

若需要独立演练环境，运行 `./scripts/New-Sample.ps1`。脚本只创建新的本地样例，已有同名目录时会停止。样例无远程地址，不会推送。

本项目源码、发布目录和样例仓库相互隔离。发布物、临时仓库和编译缓存都在忽略清单内。
