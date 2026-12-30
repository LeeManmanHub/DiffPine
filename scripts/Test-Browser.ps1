# 用正式便携包和独立样例生成纯本地只读测试页，不启动应用或控制桌面。@author liy
[CmdletBinding()]
param([switch]$Workbench, [switch]$Merge, [switch]$SideBySide, [switch]$Preview, [switch]$ChangeLists)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$case = Join-Path $root ('.qa/browser-' + [Guid]::NewGuid().ToString('N').Substring(0,8))
$null = [IO.Directory]::CreateDirectory($case)
$sample = Join-Path $case 'sample'
if ($Merge) {
    & "$root/scripts/New-ConflictSample.ps1" -Destination $sample -StartMerge | Out-Null
} else {
    & "$root/scripts/New-Sample.ps1" -Destination $sample -WithRemote -ChangeLists:$ChangeLists | Out-Null
    if ($Workbench) {
        # 在这次新建的临时工作树里制造分叉与合流，保留主样例的改动和暂存区。@author liy
        $side = Join-Path $case 'side'
        function Invoke-DiffPineFixtureGit {
            param([string]$Folder, [string[]]$GitArgs)
            & git.exe -C $Folder -c core.hooksPath=NUL -c commit.gpgSign=false -c protocol.allow=never @GitArgs | Out-Null
            if ($LASTEXITCODE) { throw "创建分支图测试样例失败 $($GitArgs[0])" }
        }
        Invoke-DiffPineFixtureGit $sample @('worktree','add','--quiet','--no-track','-b','docs/order-review','--',$side,'HEAD~1')
        $note = Join-Path $side 'docs/订单复核.md'
        [IO.File]::WriteAllText($note,"核对订单筛选条件。`n",[Text.UTF8Encoding]::new($false))
        Invoke-DiffPineFixtureGit $side @('add','--','docs/订单复核.md')
        Invoke-DiffPineFixtureGit $side @('commit','-m','docs(订单): 新建复核清单')
        [IO.File]::AppendAllText($note,"记录下单时间范围。`n",[Text.UTF8Encoding]::new($false))
        Invoke-DiffPineFixtureGit $side @('commit','-am','docs(订单): 补充时间范围')
        Invoke-DiffPineFixtureGit $side @('merge','--no-ff','--no-edit','-m','merge(协作): 合并团队提交流程','origin/main')
        [IO.File]::AppendAllText($note,"补充交付前自查。`n",[Text.UTF8Encoding]::new($false))
        # 只为新增工具的浏览器回放准备未跟踪的图片和超大差异。
        [IO.File]::WriteAllBytes("$sample/docs/像素.png",[Convert]::FromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="))
        [IO.File]::WriteAllText("$sample/docs/分页.txt",("长文本分段阅读`n" * 25000),[Text.UTF8Encoding]::new($false))
    }
}
$native = (Get-ChildItem -LiteralPath "$root/native" -Filter '*.cs' | Where-Object { $_.Name -notin @('Desktop.cs','Picker.cs') }).FullName
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$fixture = Join-Path $case 'fixture.exe'
& $csc /nologo /utf8output /codepage:65001 /platform:x64 /define:TEST /target:exe /r:System.Web.Extensions.dll "/out:$fixture" @native (Join-Path $root 'tests/BrowserFixture.cs')
if ($LASTEXITCODE) { throw '测试宿主编译失败。' }
$release = if ($Preview) { "$root/.qa/preview" } elseif ($SideBySide) { "$root/release/1.2.2" } else { "$root/release" }
if ($Preview) {
    Copy-Item -LiteralPath "$release/DiffPine" -Destination $case -Recurse
} else {
    Expand-Archive -LiteralPath "$root/release/DiffPine-1.2.2-win-x64.zip" -DestinationPath $case
}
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
