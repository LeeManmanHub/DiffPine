///|
/// 主窗口快捷键设置和持久化。@author liy
struct ShortcutState {
  mut keys : Map[String, String]
  mut editing : String
}

///|
let shortcuts : ShortcutState = { keys: @shortcuts.bindings(""), editing: "", }

///|
fn shortcut(op : String) -> String {
  shortcuts.keys.get_or_default(op, "")
}

///|
fn load_shortcuts(raw : String) -> Unit {
  shortcuts.keys = @shortcuts.bindings(raw)
  effect("shortcut-map", raw)
}

///|
fn shortcuts_dialog() -> Unit {
  let out = StringBuilder()
  out.write_string(
    "<p class='subtle'>点击右侧按键后录入新组合。方向键、Esc 和合并编辑器快捷键保留。</p>",
  )
  for item in @shortcuts.commands {
    out.write_string(
      "<div class='v5-row key-row'><b>\{item.1}</b>\{button("shortcut-set","",shortcut(item.0),"修改快捷键 · "+item.1,data=item.0,cls="outlined")}</div>",
    )
  }
  modal(
    "shortcuts",
    "工作区快捷键",
    out.to_string(),
    footer=button("shortcut-default", "", "恢复默认", "", cls="outlined") +
      button("settings", "", "完成", "", cls="primary"),
  )
}

///|
fn capture_shortcut(op : String) -> Unit {
  for item in @shortcuts.commands {
    if item.0 == op {
      shortcuts.editing = op
      modal(
        "shortcut-capture",
        item.1,
        "<p>请按下新快捷键。支持字母、数字、方括号、F2–F12 和常用 Ctrl、Shift 组合。</p><p class='subtle'>当前为 \{shortcut(op)}</p>",
        footer=button("shortcuts", "", "取消", "", cls="outlined"),
      )
      return
    }
  }
}

///|
fn assign_shortcut(key : String) -> Unit {
  if key == "" {
    save("shortcuts", "")
    load_shortcuts("")
  } else {
    if !@shortcuts.allowed(key) {
      report("该组合不可用，请换一组按键。")
      return
    }
    for item in @shortcuts.commands {
      if item.0 != shortcuts.editing && shortcut(item.0) == key {
        report("该按键已用于“" + item.1 + "”。")
        return
      }
    }
    shortcuts.keys[shortcuts.editing] = key
    let text = Json(shortcuts.keys).stringify()
    save("shortcuts", text)
    load_shortcuts(text)
  }
  rerender()
  shortcuts_dialog()
}
