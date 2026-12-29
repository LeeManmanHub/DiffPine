///|
/// 用单调时钟记录运算时间，输出数据不含路径或代码。@author liy
extern "js" fn now() -> Double =
  #| () => performance.now()

///|
fn main {
  let input = StringBuilder()
  for i = 0; i < 10; i = i + 1 {
    input.write_string(" M src/\{i}.ts" + @gitcore.nul)
  }
  for i = 0; i < 3000; i = i + 1 {
    input.write_string("?? target/classes/\{i}.class" + @gitcore.nul)
  }
  let raw = input.to_string()
  let before = StringBuilder()
  let after = StringBuilder()
  for i = 0; i < 100; i = i + 1 {
    let h = "@@ -\{10*i+1} +\{10*i+1} @@\n-old\n+new"
    before.write_string(h + "\n")
    after.write_string(h + (if i == 49 { " edit\n" } else { "\n" }))
  }
  let read = @gitcore.block_ids(@gitcore.parse_patch(before.to_string()))
  let latest = after.to_string()
  let start = now()
  let groups = @gitcore.group_work(@gitcore.parse_status(raw), "", "")
  let tree = @gitcore.make_tree(groups.changes, {})
  let visible = tree.ordered()
  let split = now()
  let pending = @gitcore.pending_hunks(read, @gitcore.parse_patch(latest))
  let finish = now()
  guard visible.length() == 10 &&
    groups.generated.length() == 3000 &&
    pending.length() == 1 &&
    pending[0] == 49 else {
    abort("incorrect review result")
  }
  println(
    (
      {
        "treeMs": Json(split - start),
        "recheckMs": Json(finish - split),
        "visible": Json(visible.length()),
        "artifacts": Json(groups.generated.length()),
        "pending": Json(pending),
      } : Json).stringify(),
  )
}
