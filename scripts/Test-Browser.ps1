# 用正式便携包和独立样例生成纯本地只读测试页，不启动应用或控制桌面。@author liy
[CmdletBinding()]
param([switch]$Merge, [switch]$SideBySide)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$case = Join-Path $root ('.qa/browser-' + [Guid]::NewGuid().ToString('N').Substring(0,8))
$null = [IO.Directory]::CreateDirectory($case)
$sample = Join-Path $case 'sample'
if ($Merge) {
    & "$root/scripts/New-ConflictSample.ps1" -Destination $sample -StartMerge | Out-Null
} else {
    & "$root/scripts/New-Sample.ps1" -Destination $sample -WithRemote | Out-Null
}
$native = (Get-ChildItem -LiteralPath "$root/native" -Filter '*.cs' | Where-Object { $_.Name -notin @('Desktop.cs','Picker.cs') }).FullName
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$fixture = Join-Path $case 'fixture.exe'
& $csc /nologo /utf8output /codepage:65001 /platform:x64 /target:exe /r:System.Web.Extensions.dll "/out:$fixture" @native (Join-Path $root 'tests/BrowserFixture.cs')
if ($LASTEXITCODE) { throw '测试宿主编译失败。' }
$release = if ($SideBySide) { "$root/release/0.7.1" } else { "$root/release" }
Expand-Archive -LiteralPath "$root/release/DiffPine-0.7.1-win-x64.zip" -DestinationPath $case
$folder = Join-Path $case 'DiffPine/ui'
foreach ($file in (Get-ChildItem -LiteralPath "$case/DiffPine" -File -Recurse)) {
    $relative = [IO.Path]::GetRelativePath($case,$file.FullName)
    $expected = (Get-FileHash -LiteralPath (Join-Path $release $relative) -Algorithm SHA256).Hash
    if ((Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne $expected) { throw "压缩包校验失败 $relative" }
}
Copy-Item -LiteralPath "$case/DiffPine/DiffPineCore.dll" -Destination $case
& $fixture $sample (Join-Path $folder 'fixture.js')
if ($LASTEXITCODE) { throw '录制只读样例失败。' }
Copy-Item -LiteralPath "$root/tests/browser-host.js" -Destination $folder
$index = Join-Path $folder 'index.html'
$content = [IO.File]::ReadAllText($index).Replace('<script defer src="./bridge.js">','<script defer src="./fixture.js"></script><script defer src="./browser-host.js"></script><script defer src="./bridge.js">')
[IO.File]::WriteAllText($index,$content,[Text.UTF8Encoding]::new($false))
Write-Output ([Uri]::new($index)).AbsoluteUri
