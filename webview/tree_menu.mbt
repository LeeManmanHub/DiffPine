///|
/// 目录树专用的浮动菜单，位置限制在窗口内。@author liy
fn hide_tree_menu() -> Unit {
  let menu = by_id("tree-menu")
  if menu.exists() && !menu.flag("hidden") {
    menu.set_flag("hidden", true)
    menu.put("innerHTML", "")
    let row = by_id("explorer").find(".menu-target")
    if row.exists() {
      row.toggle("menu-target", false)
    }
  }
}

///|
fn open_tree_menu(e : Event) -> Unit {
  hide_tree_menu()
  if body().data("page") == "welcome" || by_id("dialog").flag("open") {
    return
  }
  let row = e
    .target()
    .closest(
      "#explorer .row:not(.module-title), .file-toolbar, #diff-scroll .hunk",
    )
  guard row.exists() else { return }
  let item = row.find(
    ".file-name, [data-action=file-menu], [data-action=block-menu]",
  )
  guard item.exists() else { return }
  e.prevent()
  let menu = by_id("tree-menu")
  if item.data("action") == "block-menu" {
    send("block-menu", value=item.data("value"))
  } else {
    send(
      "tree-menu",
      value=item.data("value") +
        String::make(1, (0).unsafe_to_char()) +
        row.data("first"),
    )
  }
  guard menu.find("button").exists() else { return }
  if row.matches(".row") {
    row.toggle("menu-target", true)
  }
  menu.set_flag("hidden", false)
  let keyboard = e.number("clientX") == 0.0 && e.number("clientY") == 0.0
  let x = if keyboard {
    item.rect().number("left")
  } else {
    e.number("clientX")
  }
  let y = if keyboard {
    item.rect().number("bottom")
  } else {
    e.number("clientY")
  }
  let width = @dom.root().number("clientWidth") -
    menu.number("offsetWidth") -
    6.0
  let height = @dom.root().number("clientHeight") -
    menu.number("offsetHeight") -
    6.0
  menu.style("left", "\{x.min(width).max(6.0)}px")
  menu.style("top", "\{y.min(height).max(6.0)}px")
  menu.find("button:enabled").call("focus")
}

///|
fn menu_key(e : Event) -> Bool {
  let menu = by_id("tree-menu")
  if menu.flag("hidden") {
    return false
  }
  let key = e.str("key")
  if key == "ArrowDown" || key == "ArrowUp" {
    e.prevent()
    let items = menu.all("button:enabled")
    let count = items.length()
    for i, item in items {
      if item.same(@dom.active()) {
        let delta = if key == "ArrowDown" { 1 } else { count - 1 }
        items[(i + delta) % count].call("focus")
        break
      }
    }
  } else if key == "Escape" || key == "Tab" {
    let target = body().find(
      ".menu-target .file-name, .file-toolbar [data-action=file-menu]",
    )
    hide_tree_menu()
    if key == "Escape" {
      e.prevent()
    }
    if target.exists() {
      target.call("focus")
    }
  }
  true
}

///|
fn bind_tree_menu() -> Unit {
  @dom.on_document("contextmenu", open_tree_menu)
  @dom.on_document("pointerdown", fn(e) {
    if !e.target().closest("#tree-menu").exists() {
      hide_tree_menu()
    }
  })
  @dom.on_document("wheel", fn(e) {
    if !e.target().closest("#tree-menu").exists() {
      hide_tree_menu()
    }
  })
  @dom.on_window("blur", fn(_) { hide_tree_menu() })
  @dom.on_window("resize", fn(_) { hide_tree_menu() })
}
