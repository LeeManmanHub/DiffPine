///|
/// 键盘、输入法和文件点击只路由为已定义的界面动作。@author liy
fn on_click(event : Event) -> Unit {
  let button = event.target().closest("button[data-action]")
  hide_tree_menu()
  let previous = channel.previous
  channel.previous = ""
  if !button.exists() || button.flag("disabled") {
    return
  }
  if button.data("action") == "file-menu" ||
    button.data("action") == "block-menu" {
    open_tree_menu(event)
    return
  }
  if button.data("action") == "toggle-dock" {
    // 读取实际宽度，兼容首次在窄窗口打开时自动收起的状态。
    let mode = match body().data("dock") {
      "wide" => "rail"
      "rail" => "wide"
      _ =>
        if by_id("dock").rect().number("width") < 120.0 {
          "wide"
        } else {
          "rail"
        }
    }
    body().put_data("dock", mode)
    save("dock", mode)
    return
  }
  let path = button.data("value")
  if button.data("unmerged") != "" {
    // 选中后节点会被局部重画，使用路径和时间识别第二次点击。
    let time = event.number("timeStamp")
    if (previous != "" && previous == path && time - channel.time < 450.0) ||
      (event.number("detail") == 0.0 && button.closest(".row.active").exists()) {
      send("open-conflict", value=path)
      return
    }
    channel.previous = path
    channel.time = time
  }
  if button.data("action") == "select" &&
    (event.flag("ctrlKey") || event.flag("metaKey")) {
    send("read-more", value=path)
    return
  }
  send(button.data("action"), value=path)
}

///|
fn on_input(target : Node) -> Unit {
  let name = target.str("id")
  let text = target.str("value")
  match name {
    "batch-message"
    | "message"
    | "filter"
    | "branch-filter"
    | "remote-target"
    | "graph-search" => send(name, value=text)
    "log-input" if text == "" => send("search-log")
    _ => ()
  }
}

///|
fn key_command(
  key : String,
  editing : Bool,
  id : String,
  ctrl : Bool,
  shift : Bool,
  meta : Bool,
  page : String,
  dialog : Bool,
) -> String {
  if key == "enter" && (id == "path" || id == "welcome-path") {
    return "by-path"
  }
  if dialog {
    if key == "enter" && id == "graph-branch" {
      return "graph-ref"
    }
    if key == "enter" && (id == "range-from" || id == "range-to") {
      return "range-start"
    }
    if key == "enter" && id == "code-needle" {
      return "find-start"
    }
    if key == "enter" && id == "local-name" {
      return "switch-confirm"
    }
    return ""
  }
  if key == "enter" && id == "log-input" {
    return "search-log"
  }
  if key == "escape" && editing {
    return "blur"
  }
  if meta {
    return ""
  }
  if !editing && !ctrl && page != "welcome" {
    if key == "arrowdown" {
      return "next"
    }
    if key == "arrowup" {
      return "prev"
    }
  }
  let code = @shortcuts.chord(key, ctrl, shift)
  for item in @shortcuts.commands {
    let op = item.0
    if bindings.current.get(op) != Some(code) {
      continue
    }
    if page == "welcome" && op != "open" {
      return ""
    }
    if editing &&
      (
        !(ctrl || key == "f5") ||
        !["open", "branches", "focus-filter", "find-code", "refresh", "commit"].contains(
          op,
        )
      ) {
      return ""
    }
    if page == "history" && op == "commit" {
      return ""
    }
    return op
  }
  ""
}

///|
priv struct KeyState {
  mut current : Map[String, String]
}

///|
let bindings : KeyState = { current: @shortcuts.bindings(""), }

///|
fn keydown(e : Event) -> Unit {
  if e.str("key") == "Escape" && drag.active {
    e.prevent()
    cancel_list_drag()
    return
  }
  if menu_key(e) {
    return
  }
  if channel.composing ||
    e.flag("isComposing") ||
    e.number("keyCode") == 229.0 ||
    e.flag("altKey") {
    return
  }
  let target = e.target()
  let dialog = by_id("dialog")
  if e.str("key") == "Escape" && !dialog.flag("open") &&
    by_id("explorer").find("[data-action=cl-cancel]").exists() {
    e.prevent()
    send("cl-cancel")
    return
  }
  if dialog.flag("open") && dialog.data("mode") == "shortcut-capture" {
    let key = e.str("key").to_lower()
    if key == "escape" || key == "tab" {
      return
    }
    e.prevent()
    if !e.flag("repeat") &&
      !e.flag("metaKey") &&
      !["control", "shift", "meta"].contains(key) {
      send(
        "shortcut-store",
        value=@shortcuts.chord(key, e.flag("ctrlKey"), e.flag("shiftKey")),
      )
    }
    return
  }
  let cmd = key_command(
    e.str("key").to_lower(),
    target.matches("input,textarea,select"),
    target.str("id"),
    e.flag("ctrlKey"),
    e.flag("shiftKey"),
    e.flag("metaKey"),
    body().data("page"),
    dialog.flag("open"),
  )
  if cmd == "" {
    return
  }
  if cmd == "blur" {
    target.call("blur")
    return
  }
  e.prevent()
  match cmd {
    "switch-confirm" =>
      dialog.find("[data-action=switch-confirm]").call("click")
    "focus-filter" => {
      by_id("filter").call("focus")
      by_id("filter").call("select")
    }
    _ => send(cmd)
  }
}

///|
extern "js" fn has_focus() -> Bool =
  #| ()=>document.hasFocus()

///|
fn bind_events() -> Unit {
  let dialog = by_id("dialog")
  bind_tree_menu()
  bind_list_drag()
  @dom.on_document("click", on_click)
  dialog.on("cancel", fn(event) {
    event.prevent()
    send("dismiss")
  })
  dialog.on("click", fn(event) {
    if !event.target().same(dialog) {
      return
    }
    let rect = dialog.rect()
    let x = event.number("clientX")
    let y = event.number("clientY")
    if x < rect.number("left") ||
      x > rect.number("right") ||
      y < rect.number("top") ||
      y > rect.number("bottom") {
      send("dismiss")
    }
  })
  @dom.on_document("compositionstart", fn(_) { channel.composing = true })
  @dom.on_document("compositionend", fn(e) {
    channel.composing = false
    on_input(e.target())
    send("watch-ready")
  })
  @dom.on_document("input", fn(e) {
    if !channel.composing && !e.flag("isComposing") {
      on_input(e.target())
    }
  })
  @dom.on_document("change", fn(e) {
    let target = e.target()
    let name = target.str("id")
    match name {
      "scope" | "remote-name" | "diff-space" =>
        send(name, value=target.str("value"))
      "rollback-delete" => send(name)
      "sync-track" =>
        send(name, value=if target.flag("checked") { "1" } else { "" })
      _ => ()
    }
  })
  @dom.on_document("keydown", keydown)
  @dom.on_window("focus", fn(_) {
    @dom.cancel_delay(channel.activate)
    if !channel.initialized ||
      dialog.flag("open") ||
      body().data("page") == "welcome" {
      return
    }
    channel.activate = @dom.delay(
      fn() { if has_focus() && !dialog.flag("open") { send("activate") } },
      300,
    )
  })
}

///|
fn resize_tree(pixels : Double, history : Bool) -> Unit {
  let width = pixels.min(680.0).max(if history { 190.0 } else { 220.0 })
  body().style(
    if history {
      "--history-width"
    } else {
      "--sidebar"
    },
    "\{width}px",
  )
  save(if history { "history-width" } else { "width" }, width.to_string())
}

///|
extern "js" fn capture(node : Node, id : Double) -> Unit =
  #| (n,id)=>n.setPointerCapture(id)

///|
extern "js" fn dragging(node : Node, id : Double) -> Bool =
  #| (n,id)=>n.hasPointerCapture(id)

///|
fn bind_grip() -> Unit {
  let grip = by_id("grip")
  for key in ["width", "history-width"] {
    let saved = @string.parse_double(load(key)) catch { _ => 0.0 }
    if saved > 0.0 {
      resize_tree(saved, key == "history-width")
    }
  }
  grip.on("pointerdown", fn(e) {
    if e.number("button") != 0.0 {
      return
    }
    capture(grip, e.number("pointerId"))
    body().toggle("resizing", true)
  })
  grip.on("pointermove", fn(e) {
    if dragging(grip, e.number("pointerId")) {
      resize_tree(
        e.number("clientX") - by_id("sidebar").rect().number("left"),
        body().data("page") == "history",
      )
    }
  })
  grip.on("lostpointercapture", fn(_) { body().toggle("resizing", false) })
  grip.on("dblclick", fn(_) {
    let history = body().data("page") == "history"
    resize_tree(if history { 280.0 } else { 332.0 }, history)
  })
}
