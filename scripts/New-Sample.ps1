# 创建一个供本机演练的独立 Git 仓库。只操作新目录，禁止覆盖已有项目。@author liy
[CmdletBinding()]
param([string]$Destination = (Join-Path $PSScriptRoot '../release/枝览试用项目'))
$ErrorActionPreference = 'Stop'
$Destination = [IO.Path]::GetFullPath($Destination)
if (Test-Path -LiteralPath $Destination) { throw "示例目录已存在，未修改 $Destination" }
foreach ($key in @('GIT_DIR','GIT_WORK_TREE','GIT_INDEX_FILE','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY')) {
    if ([Environment]::GetEnvironmentVariable($key)) { throw "请在未设置 $key 的终端中新建示例。" }
}
$null = [IO.Directory]::CreateDirectory($Destination)
$utf8 = [Text.UTF8Encoding]::new($false)
$gitExe = (Get-Command -Name git.exe -ErrorAction Stop).Source

function Invoke-ZhiLanSampleGit {
    & $gitExe -C $Destination -c commit.gpgSign=false -c core.hooksPath=NUL @args
    if ($LASTEXITCODE) { throw '构建示例失败。' }
}

function Write-ZhiLanSampleFile {
    param([string]$Name, [string]$Text)
    $file = Join-Path $Destination $Name
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file))
    [IO.File]::WriteAllText($file, $Text.Replace([Environment]::NewLine, [string][char]10), $utf8)
}

Invoke-ZhiLanSampleGit init -b feature/order-filter
Invoke-ZhiLanSampleGit config --local user.name 'liy'
Invoke-ZhiLanSampleGit config --local user.email 'sample@example.invalid'
Invoke-ZhiLanSampleGit config --local core.autocrlf false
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
Write-ZhiLanSampleFile $orders ($list + [Environment]::NewLine)
Write-ZhiLanSampleFile $users ("<!-- 客户列表。@author liy -->" + [Environment]::NewLine + '<template><h1>客户管理</h1></template>' + [Environment]::NewLine)
Write-ZhiLanSampleFile 'web/src/api/orders.js' ("// 样例接口。@author liy" + [Environment]::NewLine + 'export async function loadOrders() { return [] }' + [Environment]::NewLine)
Write-ZhiLanSampleFile 'service/model/Order.java' ("// 示例模型。@author liy" + [Environment]::NewLine + 'class Order { int total; }' + [Environment]::NewLine)
Write-ZhiLanSampleFile 'README.md' ("# 枝览试用项目" + [Environment]::NewLine + "这里的所有内容都是虚构的，仅用来练习 Git 审阅，没有配置远程仓库。" + [Environment]::NewLine)
Invoke-ZhiLanSampleGit add -- $orders $users 'web/src/api/orders.js' 'service/model/Order.java' 'README.md'
Invoke-ZhiLanSampleGit commit -m 'feat(订单): 创建订单和客户列表'
Write-ZhiLanSampleFile 'docs/使用说明.md' ("# 订单列表" + [Environment]::NewLine + "默认每页显示 10 条记录。" + [Environment]::NewLine)
Invoke-ZhiLanSampleGit add -- 'docs/使用说明.md'
Invoke-ZhiLanSampleGit commit -m 'docs(订单): 补充订单分页说明'
Write-ZhiLanSampleFile 'web/src/styles/table.css' ("/* 表格示例。@author liy */" + [Environment]::NewLine + '.order-table { padding: 12px; }' + [Environment]::NewLine)
Invoke-ZhiLanSampleGit add -- 'web/src/styles/table.css'
Invoke-ZhiLanSampleGit commit -m 'style(订单): 增加表格内边距'
Invoke-ZhiLanSampleGit mv -- 'service/model/Order.java' 'service/model/OrderSummary.java'
Write-ZhiLanSampleFile $users ("<!-- 客户列表。@author liy -->" + [Environment]::NewLine + '<template><h1>客户与订单</h1></template>' + [Environment]::NewLine)
Invoke-ZhiLanSampleGit add -- $users
Write-ZhiLanSampleFile $users ("<!-- 客户列表。@author liy -->" + [Environment]::NewLine + '<template><h1>客户与最近订单</h1></template>' + [Environment]::NewLine)
$edited = $list.Replace('ref(10)', 'ref(25)').Replace('const loading', "const status = ref('open')" + [Environment]::NewLine + 'const loading').Replace('pageSize: pageSize.value', 'pageSize: pageSize.value, status: status.value').Replace('<button @click="refresh">刷新</button>', '<button @click="refresh">查询订单</button>')
Write-ZhiLanSampleFile $orders ($edited + [Environment]::NewLine)
Write-ZhiLanSampleFile 'web/src/styles/table.css' ("/* 表格示例。@author liy */" + [Environment]::NewLine + '.order-table { padding: 18px; }' + [Environment]::NewLine)
Write-ZhiLanSampleFile 'docs/使用说明.md' ("# 订单列表" + [Environment]::NewLine + "默认每页显示 25 条记录，支持按状态筛选。" + [Environment]::NewLine)
Write-ZhiLanSampleFile 'docs/审阅清单.md' ("# 试用顺序" + [Environment]::NewLine + "1. 在目录树里比较两个 index.vue。" + [Environment]::NewLine + "2. 暂存订单页中的一个区块，检查提交预览。" + [Environment]::NewLine + "3. 丢弃一个未暂存改动，再从恢复记录找回。" + [Environment]::NewLine)
Invoke-ZhiLanSampleGit status --short
Write-Output "Sample: $Destination"
