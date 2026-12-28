# 与 0.3.0 的统计口径一致，同时报告扣除空行、整行注释、转计 JS 绑定后的结果。@author liy
[CmdletBinding()]
param([double]$Minimum = 0)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$names = [ordered]@{ '.mbt' = 'MoonBit'; '.cs' = 'C#'; '.c' = 'C'; '.js' = 'JavaScript' }
$counts = @{}
foreach ($name in $names.Values) {
    $counts[$name] = [pscustomobject]@{ Language=$name; Files=0; Lines=0; Code=0; Bytes=0 }
}
$ffi = 0
# 仅读取自有运行时代码。生成目录、依赖、示例、文档、HTML/CSS、工具脚本和测试不参与。
foreach ($dir in 'app','gitcore','shortcuts','engine','merger','webview','dom','native','editor','ui') {
    $path = Join-Path $root $dir
    if (-not (Test-Path -LiteralPath $path)) { continue }
    foreach ($file in (Get-ChildItem -LiteralPath $path -File)) {
        if (-not $names.Contains($file.Extension) -or $file.Name -match '(?:_wbtest|_test|\.test)\.') { continue }
        $stat = $counts[$names[$file.Extension]]
        $stat.Files++
        $stat.Bytes += $file.Length
        foreach ($line in [IO.File]::ReadAllLines($file.FullName, [Text.UTF8Encoding]::new($false,$true))) {
            $stat.Lines++
            if ($line -match '^\s*($|//|/\*|\*)') { continue }
            if ($file.Extension -eq '.mbt' -and $line -match '^\s*#\|') {
                $counts.JavaScript.Code++
                $ffi++
            } else {
                $stat.Code++
            }
        }
    }
}
$all = ($counts.Values | Measure-Object Lines -Sum).Sum
$source = ($counts.Values | Measure-Object Code -Sum).Sum
$ratio = 100.0 * $counts.MoonBit.Lines / $all
$ratioCode = 100.0 * $counts.MoonBit.Code / $source
$names.Values | ForEach-Object { $counts[$_] } | Format-Table -AutoSize
"MoonBit / runtime lines = {0}/{1} ({2:N2}%)" -f $counts.MoonBit.Lines,$all,$ratio
"MoonBit / code lines = {0}/{1} ({2:N2}%) after counting {3} embedded JS lines as JavaScript" -f $counts.MoonBit.Code,$source,$ratioCode,$ffi
if ($Minimum -gt 0 -and ($ratio -lt $Minimum -or $ratioCode -lt $Minimum)) {
    throw "MoonBit 源码占比低于设定目标 $Minimum%。"
}
