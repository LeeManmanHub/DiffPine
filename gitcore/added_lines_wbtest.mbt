///|
/// 新文件可以只取部分行，取消所有行会删除索引条目，保留磁盘内容。@author liy
test "新文件选行保留实际行尾并校验全部行号" {
  let raw = "diff --git a/a b/a\nnew file mode 100644\n--- /dev/null\n+++ b/a\n@@ -0,0 +1,3 @@\n+中文\r\n+\r\n+第三行\n\\ No newline at end of file\n"
  guard added_content(raw, ["+1", "+3"], false) is Some(result) else {
    fail("应能选行")
  }
  assert_eq(result.text, "中文\r\n第三行")
  guard added_content(raw, ["+3"], true) is Some(back) else {
    fail("应能取消选行")
  }
  assert_eq(back.text, "中文\r\n\r\n")
  assert_true(added_content(raw, ["+4"], true) is None)
  assert_true(
    added_content(raw, ["+1", "+2", "+3"], true) is Some({ empty: true, .. }),
  )
}
