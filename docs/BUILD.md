# 在 Windows 从源码复现

## 构建便携包

使用 Windows x64、PowerShell 7、Git for Windows、Node.js 24（本次为 24.14.0）、.NET Framework 4.8 及 WebView2 Runtime。在项目根目录执行，路径可含中文。首次准备需要联网读取公开依赖。构建脚本校验 MoonBit SDK、标准库、Zig 和 WebView2 压缩包摘要，npm 使用锁文件。复用已有缓存时需确保来源可信。

```powershell
$cache = Join-Path $env:LOCALAPPDATA 'DiffPine-build'
# 新缓存仅执行一次，已准备好时跳过
./scripts/Prepare-CI.ps1 -CacheDir $cache
$env:MOON_HOME = Join-Path $cache 'moon'
$env:PATH = "$env:MOON_HOME/bin;$env:PATH"
./scripts/Measure-Languages.ps1 -Minimum 80
./scripts/Pack-Core.ps1
./build.ps1 -CacheDir $cache -Check -Zip -SideBySide
```

- 桌面入口为 `release/1.2.2/DiffPine/DiffPine.exe`。便携包为 `release/DiffPine-1.2.2-win-x64.zip`。请保留同目录中的 DLL、ui 和许可说明。重复打包前先确认该版本未在运行，或在独立源码副本中构建。
- 独立源码归档位于 `artifacts/core-*/liy-diffpine-review-1.2.2.zip`。打包脚本会解压归档，在 JS、Wasm-GC 上测试并运行示例，检查 native 目标。它使用本地模块名 `liy/diffpine-review`，不会上传到 Mooncakes。
- 从其他项目使用已发布的核心库时，运行 `moon add LeeManmanHub/diffpine-review@0.1.0`。桌面版和核心库分别维护版本号，详见[三种导入路径与示例](../gitcore/README.md)。
- 已有 MoonBit CLI 和 Node.js 时可直接运行 `moon run examples/review --target js`。输出 `files=2 reviewed=1 artifacts=1` 和 `recheck=[1]`，表示 2 个审阅文件中已有 1 个已阅，另有 1 个疑似产物，第二轮只需复查第 2 个区块。
- 当前工作流以 1.0.0-rc3+59b6157b9 编译器为准。只检查原生引擎时用 `moon check engine --target native`。界面和 DOM 包需要 JS 后端。

## 更新桌面试用版

本地更新后执行以下命令。它在独立目录构建单文件，运行回归和内置 Git 测试，通过后覆盖当前用户桌面的 `DiffPine.exe`。桌面重定向也会跟随 Windows 设置。构建或自检失败时沿用旧版，已有 Release 文件保持原样。

```powershell
./build.ps1 -CacheDir $cache -Desktop -Check
```

## 单文件版

在上述工具缓存准备好后，单独运行以下命令。首次构建会下载并校验官方 MinGit x64。只分发 `release/DiffPine-1.2.2-portable-win-x64.exe` 即可。

```powershell
./build.ps1 -CacheDir $cache -Portable -Check
./scripts/Test-Portable.ps1 -CacheDir $cache -Flows
```

启动器按内容摘要将程序组件缓存到 `%LOCALAPPDATA%\DiffPinePortable`。系统 Git 不可用时才展开 MinGit。每次启动校验使用的组件，异常目录保留为 `old-*`。退出所有实例后可清理这个程序缓存，下次运行会重新生成。自检在临时目录测试缓存复用和修复，`-Flows` 还会用内置 Git 测试临时仓库。

用户数据与程序缓存分开。新用户使用 `%LOCALAPPDATA%\DiffPine`，仅有旧目录时继续使用 `%LOCALAPPDATA%\ZhiLanGit`。最近 12 个项目的路径由 WebView2 在本机的 `WebView2` 子目录管理，存储键为 `zhilan:recent`。移除最近记录不会删除项目。回滚备份与检查点分别位于 `Recovery` 和 `Checkpoints`，请勿将整个用户数据目录发给他人。

## 不打开桌面窗口的测试

下列脚本使用合成样例和本机文件远端。不要在设置了 GIT_DIR、GIT_WORK_TREE 或 GIT_INDEX_FILE 的会话运行。确保 Git 已能从 PATH 调用。

```powershell
./scripts/Test-Flow.ps1 -CacheDir $cache -SideBySide -Workbench
./scripts/Test-Flow.ps1 -CacheDir $cache -SideBySide -ChangeLists
./scripts/Test-Flow.ps1 -CacheDir $cache -SideBySide -Merge
./scripts/Test-Flow.ps1 -CacheDir $cache -SideBySide
./scripts/Test-Browser.ps1 -SideBySide
./scripts/Test-Browser.ps1 -SideBySide -ChangeLists
./scripts/Test-Browser.ps1 -SideBySide -Merge
./scripts/Measure-Review.ps1 -CacheDir $cache -UseBuiltEngine -Runs 3
```

`-Check` 运行 MoonBit、编辑器、Git、分支同步、冲突和工作台回归。Test-Flow 在虚拟 DOM 中操作真实本地 Git，Test-Browser 校验压缩包并输出只读样例网址。只读页只能回放已录制的宿主响应。Measure-Review 的 `-UseBuiltEngine` 复用本次已编译的 DLL，改过引擎后应去掉该参数重编。

## 自己试用

```powershell
./scripts/New-Sample.ps1 -WithRemote
./scripts/New-ConflictSample.ps1 -Destination "$PWD/release/三栏演练" -StartMerge
```

打开第一个仓库，检查目录树里的 6 个改动、部分暂存和目录审阅。打开第二个仓库，观察冲突队列并在合并编辑器中逐块选择。样例脚本拒绝覆盖已有目录。如果已按 [README](../README.md) 创建带有 `.iml` 文件的样例，可复用该仓库，跳过第一条命令。

[持续集成配置](../.github/workflows/windows.yml) 在 Windows 上执行上述构建和检查。权限为只读，无发布、推送、上传或签名步骤。测试样例、构建缓存、原始测量产物不进入版本库。
