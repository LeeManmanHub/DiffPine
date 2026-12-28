# 构造两份真实冲突和一份干净合入的文件。仅创建新目录，演练远端始终在 .git 内。@author liy
[CmdletBinding()]
param([string]$Destination, [switch]$StartMerge)
$ErrorActionPreference = 'Stop'
if (-not $Destination) { $Destination = Join-Path $PSScriptRoot '../release/合并冲突试用' }
$Destination = [IO.Path]::GetFullPath($Destination)
if (Test-Path -LiteralPath $Destination) { throw "样例目录已存在，未修改 $Destination" }
foreach ($key in @('GIT_DIR','GIT_WORK_TREE','GIT_INDEX_FILE','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY')) {
    if ([Environment]::GetEnvironmentVariable($key)) { throw "请先取消 $key 再创建演练仓库。" }
}
$null = [IO.Directory]::CreateDirectory($Destination)
$utf8 = [Text.UTF8Encoding]::new($false)
$gitExe = (Get-Command -Name git.exe -ErrorAction Stop).Source
$branch = 'feature/order-review'
$frontend = 'app/src/orders/summary.ts'
$service = 'service/orders/OrderService.java'
$base = @'
/** 订单摘要与发货提醒。@author liy */
type Order = { id: string; total: number }

const currency = "CNY"
const maxRows = 20

// 生成列表首行
export function title(order: Order) {
  const prefix = "订单"
  return prefix + " " + order.id
}

// 保持金额格式统一
export function amount(order: Order) {
  const price = order.total.toFixed(2)
  return price + " " + currency
}

export function summary(rows: Order[]) {
  const visible = rows.slice(0, maxRows)
  const caption = "待审核"
  return caption + " · " + visible.length
}

export function publish(order: Order) {
  const note = title(order)
  console.log(note)
  return note
}
'@
$java = @'
// 演练订单服务。@author liy
class OrderService {
    int maxRows() {
        return 20;
    }

    String nextStatus() {
        return "待处理";
    }
}
'@

function Invoke-ZhiLanConflictGit {
    & $gitExe -C $Destination -c commit.gpgSign=false -c core.hooksPath=NUL @args
    if ($LASTEXITCODE) { throw '演练仓库准备失败。' }
}

function Write-ZhiLanConflictFile([string]$Name,[string]$Content) {
    $file = Join-Path $Destination $Name
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
    [IO.File]::WriteAllText($file, $Content.Replace([Environment]::NewLine, [string][char]10) + [char]10, $utf8)
}

$previousProtocol = $env:GIT_ALLOW_PROTOCOL
try {
    $env:GIT_ALLOW_PROTOCOL = 'file'
    Invoke-ZhiLanConflictGit init -q -b $branch
    Invoke-ZhiLanConflictGit config --local user.name 'liy'
    Invoke-ZhiLanConflictGit config --local user.email 'sample@example.invalid'
    Invoke-ZhiLanConflictGit config --local core.autocrlf false
    Invoke-ZhiLanConflictGit config --local commit.gpgsign false
    Invoke-ZhiLanConflictGit config --local merge.conflictstyle merge
    Write-ZhiLanConflictFile $frontend $base
    Write-ZhiLanConflictFile $service $java
    Invoke-ZhiLanConflictGit add -- $frontend $service
    Invoke-ZhiLanConflictGit commit -q -m 'feat(订单): 增加订单摘要'
    $remote = '.git/演练远端.git'
    Invoke-ZhiLanConflictGit init --quiet --bare -b $branch $remote
    Invoke-ZhiLanConflictGit remote add origin $remote
    Invoke-ZhiLanConflictGit switch --detach --quiet HEAD
    $theirs = $base.Replace('maxRows = 20','maxRows = 50').Replace('"订单"','"出库单"').Replace('"待审核"','"准备发货"').Replace('console.log(note)','console.info(note)')
    Write-ZhiLanConflictFile $frontend $theirs
    Write-ZhiLanConflictFile $service ($java.Replace('return 20;', 'return 50;').Replace('待处理','待出库'))
    Write-ZhiLanConflictFile 'docs/协作说明.md' '# 合并演练｜此文件来自演练远端，已自动合入。请在提交前检查所有暂存文件。'
    Invoke-ZhiLanConflictGit add -- $frontend $service 'docs/协作说明.md'
    Invoke-ZhiLanConflictGit commit -q -m 'feat(订单): 增加出库单和发货提醒'
    Invoke-ZhiLanConflictGit push --quiet --no-follow-tags origin "HEAD:refs/heads/$branch"
    Invoke-ZhiLanConflictGit switch --quiet $branch
    Invoke-ZhiLanConflictGit branch "--set-upstream-to=origin/$branch" $branch | Out-Null
    $ours = $base.Replace('const maxRows = 20','export const maxRows = 20').Replace('"订单"','"销售单"').Replace('"待审核"','"等待复核"').Replace('toFixed(2)','toFixed(3)')
    Write-ZhiLanConflictFile $frontend $ours
    Write-ZhiLanConflictFile $service ($java.Replace('return 20;', 'return 30;').Replace('待处理','待复核'))
    Invoke-ZhiLanConflictGit add -- $frontend $service
    Invoke-ZhiLanConflictGit commit -q -m 'feat(订单): 改进销售单复核与金额精度'
    if ($StartMerge) {
        & $gitExe -C $Destination -c core.hooksPath=NUL merge --no-edit --no-ff --no-commit -m 'feat(订单): 合并销售复核与出库提醒' "origin/$branch" | Out-Null
        if ($LASTEXITCODE -ne 1) { throw '未能产生预期的演练冲突。' }
        $unmerged = @(Invoke-ZhiLanConflictGit diff --name-only --diff-filter=U)
        if ($unmerged.Count -ne 2) { throw '预期 2 个冲突文件。' }
    }
    Write-Output $Destination
} finally { $env:GIT_ALLOW_PROTOCOL = $previousProtocol }
