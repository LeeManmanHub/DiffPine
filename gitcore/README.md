# DiffPine Review

A pure MoonBit library for turning local Git output into a review queue. No shell, file system, WebView or network access. The Windows app uses the same source as this standalone package. MIT.

DiffPine Review 将 Git 状态和补丁转换为目录树、提交候选和待复查区块。库只处理内存数据，调用方负责选择仓库和版本、执行 Git、验证并写入变更。

## 从 Mooncakes 安装

[LeeManmanHub/diffpine-review 0.1.0](https://mooncakes.io/docs/LeeManmanHub/diffpine-review@0.1.0) 与 [DiffPine 桌面版 1.2.2](https://github.com/LeeManmanHub/DiffPine/releases/tag/v1.2.2) 使用相同的核心源码，两个版本号独立维护。在自己的 MoonBit 项目根目录运行以下命令。

```sh
moon add LeeManmanHub/diffpine-review@0.1.0
```

已有项目只需在使用方的 `moon.pkg` 中导入 `"LeeManmanHub/diffpine-review/gitcore"`。如果要单独运行下面的示例，在 MoonBit 项目中新建一个空的 `demo` 目录，将以下内容保存为 `demo/moon.pkg`。最后一行声明这是可执行包。

```moonbit
import {
  "LeeManmanHub/diffpine-review/gitcore",
}
pkgtype(kind: "executable")
```

将以下内容保存为 `demo/main.mbt`。

```moonbit
fn main {
  let raw = [" M src/main.mbt", "?? target/cache.class", ""].join(@gitcore.nul)
  let groups = @gitcore.group_work(@gitcore.parse_status(raw), "", "")
  let tree = @gitcore.make_tree(groups.changes, {})
  println(tree.count)
}
```

在项目根目录运行 `moon run demo --target js`，预期输出 `1`。源码修改出现在审阅树中，未跟踪的构建产物可通过 `groups.generated` 查看。

## 选择导入路径

| 使用场景 | `moon.pkg` 中的导入路径 |
| --- | --- |
| 其他项目通过 Mooncakes 安装 | `LeeManmanHub/diffpine-review/gitcore` |
| [桌面仓库](https://github.com/LeeManmanHub/DiffPine)内的应用与示例 | `liy/diffpine/gitcore` |
| [GitHub 独立源码包](https://github.com/LeeManmanHub/DiffPine/releases/download/v1.2.2/liy-diffpine-review-1.2.2.zip)或 `Pack-Core.ps1` 生成的归档 | `liy/diffpine-review/gitcore` |

后两种路径由各自的 `moon.mod` 定义，配套示例已配置好导入路径。可在桌面仓库根目录或独立源码包解压后的模块根目录运行以下命令，无需登录 Mooncakes。

```sh
moon test --target js
moon run examples/review --target js
```

[审阅示例](https://github.com/LeeManmanHub/DiffPine/tree/main/examples/review) 的预期输出如下。下标从零开始，`[1]` 表示只需复查第二个差异块。

```text
files=2 reviewed=1 artifacts=1
recheck=[1]
```

## API contracts / 输入边界

| API | 输入及语义 |
| --- | --- |
| `parse_status` / `status` | 分别读取无分支头、有分支头的 porcelain v1 -z 输出。保留路径中的空格及重命名方向，使用 Git 的 / 分隔符。输入应为正确解码的文本。 |
| `group_work` | 保留、收起规则均为竖线分隔的路径片段，保留优先。只有 ?? 会被收起，可通过 generated 和 reasons 逐项复核。 |
| `make_tree` / `Folder::ordered` | 第二个入参是路径到已阅状态的映射。可选 selected 和 index 谓词分别指定选入范围和版本。目录聚合包含冲突数、部分暂存数及审阅进度。 |
| `parse_patch` / `pair_lines` | 处理单文件 unified diff 的文本区块与双栏配对。二进制内容应由宿主独立处理。 |
| `block_ids` / `pending_hunks` | 参数为已阅 ID 列表和最新 Patch，返回待审区块的零基下标。只在同仓库、同路径、同基线、同版本侧复用。非加密标识有碰撞可能，不可用作写入校验。 |
| `planned_patch` / `selected_patch` | 分别构造按区块或按行选择的补丁。无法唯一匹配时应停止操作。宿主须重新读取真实差异和索引。 |
| `restore_block` / `merge_blocks` | 计算恢复文本或三方合并区块，保存和冲突确认由调用方负责。 |

核心库只依赖 MoonBit 标准库。
