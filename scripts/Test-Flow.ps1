# 在虚拟 DOM 和真实本地 Git 之间走完整的分支与同步流程，不启动任何桌面窗口。@author liy
[CmdletBinding()]
param([switch]$Workbench, [switch]$Merge, [switch]$ChangeLists, [switch]$Preview, [switch]$SideBySide, [string]$CacheDir = (Join-Path $env:LOCALAPPDATA 'DiffPine-build'), [string]$AppDir)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$module = Join-Path ([IO.Path]::GetFullPath($CacheDir)) 'tests-js/node_modules/jsdom'
if (-not (Test-Path -LiteralPath "$module/package.json")) { throw '请先按 README 在测试缓存目录中安装 jsdom。' }
# 工作树的父目录不能在任何仓库里面，专项用例放到系统临时目录。
$testRoot = if ($Workbench) { [IO.Path]::GetTempPath() } else { Join-Path $root '.qa' }
$work = Join-Path $testRoot ('DiffPine-flow-' + [Guid]::NewGuid().ToString('N').Substring(0,12))
$null = [IO.Directory]::CreateDirectory($work)
if ($Merge) {
    & "$root/scripts/New-ConflictSample.ps1" -Destination "$work/sample" | Out-Null
    & git.exe -C "$work/sample" -c core.hooksPath=NUL branch --no-track 'team/出库' 'refs/remotes/origin/feature/order-review'
    if ($LASTEXITCODE) { throw '本地合入样例准备失败。' }
    $mode = 'merge'
} else {
    & "$root/scripts/New-Sample.ps1" -Destination "$work/sample" -WithRemote -ChangeLists:$ChangeLists | Out-Null
    $mode = if ($ChangeLists) { 'changelists' } elseif ($Workbench) { 'workbench' } else { 'sync' }
}
$native = (Get-ChildItem -LiteralPath "$root/native" -Filter '*.cs' | Where-Object { $_.Name -notin @('Desktop.cs','Picker.cs') }).FullName
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
& $csc /nologo /utf8output /codepage:65001 /platform:x64 /define:TEST /target:exe /r:System.Web.Extensions.dll "/out:$work/flow.exe" @native (Join-Path $root 'tests/FlowHost.cs')
if ($LASTEXITCODE) { throw '同步流程测试编译失败。' }
$app = if ($AppDir) { $AppDir } elseif ($Preview) { "$root/.qa/preview/DiffPine" } elseif ($SideBySide) { "$root/release/1.2.2/DiffPine" } else { "$root/release/DiffPine" }
Copy-Item -LiteralPath "$app/DiffPineCore.dll" -Destination $work
& node "$root/tests/flow.cjs" $module $work "$app/ui" $mode
if ($LASTEXITCODE) { throw "流程测试失败，样例保留在 $work" }
