# 只在新的隔离目录内组装模块、测试归档。无发布、登录或远端写入。@author liy
[CmdletBinding()]
param([string]$Destination)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (!$Destination) { $Destination = Join-Path $root ('artifacts/core-' + [guid]::NewGuid().ToString('N').Substring(0,8)) }
$path = [IO.Path]::GetFullPath($Destination)
if (Test-Path -LiteralPath $path) { throw '请指定一个不存在的新目录。' }
$utf = [Text.UTF8Encoding]::new($false)
# moon package 遵循父仓库的忽略规则，不能把待打包源码放在被忽略的 artifacts 内。
$stage = Join-Path ([IO.Path]::GetTempPath()) ('DiffPine-Core-' + [guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($path)
foreach ($folder in @('gitcore','examples/review')) {
    $null = [IO.Directory]::CreateDirectory("$stage/$folder")
    Get-ChildItem -LiteralPath "$root/$folder" -File | Where-Object { $_.Extension -eq '.mbt' -or $_.Name -eq 'moon.pkg' } |
        Copy-Item -Destination "$stage/$folder"
}
Copy-Item -LiteralPath "$root/LICENSE","$root/gitcore/README.md" -Destination $stage
$example = "$stage/examples/review/moon.pkg"
[IO.File]::WriteAllText($example,[IO.File]::ReadAllText($example).Replace('liy/diffpine/gitcore','liy/diffpine-review/gitcore'),$utf)
$manifest = [IO.File]::ReadAllText("$root/moon.mod").Replace('"liy/diffpine"','"liy/diffpine-review"')
[IO.File]::WriteAllText("$stage/moon.mod",$manifest,$utf)
Push-Location $stage
try {
    & moon package --list
    if ($LASTEXITCODE) { throw '本地模块打包失败' }
    $archives = @(Get-ChildItem -LiteralPath "$stage/_build" -File -Recurse -Filter '*.zip')
    if ($archives.Count -ne 1) { throw '未找到唯一的模块压缩包' }
    $zip = Join-Path $path $archives[0].Name
    Copy-Item -LiteralPath $archives[0].FullName -Destination $zip
    Expand-Archive -LiteralPath $zip -DestinationPath "$path/verify"
    Set-Location -LiteralPath "$path/verify"
    foreach ($required in @('LICENSE','README.md','moon.mod','gitcore/review_test.mbt','examples/review/main.mbt')) {
        if (!(Test-Path -LiteralPath $required)) { throw "归档缺失 $required" }
    }
    & moon check --target native
    if ($LASTEXITCODE) { throw '原生目标检查失败' }
    foreach ($target in @('js','wasm-gc')) {
        & moon test --target $target
        if ($LASTEXITCODE) { throw "$target 单元测试失败" }
        $out = & moon run examples/review --target $target
        if ($LASTEXITCODE -or 'files=2 reviewed=1 artifacts=1' -notin $out -or 'recheck=[1]' -notin $out) { throw "示例结果不符合预期 $out" }
        Write-Output $out
    }
    Get-FileHash -LiteralPath $zip -Algorithm SHA256
} finally { Pop-Location }
