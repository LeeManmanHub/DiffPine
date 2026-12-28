///|
/// 选行的重排、换行和过期选择。@author liy
test "相邻替换按双栏顺序重建，保留 CRLF" {
  let head = "--- a/f\n+++ b/f\n@@ -1,2 +1,2 @@\n"
  let raw = head + "-a\r\n-b\r\n+c\r\n+d\r\n"
  assert_eq(
    selected_patch(raw, ["-1", "+1"], false),
    Some(head + "-a\r\n+c\r\n b\r\n"),
  )
  assert_eq(
    selected_patch(raw, ["-1", "+1"], true),
    Some(head + "-a\r\n+c\r\n d\r\n"),
  )
  assert_eq(selected_patch(raw, ["-1", "-1"], true), None)
  assert_eq(selected_patch(raw, ["+3"], false), None)
}

///|
test "保留文件尾标记，拒绝在无换行结尾之后拼接" {
  let marker = "\\ No newline at end of file\n"
  let raw = "--- a/f\n+++ b/f\n@@ -1,1 +1,1 @@\n-a\n" + marker + "+b\n" + marker
  assert_eq(selected_patch(raw, ["-1", "+1"], false), Some(raw))
  assert_eq(selected_patch(raw, ["+1"], false), None)
}

///|
test "跳过前块时按实际应用侧还原起始位置" {
  let head = "--- a/f\n+++ b/f\n"
  let raw = head + "@@ -0,0 +1,1 @@\n+a\n@@ -6,1 +7,0 @@\n-b\n"
  assert_eq(
    selected_patch(raw, ["-6"], false),
    Some(head + "@@ -6,1 +5,0 @@\n-b\n"),
  )
}
