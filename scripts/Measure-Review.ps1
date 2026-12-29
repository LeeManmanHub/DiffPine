# 在独立进程测量真实仓库和纯库，避免复用上一轮进程内的缓存。@author liy
[CmdletBinding()]
param([ValidateRange(1,15)][int]$Runs=3, [string]$CacheDir=(Join-Path $env:LOCALAPPDATA 'DiffPine-build'), [switch]$UseBuiltEngine)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
foreach ($name in @('GIT_DIR','GIT_WORK_TREE','GIT_INDEX_FILE','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES')) {
    if ([Environment]::GetEnvironmentVariable($name)) { throw "请先检查环境变量 $name" }
}
$dir=Join-Path $root ("artifacts/bench-"+[guid]::NewGuid().ToString('N').Substring(0,8))
$null=[IO.Directory]::CreateDirectory($dir)
$src=(Get-ChildItem -LiteralPath "$root/native" -Filter '*.cs' | Where-Object {$_.Name -notin @('Desktop.cs','Picker.cs')}).FullName
$compiler="$env:WINDIR/Microsoft.NET/Framework64/v4.0.30319/csc.exe"
Push-Location $root
try {
    if (!$UseBuiltEngine) { & ./scripts/Build-Engine.ps1 -CacheDir $CacheDir }
    Copy-Item -LiteralPath "$CacheDir/DiffPineCore.dll" -Destination $dir
    & $compiler /nologo /utf8output /codepage:65001 /platform:x64 /optimize+ /define:TEST /target:exe /r:System.Web.Extensions.dll "/out:$dir/bench.exe" @src (Join-Path $root 'tests/ReviewBench.cs')
    if ($LASTEXITCODE) { throw '测试宿主编译失败' }
    & moon build bench --target js --release
    if ($LASTEXITCODE) { throw '库基准编译失败' }
    $rows=@()
    for ($i=1;$i -le $Runs;$i++) {
        $logic=& node ./_build/js/release/build/bench/bench.js
        if ($LASTEXITCODE) { throw '增量审阅或分类失败' }
        $native=& "$dir/bench.exe"
        if ($LASTEXITCODE) { throw '样例验证失败' }
        $rows+=[ordered]@{ run=$i; core=($logic|ConvertFrom-Json); host=($native|ConvertFrom-Json) }
        $text=[ordered]@{ git=(git --version); moon=(moon version); node=(node -v); rows=$rows }|ConvertTo-Json -Depth 8
        [IO.File]::WriteAllText("$dir/results.json",$text+[Environment]::NewLine,[Text.UTF8Encoding]::new($false))
        Write-Output "PASS $i $native $logic"
    }
    Write-Output "$dir/results.json"
} finally { Pop-Location }
