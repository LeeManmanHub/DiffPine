# 只在随机临时目录内验证实际交付的 EXE，包括无系统 Git 时的运行方式。@author liy
[CmdletBinding()]
param([switch]$Flows, [string]$CacheDir = (Join-Path $env:LOCALAPPDATA 'DiffPine-build'), [string]$Executable)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$temp = Join-Path ([IO.Path]::GetTempPath()) ('dp-' + [Guid]::NewGuid().ToString('N').Substring(0,12))
$null = [IO.Directory]::CreateDirectory("$temp/send")
$exe = Join-Path $temp 'send/独立 便携版.exe'
if (-not $Executable) { $Executable = "$root/release/DiffPine-1.2.2-portable-win-x64.exe" }
Copy-Item -LiteralPath $Executable -Destination $exe
$cache = Join-Path $temp 'DiffPine-Portable-Checks'

function Invoke-PortableCheck {
    $job = Start-Process -FilePath $exe -ArgumentList '--portable-check' -PassThru -WindowStyle Hidden -Wait -WorkingDirectory "$temp/send"
    if ($job.ExitCode -ne 0) { throw "便携版自检失败，退出码 $($job.ExitCode)，保留样例 $temp" }
}

$oldTemp, $oldTmp, $oldPath = $env:TEMP, $env:TMP, $env:PATH
try {
    $env:TEMP = $env:TMP = $temp
    $env:PATH = "$env:WINDIR\System32;$env:WINDIR"
    Invoke-PortableCheck
    $app = (Get-ChildItem -LiteralPath $cache -Directory -Filter 'app-*').FullName
    $git = (Get-ChildItem -LiteralPath $cache -Directory -Filter 'git-*').FullName
    if (-not $app -or -not $git) { throw '缺少独立应用或 Git 目录' }
    $before = (Get-Item -LiteralPath "$app/DiffPine.exe").CreationTimeUtc
    $original = (Get-FileHash -LiteralPath "$app/ui/app.js").Hash
    Invoke-PortableCheck
    if ((Get-Item -LiteralPath "$app/DiffPine.exe").CreationTimeUtc -ne $before) { throw '缓存未复用' }
    if (@(Get-ChildItem -LiteralPath "$temp/send" -Force).Count -ne 1) { throw 'EXE 旁产生了额外文件' }
    [IO.File]::WriteAllText("$app/ui/app.js", 'damaged', [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText("$git/extra.txt", 'extra', [Text.UTF8Encoding]::new($false))
    Invoke-PortableCheck
    if ((Get-FileHash -LiteralPath "$app/ui/app.js").Hash -ne $original -or (Test-Path -LiteralPath "$git/extra.txt")) { throw '缓存未修复' }
    Write-Output "PASS 单文件独立启动、重复使用、缓存修复及 WebView2 / MoonBit 加载 $temp"
    $env:TEMP, $env:TMP = $oldTemp, $oldTmp
    $env:PATH = "$git\cmd;$oldPath"
    & git.exe --version
    if ($LASTEXITCODE -or (Get-Command git.exe).Source -ne (Get-Item "$git/cmd/git.exe").FullName) { throw '未使用内置 Git' }
    if ($Flows) {
        $csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
        Copy-Item -LiteralPath "$app/Microsoft.Web.WebView2.Core.dll","$app/WebView2Loader.dll" -Destination $temp
        & $csc /nologo /utf8output /codepage:65001 /platform:x64 /target:exe /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Web.Extensions.dll "/r:$temp\Microsoft.Web.WebView2.Core.dll" "/out:$temp\view.exe" "$root\tests\PortableView.cs"
        if ($LASTEXITCODE) { throw '便携版界面测试编译失败。' }
        & "$temp/view.exe" (Join-Path $app 'ui')
        if ($LASTEXITCODE) { throw '便携版界面测试失败。' }
        & "$PSScriptRoot/Test-Flow.ps1" -CacheDir $CacheDir -AppDir $app -ChangeLists
        & "$PSScriptRoot/Test-Flow.ps1" -CacheDir $CacheDir -AppDir $app -Workbench
        & "$PSScriptRoot/Test-Flow.ps1" -CacheDir $CacheDir -AppDir $app -Merge
        & "$PSScriptRoot/Test-Flow.ps1" -CacheDir $CacheDir -AppDir $app
    }
} finally {
    $env:TEMP, $env:TMP, $env:PATH = $oldTemp, $oldTmp, $oldPath
}
# 成功后只清理本次创建的临时副本，失败保留现场供复查。
$fixture = Get-Item -LiteralPath $temp
$parent = (Get-Item -LiteralPath ([IO.Path]::GetTempPath())).FullName.TrimEnd('\')
if ($fixture.FullName -eq [IO.Path]::GetFullPath($temp) -and $fixture.Parent.FullName -eq $parent -and
    $fixture.Name -match '^dp-[a-f0-9]{12}$' -and -not ($fixture.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    Remove-Item -LiteralPath $fixture.FullName -Recurse -Force
}
