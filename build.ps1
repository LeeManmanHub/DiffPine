# 使用 Windows 自带的 .NET Framework 和 MoonBit 的 JS 目标构建便携版。@author liy
[CmdletBinding()]
param(
    [string]$CacheDir = (Join-Path $env:LOCALAPPDATA "DiffPine-build"),
    [switch]$Check,
    [switch]$Preview,
    [switch]$SideBySide,
    [switch]$GuiTest,
    [switch]$Zip,
    [switch]$Portable,
    [switch]$Desktop
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$OutputEncoding = $utf8
$CacheDir = [IO.Path]::GetFullPath($CacheDir)
$null = [IO.Directory]::CreateDirectory($CacheDir)
$root = $PSScriptRoot
$view = Join-Path $CacheDir 'wv'
$version = '1.0.3537.50'
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$target = Join-Path $root 'release/DiffPine'
# 单文件版只取本次干净构建的内容，绝不打包用户正在使用的目录。@author liy
if ($Desktop) { $Portable = $true }
if ($Portable) {
    if ($Preview -or $GuiTest -or $Zip -or $SideBySide) { throw '请单独使用 -Portable，可与 -Check 一起使用。' }
    $target = Join-Path $root ('.qa/portable-' + [Guid]::NewGuid().ToString('N') + '/DiffPine')
}
# 旧版正在使用时，可选择在独立目录生成完整的新版本。
if ($SideBySide) { $target = Join-Path $root 'release/1.2.2/DiffPine' }
if ($Preview) {
    if ($GuiTest -or $Zip) { throw '独立验证构建不用于桌面测试或正式发布。' }
    $target = Join-Path $root '.qa/preview/DiffPine'
}
if ($GuiTest) {
    if ($Zip) { throw '测试版不能打包为发布产物。' }
    $target = Join-Path $root '.qa/app'
}
if (Test-Path -LiteralPath "$CacheDir/moon/bin/moon.exe") {
    $env:MOON_HOME = Join-Path $CacheDir 'moon'
    $env:PATH = "$env:MOON_HOME\bin;$env:PATH"
}
if (-not (Get-Command -Name moon -ErrorAction SilentlyContinue)) {
    throw '请安装 MoonBit CLI，或通过 -CacheDir 指定含 moon/bin/moon.exe 的工具缓存。'
}
if (-not (Test-Path -LiteralPath $csc)) { throw '需要 Windows x64 的 .NET Framework 4.8。' }
if (-not (Test-Path -LiteralPath "$view/lib/net462/Microsoft.Web.WebView2.WinForms.dll")) {
    $archive = Join-Path $CacheDir 'wv.zip'
    $source = "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$version/microsoft.web.webview2.$version.nupkg"
    Invoke-WebRequest -Uri $source -OutFile $archive
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash -ne '5EA526BBD728ADDA0DA4D31219267E96460494A427E4894C4E09D9F320F4B9AA') {
        throw 'WebView2 SDK 校验失败。'
    }
    Expand-Archive -LiteralPath $archive -DestinationPath $view -Force
}
Push-Location -LiteralPath $root
try {
    $null = [IO.Directory]::CreateDirectory("$target/ui")
    & "$root/scripts/Build-Engine.ps1" -CacheDir $CacheDir
    # 编辑器与语法支持全部打包到本地，安装包运行时无需 Node 或网络。@author liy
    if (-not (Test-Path -LiteralPath "$root/editor/node_modules/esbuild/package.json") -or
        -not (Test-Path -LiteralPath "$root/editor/node_modules/@resvg/resvg-js/package.json")) {
        & npm.cmd ci --prefix "$root/editor" --ignore-scripts --no-audit --no-fund
        if ($LASTEXITCODE) { throw '合并编辑器依赖安装失败。' }
    }
    & moon build --target js --release
    if ($LASTEXITCODE) { throw 'MoonBit 界面和合并引擎编译失败。' }
    & node "$root/editor/build.mjs"
    if ($LASTEXITCODE) { throw '合并编辑器打包失败。' }
    $native = (Get-ChildItem -LiteralPath "$root/native" -Filter '*.cs').FullName
    $common = @('/nologo','/utf8output','/codepage:65001','/platform:x64','/optimize+','/r:System.dll','/r:System.Core.dll',
        '/r:System.Drawing.dll','/r:System.Windows.Forms.dll','/r:System.Web.Extensions.dll')
    if ($Check) {
        & node --test "$root/editor/model.test.mjs"
        if ($LASTEXITCODE) { throw '编辑器状态测试失败。' }
        & moon check --target js
        if ($LASTEXITCODE) { throw 'MoonBit 检查失败。' }
        & moon test --target js
        if ($LASTEXITCODE) { throw 'MoonBit 测试失败。' }
        $testSrc = $native | Where-Object { [IO.Path]::GetFileName($_) -notin @('Desktop.cs','Picker.cs') }
        & $csc @common /define:TEST /target:exe "/out:$CacheDir/test.exe" @testSrc (Join-Path $root "tests/RepositoryTests.cs")
        if ($LASTEXITCODE) { throw 'Git 集成测试编译失败。' }
        & "$CacheDir/test.exe"
        if ($LASTEXITCODE) { throw 'Git 集成测试失败。' }
        & $csc @common /define:TEST /target:exe "/out:$CacheDir/sync-test.exe" @testSrc (Join-Path $root "tests/SyncTests.cs") (Join-Path $root "tests/ConflictTests.cs")
        if ($LASTEXITCODE) { throw '分支同步测试编译失败。' }
        & "$CacheDir/sync-test.exe"
        if ($LASTEXITCODE) { throw '分支同步测试失败。' }
        & $csc @common /define:TEST /target:exe "/out:$CacheDir/workbench-test.exe" @testSrc (Join-Path $root "tests/WorkbenchTests.cs")
        if ($LASTEXITCODE) { throw '工作台测试编译失败。' }
        & "$CacheDir/workbench-test.exe"
        if ($LASTEXITCODE) { throw '工作台测试失败。' }
    }
    $icon = Join-Path $root 'editor/dist/DiffPine.ico'
    $dlls = @("$view/lib/net462/Microsoft.Web.WebView2.Core.dll","$view/lib/net462/Microsoft.Web.WebView2.WinForms.dll")
    $desktopOptions = @('/target:winexe',"/out:$target/DiffPine.exe","/win32icon:$icon","/win32manifest:$root/native/app.manifest")
    foreach ($dll in $dlls) { $desktopOptions += "/r:$dll" }
    if ($GuiTest) { $desktopOptions += '/define:GUI_TEST;TEST'; $desktopOptions += (Join-Path $root "tests/GuiSmoke.cs") }
    if ($Portable) { $desktopOptions += '/define:PORTABLE' }
    if ($Desktop) { $desktopOptions += '/define:DESKTOP_TRIAL' }
    & $csc @common @desktopOptions @native
    if ($LASTEXITCODE) { throw 'Windows 桌面程序编译失败。' }
    $compiler = "$CacheDir/zig-x86_64-windows-0.14.1"
    Copy-Item -LiteralPath "$compiler/LICENSE" -Destination "$target/Zig-LICENSE.txt" -Force
    Copy-Item -LiteralPath "$root/LICENSE","$root/THIRD_PARTY.md" -Destination $target -Force
    Copy-Item -LiteralPath "$compiler/lib/libc/mingw/COPYING" -Destination "$target/MinGW-LICENSE.txt" -Force
    Copy-Item -LiteralPath "$CacheDir/DiffPineCore.dll" -Destination $target -Force
    Copy-Item -LiteralPath $dlls -Destination $target -Force
    Copy-Item -LiteralPath "$view/runtimes/win-x64/native/WebView2Loader.dll" -Destination $target -Force
    Copy-Item -LiteralPath "$view/LICENSE.txt" -Destination "$target/WebView2-LICENSE.txt" -Force
    Copy-Item -LiteralPath "$view/NOTICE.txt" -Destination "$target/WebView2-NOTICE.txt" -Force
    $moonHome = if ($env:MOON_HOME) { $env:MOON_HOME } else { Join-Path $HOME '.moon' }
    if (Test-Path -LiteralPath "$moonHome/lib/core/LICENSE") {
        Copy-Item -LiteralPath "$moonHome/lib/core/LICENSE" -Destination "$target/MoonBit-Core-LICENSE.txt" -Force
    }
    Copy-Item -LiteralPath "$root/_build/js/release/build/app/app.js" -Destination "$target/ui/app.js" -Force
    Copy-Item -LiteralPath "$root/editor/dist/merge.js" -Destination "$target/ui/merge.js" -Force
    Copy-Item -LiteralPath "$root/editor/dist/Editor-LICENSES.txt" -Destination $target -Force
    Copy-Item -LiteralPath "$root/_build/js/release/build/webview/webview.js" -Destination "$target/ui/bridge.js" -Force
    foreach ($file in @('index.html','diffpine.svg','style.css','dialogs.css','diff.css','sync.css','mac.css','merge.css','tide.css','surfaces.css','workspace.css')) {
        Copy-Item -LiteralPath "$root/ui/$file" -Destination "$target/ui/$file" -Force
    }
    Write-Output "Built $target/DiffPine.exe"
    if ($Portable) {
        Copy-Item -LiteralPath "$root/docs/快速上手.md" -Destination $target
        & "$root/scripts/Pack-Portable.ps1" -CacheDir $CacheDir -AppDir $target -Trial:$Desktop
    }
    if ($Desktop) {
        # 验证本次生成的单文件，再在实际桌面目录内原子替换，构建或测试失败时保留旧版。
        $trial = Join-Path (Split-Path -Parent $target) 'portable.exe'
        $expected = (Get-FileHash -LiteralPath $trial).Hash
        & "$root/scripts/Test-Portable.ps1" -Executable $trial -CacheDir $CacheDir -Flows:$Check
        $directory = [Environment]::GetFolderPath('DesktopDirectory')
        if (-not [IO.Directory]::Exists($directory)) { throw '未找到当前用户的桌面。' }
        $destination = Join-Path $directory 'DiffPine.exe'
        $staging = Join-Path $directory ('DiffPine.' + [Guid]::NewGuid().ToString('N') + '.tmp')
        try {
            [IO.File]::Copy($trial, $staging)
            if ((Get-FileHash -LiteralPath $staging).Hash -ne $expected) { throw '桌面试用版复制校验失败。' }
            [IO.File]::Move($staging, $destination, $true)
        } finally {
            if ([IO.File]::Exists($staging)) { [IO.File]::Delete($staging) }
        }
        if ((Get-FileHash -LiteralPath $destination).Hash -ne $expected) { throw '桌面试用版最终校验失败。' }
        Write-Output "PASS 桌面试用版 $destination SHA256 $expected"
    }
    if ($Zip) {
        $guide = "$root/docs/快速上手.md"
        if (Test-Path -LiteralPath $guide) { Copy-Item -LiteralPath $guide -Destination "$target/快速上手.md" -Force }
        $zipPath = Join-Path $root 'release/DiffPine-1.2.2-win-x64.zip'
        Compress-Archive -LiteralPath $target -DestinationPath $zipPath -Force
        Get-FileHash -LiteralPath $zipPath -Algorithm SHA256 | Format-List Hash, Path
    }
} finally { Pop-Location }
