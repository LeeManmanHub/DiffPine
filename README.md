# DiffPine

[![DiffPine Windows](https://github.com/LeeManmanHub/DiffPine/actions/workflows/windows.yml/badge.svg?branch=main)](https://github.com/LeeManmanHub/DiffPine/actions/workflows/windows.yml) · [English](README.en.md) · [MIT](LICENSE)

DiffPine 是用 MoonBit 开发的 Windows Git 客户端，支持按目录审阅改动、按差异块拆分提交。

假设你在订单页改了分页和筛选，顺手把「刷新」改成了「查询订单」。如果只想先提交按钮文案，把这一块放进提交计划就能单独预览和提交。其余改动留在工作区，其他文件的暂存状态也会保留。接着审阅时，点「只看待审」就能跳过已阅且没有变化的区块。

**[下载 Windows x64 单文件版](https://github.com/LeeManmanHub/DiffPine/releases/download/v1.2.2/DiffPine-1.2.2-portable-win-x64.exe)** · [桌面 ZIP](https://github.com/LeeManmanHub/DiffPine/releases/download/v1.2.2/DiffPine-1.2.2-win-x64.zip) · [版本与校验值](https://github.com/LeeManmanHub/DiffPine/releases/tag/v1.2.2) · [Mooncakes 核心库](https://mooncakes.io/docs/LeeManmanHub/diffpine-review@0.1.0)

![DiffPine 工作区。左侧目录树区分订单页和客户页的两个 index.vue，右侧双栏显示订单页的三处改动](docs/workspace.png)

## 打开第一个仓库

Windows x64 需要 .NET Framework 4.8 和 WebView2 运行时。直接双击单文件版即可启动，找不到本机 Git 时会使用内置 MinGit。使用 ZIP 版请先安装 Git for Windows，完整解压后打开 `DiffPine/DiffPine.exe`。使用 Git LFS 的项目需要带 LFS 的本机 Git。

点击「选择项目文件夹」或粘贴本地仓库路径后按回车。也可以点击「克隆仓库」打开远端项目。最近项目只保存在本机，点击 × 移除记录不会删除项目。

## 用样例试一次拆分提交

在装有 Git 的电脑上打开 PowerShell 7，运行以下命令。样例的远端也在本机，不会修改你已有的仓库。已下载源码的读者只需在源码根目录运行最后一行。

```powershell
git clone https://github.com/LeeManmanHub/DiffPine.git
Set-Location DiffPine
./scripts/New-Sample.ps1 -WithRemote -ChangeLists
```

在 DiffPine 中打开生成的 `release/分支同步试用` 文件夹。

1. **找到订单页。** 展开 `web/src/views`，选择 `orders/index.vue`。同名的 `users/index.vue` 是客户页，带有「部分暂存」标记。
2. **只选按钮文案。** 在「原始差异」中找到把「刷新」改成「查询订单」的区块。右键区块标题，选择「此块加入提交计划」，输入「修改按钮文案」，点击「新建并加入」。
3. **核对结果。** 点击提交框上方的「计划」，打开该计划，填写提交说明，点击「核对实际差异」。预览应只包含按钮文案，分页、筛选和客户页的改动都不会混入。到这里关闭预览即可，无需提交。

还可以把 `api/api.iml` 拖到「暂不提交」，再点击列表标题找回它。截图中的「本地配置」是用「＋」新建的本机列表。

## 只运行 MoonBit 示例

在源码根目录运行以下命令，无需启动桌面客户端。项目构建使用 `moonc 1.0.0-rc3+59b6157b9`，JS 示例需要 Node.js。

```sh
moon run examples/review --target js
```

```text
files=2 reviewed=1 artifacts=1
recheck=[1]
```

示例把 3 个路径分成 2 个源码文件和 1 个疑似产物，其中 1 个源码文件已阅。第二轮只改了第 2 个差异块，复查列表因此只包含下标 `1`（从零开始计数）。

在自己的 MoonBit 项目里复用审阅逻辑，可运行 `moon add LeeManmanHub/diffpine-review@0.1.0`。详见[核心库导入与用法](gitcore/README.md)。

[快速上手](docs/快速上手.md) · [从源码构建与测试](docs/BUILD.md) · [实现架构](docs/ARCHITECTURE.md) · [性能与复查实测](docs/BENCHMARKS.md)

## 查看改动

在「工作区」按目录查看改动。点击文件查看差异，点击文件夹连续查看目录内的改动。文件名绿色表示新增，红色表示删除，蓝色表示修改。

右键文件可「标为已阅」。要忽略未跟踪的文件或目录，右键选择「添加到 .gitignore」，核对规则后确认。

点变更列表标题展开，其他列表会收起。点「＋」新建列表。把文件或目录拖到「暂不提交」，即可保留本地改动并移出提交范围。可按住 Ctrl 多选后一起拖，也可点「批量移入」单独勾选，再点「移入」选择目标。右键任一 `.iml` 可批量移入同类文件。分组只保存在本机。

## 提交改动

首次提交前请配置 Git 用户名和邮箱，推送需有远端写入权限。

1. 勾选本次要提交的文件或目录。只想提交部分代码时，右键对应的差异块，选择「暂存此块」。
2. 在工作区下方点「预览勾选」，核对当前列表的提交内容。部分暂存的文件只提交已暂存的内容。点「返回列表」恢复之前的筛选。
3. 填写提交说明，点击「提交」。需要同步到远端时，选择「提交并推送」，再确认推送目标。

**取消勾选只会将文件移出本次提交。** 如需撤销 Git 暂存，右键文件选择「取消暂存」，工作区内容会保留。

## 切换分支与同步

点击侧栏的当前分支名，选择已有分支或新建分支。点击「拉取」或「推送」，核对远端、目标分支和提交列表后确认。

遇到冲突时，打开「三栏解决冲突」。左侧是本地版本，右侧是传入版本。逐块选择要保留的内容，或在中间手动编辑。核对后点击「应用结果」或「应用并继续」，处理完所有文件后按提示完成合并。

## 查看历史与回滚

- **查看历史**　打开「提交历史」选择一条提交，或右键文件、目录查看对应路径的历史。
- **回滚修改或删除**　右键文件选择「回滚」，将本地文件和暂存区一起恢复到最近一次提交的版本。
- **回滚新增**　默认取消暂存并保留本地文件。只有勾选「同时删除本地文件」并确认，才会备份并删除。
- **恢复历史版本**　在提交历史中右键文件，选择「还原此版本」。如果文件已删除，选择「恢复删除前版本」。
- **找回误丢弃的修改**　打开「恢复记录」，对比备份与当前文件后再恢复。

[更新记录](CHANGELOG.md) · [第三方说明](THIRD_PARTY.md) · [发布检查清单](docs/RELEASE-CHECK.md)
