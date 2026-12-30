# DiffPine

[中文](README.md) · [Core library](gitcore/README.md) · [Benchmarks](docs/BENCHMARKS.md)

DiffPine is a Windows Git client for reviewing changes by directory, revisiting edited hunks and separating unrelated changes in one working tree. The current desktop interface is in Chinese.

## Try it locally

On Windows x64 with .NET Framework 4.8 and WebView2 Runtime, run `DiffPine-1.2.2-portable-win-x64.exe` directly. It uses your existing Git or its bundled MinGit. For the ZIP edition, install Git for Windows, extract the entire archive and start `DiffPine.exe`. Git LFS projects need a Git installation with LFS.

To build from source, run the commands below from the repository root in PowerShell 7 with Node.js 24 and Git installed. The first build downloads the toolchain and dependencies. Use an empty cache for setup.

```powershell
$cache = Join-Path $env:LOCALAPPDATA 'DiffPine-build'
./scripts/Prepare-CI.ps1 -CacheDir $cache
./build.ps1 -CacheDir $cache -Check -Zip -SideBySide
./scripts/New-Sample.ps1 -WithRemote
```

Open `release/1.2.2/DiffPine/DiffPine.exe`, click **选择项目文件夹** and select `release/分支同步试用`. The sample uses a local Git remote. Create it once in a new directory.

1. Open **工作区** and select `web/src/views/users/index.vue`. Compare its staged and unstaged versions. Right-click a file or hunk to mark it reviewed.
2. Click a list header to expand it. Drag files or folders onto **暂不提交** to keep them out of regular commits. Ctrl-click to drag multiple files or use **批量移入** to select them independently. Use **计划** to split hunks across commits and **预览勾选** to review the selected versions. Moving or unchecking a file leaves Git staging intact.
3. Right-click **回滚** to restore a tracked file to HEAD. For new files, local deletion is opt-in. Use **恢复记录** to inspect backups. Automatic backups have a 128 MiB limit.
4. **提交历史** shows earlier revisions. **拉取** and **推送** open synchronization previews. Resolve conflicts in the left, center and right panes and review the final result before staging.

For a standalone library check run `./scripts/Pack-Core.ps1` after SDK preparation. For desktop state and Git integration checks run `./scripts/Test-Flow.ps1 -CacheDir $cache -SideBySide -Workbench`. See [build notes](docs/BUILD.md) for more targets.

[Changes](CHANGELOG.md) · [MIT](LICENSE) · [Third-party notices](THIRD_PARTY.md)
