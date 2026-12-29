# 只解包到指定的新缓存内，不更改用户级 PATH、全局 Git 或已安装的 SDK。@author liy
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CacheDir, [string]$Archives)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$cachePath=[IO.Path]::GetFullPath($CacheDir)
$moonDir=Join-Path $cachePath 'moon'
if (Test-Path -LiteralPath $moonDir) { throw '请指定未安装 MoonBit 的新缓存。' }
$null=[IO.Directory]::CreateDirectory($moonDir)
$version='1.0.0-rc3%2B59b6157b9'
function Expand-DiffPineTool([string]$Name,[string]$Uri,[string]$Digest,[string]$Destination) {
    $archive=Join-Path $cachePath $Name
    if ($Archives) { $archive=Join-Path $Archives $Name }
    else { Invoke-WebRequest -Uri $Uri -OutFile $archive }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $Digest) { throw "SDK 校验失败 $Name" }
    $null=[IO.Directory]::CreateDirectory($Destination)
    & tar.exe -xf $archive -C $Destination
    if ($LASTEXITCODE) { throw "解压失败 $Name" }
}
Expand-DiffPineTool 'moonbit.zip' "https://cli.moonbitlang.com/binaries/$version/moonbit-windows-x86_64.zip" '185E2D51D0E8F64FBD08B78927F5F3EF10C88B7207ADCB3771ECD3222EDAE1B2' $moonDir
Expand-DiffPineTool 'core.zip' "https://cli.moonbitlang.com/cores/core-$version.zip" 'C296C4CC51AD9F683C655687C7675AF5AEE628D781F499FE08B64330D9DC01FF' "$moonDir/lib"
$env:MOON_HOME=$moonDir
$env:PATH="$moonDir/bin;"+$env:PATH
Push-Location -LiteralPath "$moonDir/lib/core"
try {
    & moon bundle --warn-list -a --all
    if ($LASTEXITCODE) { throw 'core 构建失败' }
    & moon bundle --warn-list -a --target wasm-gc --quiet
    if ($LASTEXITCODE) { throw 'Wasm-GC core 构建失败' }
} finally { Pop-Location }
$tests=Join-Path $cachePath 'tests-js'
$null=[IO.Directory]::CreateDirectory($tests)
Copy-Item -LiteralPath "$PSScriptRoot/../tests/dom/package.json","$PSScriptRoot/../tests/dom/package-lock.json" -Destination $tests
& npm.cmd ci --prefix $tests --ignore-scripts --no-fund --no-audit
if ($LASTEXITCODE) { throw '测试依赖安装失败' }
