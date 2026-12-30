///|
/// 保留目录的滚动位置、筛选框的输入法状态和局部更新时的光标。@author liy
extern "js" fn restore_focus(
  node : Node,
  start : Double,
  stop : Double,
) -> Unit =
  #| (node,a,b)=>{node?.focus({preventScroll:true});if(a>=0){node?.setSelectionRange?.(a,b)}}

///|
fn keep_search(region : Node, focus : Node, html : String) -> Bool {
  if !focus.matches("input[type=search]") {
    return false
  }
  let finder = focus.closest(".finder")
  if !finder.exists() || !finder.child("parentElement").same(region) {
    return false
  }
  let template = @dom.create("template")
  template.put("innerHTML", html)
  let content = template.child("content")
  let fresh = content.find(".finder")
  let input = fresh.find("input")
  if input.str("id") != focus.str("id") ||
    input.str("value") != focus.str("value") {
    return false
  }
  let title = fresh.child("previousElementSibling")
  for side in ["previousSibling", "nextSibling"] {
    while finder.child(side).exists() {
      finder.child(side).call("remove")
    }
  }
  if title.exists() {
    finder.insert("before", title)
  }
  fresh.call("remove")
  finder.insert("after", content)
  true
}

///|
fn put(id : String, html : String) -> Unit {
  if id == "review-count" {
    by_id("tide-label").put_data("tip", "已审阅 " + html)
  }
  if id == "explorer" || id == "dialog" || id == "review" {
    hide_tree_menu()
  }
  let region = by_id(id)
  if id == "explorer" { cancel_list_drag() }
  let focus = @dom.active()
  let name = focus.str("id")
  let preserve = name != "" && region.contains(focus)
  let start = if preserve && focus.str("selectionStart") != "" {
    focus.number("selectionStart")
  } else {
    -1.0
  }
  let stop = focus.number("selectionEnd")
  let positions = region
    .all("[data-keep]")
    .map(n => (n.str("id"), n.number("scrollLeft"), n.number("scrollTop")))
  let kept = preserve && keep_search(region, focus, html)
  if !kept {
    region.put("innerHTML", html)
  }
  if id == "review" {
    connect_diff()
  }
  if preserve && !kept {
    restore_focus(by_id(name), start, stop)
  }
  for pos in positions {
    by_id(pos.0).scroll(pos.1, pos.2)
  }
}

///|
fn dialog_mode(mode : String) -> Unit {
  let dialog = by_id("dialog")
  if mode == "" {
    if dialog.flag("open") {
      dialog.call("close")
    }
    return
  }
  dialog.put_data("mode", mode)
  if !dialog.flag("open") {
    dialog.call("showModal")
  }
  let target = match mode {
    "open" => dialog.find("input")
    "branches" => by_id("branch-filter")
    "branch-form" => by_id("local-name")
    "plan" => dialog.find("[data-action=sync-back], [data-action=branch-back]")
    "confirm" => dialog.find(".modal-foot [data-action=dismiss]")
    _ => return
  }
  target.call("focus")
}

///|
extern "js" fn reveal(selector : String) -> Unit =
  #| s=>document.querySelector(s)?.scrollIntoView({block:'nearest',inline:'nearest'})

///|
fn effect(name : String, text : String) -> Unit {
  match name {
    "tide" => by_id("dock").style("--reviewed", text + "%")
    "shortcut-map" => bindings.current = @shortcuts.bindings(text)
    "theme" | "accent" => @dom.root().put_data(name, text)
    "page" | "density" => body().put_data(name, text)
    "busy" => {
      body().toggle("busy", text != "")
      let msg = by_id("message")
      if msg.exists() {
        msg.set_flag("readOnly", text != "")
      }
    }
    "toast" | "error" => note(text, name == "error")
    "focus" => by_id(text).call("focus")
    "reset" => by_id(text).scroll(0.0, 0.0)
    "font" => {
      let size = @string.parse_int(text) catch { _ => 13 }
      body().style("--code-size", "\{size.max(11).min(20)}px")
      diff.width = 0.0
      adjust_diff()
    }
    "dialog" => dialog_mode(text)
    "reveal" =>
      reveal(if text == "file" { ".file.active" } else { ".log-item.active" })
    "plan-file" =>
      for row in by_id("dialog").all("[data-action=plan-file]") {
        row.toggle("active", row.data("value") == text)
      }
    "graph-focus" => reveal(".dp-graph-row.active")
    "block" => move_block(text == "next")
    _ => ()
  }
}

///|
priv struct DiffSize {
  mut frame : Int32
  mut width : Double
  mut observer : @dom.Observer?
}

///|
/// 把几何写入延到下一帧，避免反复触发 ResizeObserver。
fn schedule() -> Unit {
  @dom.cancel_frame(diff.frame)
  diff.frame = @dom.frame(adjust_diff)
}

///|
let diff : DiffSize = { frame: 0, width: 0.0, observer: None, }

///|
fn adjust_diff() -> Unit {
  let view = by_id("diff-scroll")
  if !view.exists() {
    return
  }
  let width = view.number("clientWidth")
  if view.matches(".united:not(.wrap)") {
    view.style("--view-width", "\{width}px")
  }
  let bar = by_id("split-scroll")
  if !bar.exists() {
    return
  }
  if diff.width == 0.0 {
    for item in view.all(".fragment") {
      diff.width = diff.width.max(item.number("offsetWidth"))
    }
  }
  let extra = (diff.width -
  view.find(".code-line code").number("clientWidth") +
  3.0).max(0.0)
  bar.set_flag("hidden", extra <= 0.0)
  bar.child("firstElementChild").style("width", "\{width+extra}px")
  view.style("--code-x", "\{-bar.number("scrollLeft")}px")
}

///|
fn connect_diff() -> Unit {
  guard diff.observer is Some(observer) else { return }
  observer.disconnect()
  diff.width = 0.0
  let view = by_id("diff-scroll")
  if !view.exists() {
    return
  }
  observer.observe(view)
  let bar = by_id("split-scroll")
  if bar.exists() {
    bar.on("scroll", fn(_) {
      view.style("--code-x", "\{-bar.number("scrollLeft")}px")
    })
    view.on("wheel", fn(e) {
      let x = e.number("deltaX")
      let y = e.number("deltaY")
      if !bar.flag("hidden") && (e.flag("shiftKey") || x.abs() > y.abs()) {
        e.prevent()
        let distance = if x == 0.0 { y } else { x }
        bar.set_number("scrollLeft", bar.number("scrollLeft") + distance)
      }
    })
  }
  adjust_diff()
}

///|
extern "js" fn scroll_to(view : Node, top : Double) -> Unit =
  #| (node,top)=>node.scrollTo({top,behavior:'smooth'})

///|
fn move_block(forward : Bool) -> Unit {
  let view = by_id("diff-scroll")
  if !view.exists() {
    return
  }
  let top = view.number("scrollTop")
  let mut previous = -1.0
  for item in view.all(".hunk") {
    let offset = item.number("offsetTop")
    if forward && offset > top + 3.0 {
      scroll_to(view, offset)
      return
    }
    if !forward && offset < top - 3.0 {
      previous = offset
    }
  }
  if previous >= 0.0 {
    scroll_to(view, previous)
  }
}
