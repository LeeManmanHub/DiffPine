# DiffPine

[![DiffPine Windows](https://github.com/LeeManmanHub/DiffPine/actions/workflows/windows.yml/badge.svg?branch=main)](https://github.com/LeeManmanHub/DiffPine/actions/workflows/windows.yml) · [中文](README.md) · [MIT](LICENSE)

DiffPine is a Windows Git client for reviewing changes by directory, revisiting edited hunks and separating unrelated changes in one working tree. The current desktop interface is in Chinese.

**[Download the Windows x64 EXE](https://github.com/LeeManmanHub/DiffPine/releases/download/v1.2.2/DiffPine-1.2.2-portable-win-x64.exe)** · [Desktop ZIP](https://github.com/LeeManmanHub/DiffPine/releases/download/v1.2.2/DiffPine-1.2.2-win-x64.zip) · [Release notes and checksums](https://github.com/LeeManmanHub/DiffPine/releases/tag/v1.2.2) · [Mooncakes](https://mooncakes.io/docs/LeeManmanHub/diffpine-review@0.1.0)

![DiffPine shows two index.vue files under different directories and three side-by-side changes to the orders page](docs/workspace.png)

## Try it locally

On Windows x64 with .NET Framework 4.8 and WebView2 Runtime, run `DiffPine-1.2.2-portable-win-x64.exe` directly. It uses your existing Git or its bundled MinGit. For the ZIP edition, install Git for Windows, extract the entire archive and start `DiffPine.exe`. Git LFS projects need a Git installation with LFS.

To try the desktop app with a sample repository, run the following in PowerShell 7 with Git installed. The sample uses a local remote.

```powershell
git clone https://github.com/LeeManmanHub/DiffPine.git
Set-Location DiffPine
./scripts/New-Sample.ps1 -WithRemote -ChangeLists
```

Click **选择项目文件夹** and open `release/分支同步试用`. In `web/src/views/orders/index.vue`, find the hunk that changes the button label from **刷新** to **查询订单**. Right-click its header, choose **此块加入提交计划**, enter a plan name and click **新建并加入**. Open **计划**, select your plan, enter a commit message and click **核对实际差异**. The preview should contain just the label change. Close it without committing.

## Run the MoonBit example

With the MoonBit toolchain and Node.js installed, run `moon run examples/review --target js` from the repository root. The example runs in memory and prints the following results. Only the second hunk needs another review.

```text
files=2 reviewed=1 artifacts=1
recheck=[1]
```

To use the core library in your own project, run `moon add LeeManmanHub/diffpine-review@0.1.0` and import `"LeeManmanHub/diffpine-review/gitcore"` in `moon.pkg`. See the [library guide](gitcore/README.md) for the different import paths used in the desktop source and standalone archive.

## Build from source

The Windows build uses `moonc 1.0.0-rc3+59b6157b9`. Run the commands below from the repository root in PowerShell 7 with Node.js 24 and Git installed. The first build downloads the toolchain and dependencies. Use an empty cache for setup.

```powershell
$cache = Join-Path $env:LOCALAPPDATA 'DiffPine-build'
./scripts/Prepare-CI.ps1 -CacheDir $cache
$env:MOON_HOME = Join-Path $cache 'moon'
$env:PATH = "$env:MOON_HOME/bin;$env:PATH"
./build.ps1 -CacheDir $cache -Check -Zip -SideBySide
```

Open `release/1.2.2/DiffPine/DiffPine.exe` and select the sample repository created above.

1. Open **工作区** and select `web/src/views/users/index.vue`. Compare its staged and unstaged versions. Right-click a file or hunk to mark it reviewed.
2. Click a list header to expand it. Drag files or folders onto **暂不提交** to keep them out of regular commits. Ctrl-click to drag multiple files or use **批量移入** to select them independently. Use **计划** to split hunks across commits and **预览勾选** to review the selected versions. Moving or unchecking a file leaves Git staging intact.
3. Right-click **回滚** to restore a tracked file to HEAD. For new files, local deletion is opt-in. Use **恢复记录** to inspect backups. Automatic backups have a 128 MiB limit.
4. **提交历史** shows earlier revisions. **拉取** and **推送** open synchronization previews. Resolve conflicts in the left, center and right panes and review the final result before staging.

For a standalone library check run `./scripts/Pack-Core.ps1` after SDK preparation. For desktop state and Git integration checks run `./scripts/Test-Flow.ps1 -CacheDir $cache -SideBySide -Workbench`. See [build notes](docs/BUILD.md) for more targets.

[Changes](CHANGELOG.md) · [Benchmarks](docs/BENCHMARKS.md) · [Third-party notices](THIRD_PARTY.md)
