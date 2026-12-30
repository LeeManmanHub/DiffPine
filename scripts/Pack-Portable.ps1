# 从全新构建目录封装 Windows x64 单文件，不读取 Git 用户配置或桌面数据。@author liy
[CmdletBinding()]
param([Parameter(Mandatory)][string]$CacheDir, [Parameter(Mandatory)][string]$AppDir, [switch]$Trial)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path -Parent $PSScriptRoot
$work = Split-Path -Parent $AppDir
$name = 'MinGit-2.56.1.2-64-bit.zip'
$gitZip = Join-Path $CacheDir $name
$digest = 'E9A9CAD9BE796C049D2BF709AADB728D85615011675B8E0C67548BDA66F30D28'
if (-not (Test-Path -LiteralPath $gitZip)) {
    Invoke-WebRequest -Uri "https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.2/$name" -OutFile $gitZip
}
if ((Get-FileHash -LiteralPath $gitZip).Hash -ne $digest) { throw 'MinGit 校验失败。' }

# 针对每个资源生成独立清单，验证时无需再次解压整个 MinGit。
function Write-PortableManifest([string]$Archive, [string]$Destination) {
    $zip = [IO.Compression.ZipFile]::OpenRead($Archive)
    try {
        $lines = foreach ($entry in $zip.Entries) {
            if (-not $entry.Name) { continue }
            $stream = $entry.Open()
            try { (Get-FileHash -InputStream $stream).Hash + ' ' + $entry.FullName.Replace('\','/') }
            finally { $stream.Dispose() }
        }
        [IO.File]::WriteAllText($Destination, ($lines -join "`n"), [Text.UTF8Encoding]::new($false))
    } finally { $zip.Dispose() }
}

$appZip = Join-Path $work 'app.zip'
[IO.Compression.ZipFile]::CreateFromDirectory($AppDir, $appZip)
Write-PortableManifest $appZip "$work/app.sha256"
Write-PortableManifest $gitZip "$work/git.sha256"
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$output = if ($Trial) { Join-Path $work 'portable.exe' } else { Join-Path $root 'release/DiffPine-1.2.2-portable-win-x64.exe' }
$null = [IO.Directory]::CreateDirectory((Split-Path -Parent $output))
$options = @('/nologo','/utf8output','/codepage:65001','/platform:x64','/optimize+','/target:winexe',
    '/define:PORTABLE_LAUNCHER','/r:System.Windows.Forms.dll','/r:System.IO.Compression.dll','/r:System.IO.Compression.FileSystem.dll',
    "/win32icon:$root\editor\dist\DiffPine.ico","/win32manifest:$root\native\app.manifest","/out:$work\portable.exe",
    "/resource:$appZip,app.zip","/resource:$gitZip,git.zip","/resource:$work\app.sha256,app.sha256","/resource:$work\git.sha256,git.sha256")
if ($Trial) { $options += '/define:DESKTOP_TRIAL' }
& $csc @options "$root\native\AssemblyInfo.cs" "$root\native\Git.cs" "$root\native\Portable.cs"
if ($LASTEXITCODE) { throw '单文件启动器编译失败。' }
if (-not $Trial) { Copy-Item -LiteralPath "$work/portable.exe" -Destination $output -Force }
Get-FileHash -LiteralPath $output | Format-List Hash, Path
