# 创建一个供本机演练的独立 Git 仓库。只操作新目录，禁止覆盖已有项目。@author liy
[CmdletBinding()]
param([string]$Destination, [switch]$WithRemote, [switch]$ChangeLists)
if (-not $Destination) {
    $name = if ($WithRemote) { '分支同步试用' } else { 'DiffPine 试用项目' }
    $Destination = Join-Path $PSScriptRoot "../release/$name"
}
$ErrorActionPreference = 'Stop'
$Destination = [IO.Path]::GetFullPath($Destination)
if (Test-Path -LiteralPath $Destination) { throw "示例目录已存在，未修改 $Destination" }
foreach ($key in @('GIT_DIR','GIT_WORK_TREE','GIT_INDEX_FILE','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY')) {
    if ([Environment]::GetEnvironmentVariable($key)) { throw "请在未设置 $key 的终端中新建示例。" }
}
$null = [IO.Directory]::CreateDirectory($Destination)
$utf8 = [Text.UTF8Encoding]::new($false)
$gitExe = (Get-Command -Name git.exe -ErrorAction Stop).Source

function Invoke-DiffPineSampleGit {
    & $gitExe -C $Destination -c commit.gpgSign=false -c core.hooksPath=NUL @args
    if ($LASTEXITCODE) { throw '构建示例失败。' }
}

function Write-DiffPineSampleFile {
    param([string]$Name, [string]$Text)
    $file = Join-Path $Destination $Name
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
    [IO.File]::WriteAllText($file, $Text.Replace([Environment]::NewLine, [string][char]10), $utf8)
}

Invoke-DiffPineSampleGit init -b feature/order-filter
Invoke-DiffPineSampleGit config --local user.name 'liy'
Invoke-DiffPineSampleGit config --local user.email 'sample@example.invalid'
Invoke-DiffPineSampleGit config --local core.autocrlf false
$orders = 'web/src/views/orders/index.vue'
$users = 'web/src/views/users/index.vue'
$list = @'
<!-- 订单列表演练文件。@author liy -->
<script setup>
import { ref } from 'vue'
import { loadOrders } from '../../api/orders'

const pageSize = ref(10)
const keyword = ref('')
const loading = ref(false)
const rows = ref([])

// 刷新当前订单。
async function refresh() {
  loading.value = true
  try {
    rows.value = await loadOrders({ pageSize: pageSize.value })
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <button @click="refresh">刷新</button>
  <OrderTable :rows="rows" :loading="loading" />
</template>
'@
Write-DiffPineSampleFile $orders ($list + [Environment]::NewLine)
Write-DiffPineSampleFile $users ("<!-- 客户列表。@author liy -->" + [Environment]::NewLine + '<template><h1>客户管理</h1></template>' + [Environment]::NewLine)
Write-DiffPineSampleFile 'web/src/api/orders.js' ("// 样例接口。@author liy" + [Environment]::NewLine + 'export async function loadOrders() { return [] }' + [Environment]::NewLine)
Write-DiffPineSampleFile 'service/model/Order.java' ("// 示例模型。@author liy" + [Environment]::NewLine + 'class Order { int total; }' + [Environment]::NewLine)
$about = if ($WithRemote) {
    "本仓库只连接 .git 里的本地演练远端。先推送 feature/order-filter，再切到 main 拉取协作说明。"
} else {
    "这里的所有内容都是虚构的，仅用来练习 Git 审阅，没有配置远程仓库。"
}
Write-DiffPineSampleFile 'README.md' ("# DiffPine 试用项目" + [Environment]::NewLine + $about + [Environment]::NewLine)
Invoke-DiffPineSampleGit add -- $orders $users 'web/src/api/orders.js' 'service/model/Order.java' 'README.md'
if ($ChangeLists) {
    # 构造已跟踪的 IDE 模块配置，区分未跟踪产物、部分暂存和相似扩展名。@author liy
    $modules = @('api/api.iml','base/base.iml','orders/orders.IML','web/web.iml')
    foreach ($item in $modules) { Write-DiffPineSampleFile $item '<module version="4"/>' }
    Invoke-DiffPineSampleGit add -- @modules
}
Invoke-DiffPineSampleGit commit -m 'feat(订单): 创建订单和客户列表'
Write-DiffPineSampleFile 'docs/使用说明.md' ("# 订单列表" + [Environment]::NewLine + "默认每页显示 10 条记录。" + [Environment]::NewLine)
Invoke-DiffPineSampleGit add -- 'docs/使用说明.md'
Invoke-DiffPineSampleGit commit -m 'docs(订单): 补充订单分页说明'
Write-DiffPineSampleFile 'web/src/styles/table.css' ("/* 表格示例。@author liy */" + [Environment]::NewLine + '.order-table { padding: 12px; }' + [Environment]::NewLine)
Invoke-DiffPineSampleGit add -- 'web/src/styles/table.css'
Invoke-DiffPineSampleGit commit -m 'style(订单): 增加表格内边距'
# 构造一个领先分支、一个落后分支和一个仅远端存在的分支。远端随示例一起移动。
if ($WithRemote) {
    $previousProtocol = $env:GIT_ALLOW_PROTOCOL
    try {
        $env:GIT_ALLOW_PROTOCOL = 'file'
        $remote = '.git/演练远端.git'
        Invoke-DiffPineSampleGit init --bare -b main $remote
        Invoke-DiffPineSampleGit remote add origin $remote
        Invoke-DiffPineSampleGit branch main HEAD
        Invoke-DiffPineSampleGit branch 'feature/订单搜索' HEAD
        Invoke-DiffPineSampleGit switch --detach --quiet HEAD
        Write-DiffPineSampleFile 'docs/协作.md' ("# 同步成功" + [Environment]::NewLine + "这是模拟同事在 main 上添加的文件。" + [Environment]::NewLine)
        Invoke-DiffPineSampleGit add -- 'docs/协作.md'
        Invoke-DiffPineSampleGit commit -m 'docs(协作): 补充团队提交流程'
        Invoke-DiffPineSampleGit push --quiet --no-follow-tags origin 'HEAD:refs/heads/main' 'HEAD~2:refs/heads/feature/order-filter' 'HEAD~1:refs/heads/team/mobile'
        Invoke-DiffPineSampleGit switch --quiet feature/order-filter
        Invoke-DiffPineSampleGit branch --set-upstream-to=origin/feature/order-filter feature/order-filter
        Invoke-DiffPineSampleGit branch --set-upstream-to=origin/main main
    } finally { $env:GIT_ALLOW_PROTOCOL = $previousProtocol }
}
Invoke-DiffPineSampleGit mv -- 'service/model/Order.java' 'service/model/OrderSummary.java'
if ($ChangeLists) {
    foreach ($item in $modules) { Write-DiffPineSampleFile $item '<module version="5"/>' }
    Invoke-DiffPineSampleGit add -- 'base/base.iml'
    Write-DiffPineSampleFile 'base/base.iml' '<module version="6"/>'
    Write-DiffPineSampleFile 'api/api.iml.example' 'example'
    Write-DiffPineSampleFile 'out/local.iml' '<module/>'
}
Write-DiffPineSampleFile $users ("<!-- 客户列表。@author liy -->" + [Environment]::NewLine + '<template><h1>客户与订单</h1></template>' + [Environment]::NewLine)
Invoke-DiffPineSampleGit add -- $users
Write-DiffPineSampleFile $users ("<!-- 客户列表。@author liy -->" + [Environment]::NewLine + '<template><h1>客户与最近订单</h1></template>' + [Environment]::NewLine)
$edited = $list.Replace('ref(10)', 'ref(25)').Replace('const loading', "const status = ref('open')" + [Environment]::NewLine + 'const loading').Replace('pageSize: pageSize.value', 'pageSize: pageSize.value, status: status.value').Replace('<button @click="refresh">刷新</button>', '<button @click="refresh">查询订单</button>')
Write-DiffPineSampleFile $orders ($edited + [Environment]::NewLine)
Write-DiffPineSampleFile 'web/src/styles/table.css' ("/* 表格示例。@author liy */" + [Environment]::NewLine + '.order-table { padding: 18px; }' + [Environment]::NewLine)
Write-DiffPineSampleFile 'docs/使用说明.md' ("# 订单列表" + [Environment]::NewLine + "默认每页显示 25 条记录，支持按状态筛选。" + [Environment]::NewLine)
Write-DiffPineSampleFile 'docs/审阅清单.md' ("# 试用顺序" + [Environment]::NewLine + "1. 在目录树里比较两个 index.vue。" + [Environment]::NewLine + "2. 暂存订单页中的一个区块，检查提交预览。" + [Environment]::NewLine + "3. 丢弃一个未暂存改动，再从恢复记录找回。" + [Environment]::NewLine)
Invoke-DiffPineSampleGit status --short
Write-Output "Sample: $Destination"
