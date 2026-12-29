///|
/// 仅使用公开接口，测试库消费者可见的路径、选择、产物和增量行为。@author liy
test "树统计只包含可选文件，跟踪文件不被构建目录吞掉" {
  let files = @gitcore.parse_status(
    [
      " M x/target/Main.java", "?? x/target/New.class", "?? x/src/A.java", "UU x/src/B.java",
      "",
    ].join(@gitcore.nul),
  )
  let groups = @gitcore.group_work(files, "", "")
  assert_eq(groups.generated.length(), 1)
  assert_eq(groups.candidates.length(), 1)
  let root = @gitcore.make_tree(groups.changes, { "x/src/A.java": true }, selected=_ => {
    true
  })
  assert_eq(root.count, 3)
  assert_eq(root.selected, 2)
  assert_eq(root.check(), "on")
  assert_eq(root.dirs["x"].seen, 1)
  assert_eq(root.ordered()[0].path, "x/src/A.java")
  assert_eq(files.length(), 4)
}

///|
test "新增且修改按暂存或工作区分别统计，重命名前名称能命中搜索" {
  let files = @gitcore.parse_status(
    ["AM src/a", "R  src/b", "prev/old", ""].join(@gitcore.nul),
  )
  assert_eq(@gitcore.make_tree(files, {}).modified, 2)
  assert_eq(@gitcore.make_tree(files, {}, index=_ => true).added, 1)
  assert_true(@gitcore.matches(files[1], "prev src/b"))
}

///|
test "只复审重写的区块，重复标识与空标记不能自动通过" {
  let a = "@@ -1 +1 @@\n-x\n+y\n"
  let b = "@@ -18 +18 @@\n-foo\n+bar\n"
  let read = @gitcore.block_ids(@gitcore.parse_patch(a + b))
  let next = @gitcore.parse_patch(a + b + "+more\n")
  let pending = @gitcore.pending_hunks(read, next)
  assert_eq(pending.length(), 1)
  assert_eq(pending[0], 1)
  assert_eq(@gitcore.pending_hunks([], next).length(), 2)
  assert_eq(
    @gitcore.pending_hunks(read, @gitcore.parse_patch(a + a)).length(),
    2,
  )
  assert_eq(
    @gitcore.pending_hunks([read[0], read[0]], @gitcore.parse_patch(a)).length(),
    1,
  )
  assert_true(@gitcore.pending_hunks(read, @gitcore.parse_patch("")).is_empty())
}
