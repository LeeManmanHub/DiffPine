# 只编译 MoonBit 核心计算需要的运行时部分，不依赖系统安装 MSVC。@author liy
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CacheDir)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$homeDir = if ($env:MOON_HOME) { $env:MOON_HOME } else { Join-Path $HOME '.moon' }
$zig = "$CacheDir/zig-x86_64-windows-0.14.1/zig.exe"
if (-not (Test-Path -LiteralPath $zig)) {
    $archive = "$CacheDir/zig0141.zip"
    Invoke-WebRequest 'https://ziglang.org/download/0.14.1/zig-x86_64-windows-0.14.1.zip' -OutFile $archive
    if ((Get-FileHash -LiteralPath $archive).Hash -ne '554f5378228923ffd558eac35e21af020c73789d87afeabf4bfd16f2e6feed2c') {
        throw 'Zig 编译器校验失败。'
    }
    & tar.exe -xf $archive -C $CacheDir
    if ($LASTEXITCODE) { throw '无法解压编译器。' }
}
$oldCache = $env:ZIG_GLOBAL_CACHE_DIR
$env:ZIG_GLOBAL_CACHE_DIR = "$CacheDir/zig-global"
Push-Location "$PSScriptRoot/.."
try {
    & moon build engine --target native --release
    if ($LASTEXITCODE) { throw 'MoonBit 原生引擎编译失败。' }
    $out = "$PWD/_build/native/release/build"
    # 直接使用本次构建的包清单，兼容 SDK 预编译标准库和项目内编译两种布局。@author liy
    $manifest = Get-Content -LiteralPath "$out/all_pkgs.json" -Encoding utf8 -Raw | ConvertFrom-Json
    $cores = @(foreach ($pkg in $manifest.packages) {
        if ($pkg.root -eq 'moonbitlang/core') {
            $objectPath = [IO.Path]::ChangeExtension($pkg.artifact, '.core')
            if (-not (Test-Path -LiteralPath $objectPath -PathType Leaf)) { throw "缺少标准库目标文件 $objectPath" }
            $objectPath
        }
    })
    if ($cores.Count -eq 0) { throw '构建清单中没有 MoonBit 标准库。' }
    # 独立链接静态算法包，DLL 只在本机调用，无需运行时安装 SDK。
    & moonc link-core @cores "$out/gitcore/gitcore.core" "$out/engine/engine.core" -main liy/diffpine/engine -target native -o "$out/engine.c" -exported_functions dispatch:engine_dispatch
    if ($LASTEXITCODE) { throw 'MoonBit 原生链接失败。' }
    $rt = "$homeDir/lib/runtime"
    & $zig cc -O2 -shared -fwrapv -fno-strict-aliasing -ffp-contract=off -DMOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_SYSTEM "-I$homeDir/include" "$out/engine.c" native/Engine.c "$rt/runtime.c" "$rt/env.c" "$rt/utf.c" "$rt/backtrace.c" -o "$CacheDir/DiffPineCore.dll"
    if ($LASTEXITCODE) { throw '生成 DiffPineCore.dll 失败。' }
} finally {
    Pop-Location
    $env:ZIG_GLOBAL_CACHE_DIR = $oldCache
}
