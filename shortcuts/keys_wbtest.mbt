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
test "冲突、保留键与损坏配置安全回退" {
  for raw in ["{", "{\"seen\":\"J\"}", "{\"seen\":\"Ctrl+V\"}"] {
    assert_eq(bindings(raw).get("seen"), Some("R"))
  }
  assert_eq(chord("enter", true, false), "Ctrl+Enter")
  assert_false(allowed("Ctrl+Ctrl+X"))
}
