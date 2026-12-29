///|
/// 任务计划分离测试。@author liy
test "不接收重复摘要、缺失或多文件补丁" {
  let raw = "diff --git a/x b/x\n@@ -1 +1 @@\n-a\n+b\n@@ -50 +50 @@\n-c\n+d\n"
  assert_eq(
    planned_patch(raw, ["first", "second"], ["first"]),
    Some("diff --git a/x b/x\n@@ -1 +1 @@\n-a\n+b\n"),
  )
  let part = planned_patch(raw, ["first", "second"], ["second"])
  assert_eq(part, Some("diff --git a/x b/x\n@@ -50 +50 @@\n-c\n+d\n"))
  assert_true(planned_patch(raw, ["dup", "dup"], ["dup"]) is None)
  assert_true(planned_patch(raw, ["first", "second"], ["lost"]) is None)
  assert_true(planned_patch(raw + raw, ["first", "second"], ["first"]) is None)
}
