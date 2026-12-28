///|
/// 工作窗口快捷键不干扰输入框和弹窗操作。@author liy
test "键盘焦点与历史视图" {
  assert_eq(
    key_command("j", false, "", false, false, false, "work", false),
    "next",
  )
  assert_eq(
    key_command("j", true, "message", false, false, false, "work", false),
    "",
  )
  assert_eq(
    key_command("enter", true, "message", true, false, false, "work", false),
    "commit",
  )
  assert_eq(
    key_command(
      "enter", true, "log-input", false, false, false, "history", false,
    ),
    "search-log",
  )
  assert_eq(
    key_command("enter", false, "", true, false, false, "history", false),
    "",
  )
}

///|
test "分支弹窗只接受分支名和路径确认" {
  assert_eq(
    key_command("enter", true, "local-name", false, false, false, "work", true),
    "switch-confirm",
  )
  assert_eq(
    key_command("enter", true, "path", false, false, false, "welcome", true),
    "by-path",
  )
  assert_eq(key_command("b", false, "", true, false, false, "work", true), "")
  assert_eq(
    key_command("b", false, "", true, false, false, "work", false),
    "branches",
  )
  assert_eq(
    key_command("p", false, "", true, false, false, "history", false),
    "focus-filter",
  )
}
