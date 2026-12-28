///|
/// 对比工作区恢复的边界场景。@author liy
test "一个区块不影响其他改动，保留混合行尾" {
  let patch = "@@ -1,1 +1,1 @@\n-old\n+new\n@@ -4 +4 @@\n-x\n+y\n"
  assert_eq(
    restore_block(patch, "old\r\n2\n3\nx", "new\n2\n3\ny", 0),
    Some("old\r\n2\n3\ny"),
  )
  assert_eq(
    restore_block(patch, "old\r\n2\n3\nx", "new\n2\n3\ny", 1),
    Some("new\n2\n3\nx"),
  )
  assert_eq(restore_block(patch, "a", "b", 1), None)
}

///|
test "空文件、删除与过期区块" {
  assert_eq(restore_block("@@ -0,0 +1 @@\n+x\n", "", "x", 0), Some(""))
  assert_eq(restore_block("@@ -1 +0,0 @@\n-x\n", "x", "", 0), Some("x"))
  assert_eq(restore_block("malformed", "x", "y", 0), None)
}
