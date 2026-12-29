# DiffPine Review

A pure MoonBit library for turning local Git output into a review queue. No shell, file system, WebView or network access. The Windows app uses the same source as this standalone package. MIT.

将 Git 的原始输出转换为可审阅的目录树。调用方负责执行 Git、选择仓库与版本、验证并写入变更。库本身只处理内存数据。模块名为本地打包候选名，尚未上传。

## Run / 本地复现

在独立包解压目录运行 `moon test --target js` 和 `moon run examples/review --target js`。在桌面仓库中运行示例也使用相同命令。独立包中导入 `"liy/diffpine-review/gitcore"`，桌面仓库使用 `"liy/diffpine/gitcore"`。

```moonbit
let raw = [" M src/main.mbt", "?? target/cache.class", ""].join(@gitcore.nul)
let groups = @gitcore.group_work(@gitcore.parse_status(raw), "", "")
let tree = @gitcore.make_tree(groups.changes, {})
println(tree.count)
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

示例预期输出为 `files=2 reviewed=1 artifacts=1` 和 `recheck=[1]`。库依赖 MoonBit 标准库。验收时请使用本地归档中的示例，无需登录注册表。
