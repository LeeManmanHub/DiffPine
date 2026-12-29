///|
/// 快捷键的兼容与冲突回退。@author liy
test "所有默认组合唯一，用户仅覆盖已知操作" {
  let saved = bindings("{\"seen\":\"M\",\"other\":\"B\"}")
  assert_eq(saved.get("seen"), Some("M"))
  assert_eq(saved.get("other"), None)
  assert_eq(saved.length(), commands.length())
  for item in commands {
    assert_true(allowed(item.2))
  }
}

///|
test "升级后内容搜索不覆盖旧的自定义快捷键" {
  let old = bindings("{\"seen\":\"Ctrl+Shift+F\",\"next\":\"Ctrl+Shift+G\"}")
  assert_eq(old.get("seen"), Some("Ctrl+Shift+F"))
  assert_eq(old.get("next"), Some("Ctrl+Shift+G"))
  assert_eq(old.get("find-code"), Some("Ctrl+Shift+H"))
  assert_eq(bindings("").get("find-code"), Some("Ctrl+Shift+F"))
  assert_eq(bindings("{\"find-code\":\"F3\"}").get("find-code"), Some("F3"))
}

///|
test "冲突、保留键与损坏配置安全回退" {
  for raw in ["{", "{\"seen\":\"J\"}", "{\"seen\":\"Ctrl+V\"}"] {
    assert_eq(bindings(raw).get("seen"), Some("R"))
  }
  assert_eq(chord("enter", true, false), "Ctrl+Enter")
  assert_false(allowed("Ctrl+Ctrl+X"))
}
