///|
/// 完全内存演练，输入相当于 git status --porcelain=v1 -z -uall。@author liy
fn main {
  let raw = [
    " M api/src/Order.mbt", "?? api/target/out.class", "?? web/new.ts", "",
  ].join(@gitcore.nul)
  let groups = @gitcore.group_work(@gitcore.parse_status(raw), "", "")
  let tree = @gitcore.make_tree(groups.changes, { "web/new.ts": true })
  let first = "@@ -1 +1 @@\n-old\n+new\n"
  let second = "@@ -50 +50 @@\n-a\n+b\n"
  let read = @gitcore.block_ids(@gitcore.parse_patch(first + second))
  let next = @gitcore.parse_patch(first + second + "+later\n")
  let pending = @gitcore.pending_hunks(read, next)
  println(
    "files=\{tree.count} reviewed=\{tree.seen} artifacts=\{groups.generated.length()}",
  )
  println("recheck=" + Json(pending).stringify())
}
