///|
/// 在 WebView2 内部移动变更，不启动系统文件拖放，也不接收外部路径。@author liy
priv struct ListDrag {
  mut source : Node?
  mut pointer : Double
  mut x : Double
  mut y : Double
  mut active : Bool
  mut over : Node?
  badge : Node
}

///|
let drag : ListDrag = {
  source: None,
  pointer: -1.0,
  x: 0.0,
  y: 0.0,
  active: false,
  over: None,
  badge: @dom.create("div"),
}

///|
/// 捕获指针后 event.target 是文件树，按窗口坐标查找鼠标实际指向的列表标题。
extern "js" fn list_hit(e : Event) -> Node =
  #| e=>document.elementFromPoint(e.clientX,e.clientY)?.closest("[data-cl-target]")

///|
extern "js" fn release_drag(tree : Node, pointer : Double) -> Unit =
  #| (tree,id)=>{if(tree.hasPointerCapture?.(id)){tree.releasePointerCapture(id)}}

///|
fn clear_drag_target() -> Unit {
  if drag.over is Some(old) {
    old.toggle("cl-over", false)
    drag.over = None
  }
}

///|
fn cancel_list_drag() -> Unit {
  drag.source = None
  if drag.active {
    drag.active = false
    clear_drag_target()
    drag.badge.call("remove")
    let tree = by_id("explorer")
    tree.toggle("cl-dragging", false)
    release_drag(tree, drag.pointer)
  }
}

///|
fn move_list_pointer(e : Event) -> Unit {
  guard drag.source is Some(item) && e.number("pointerId") == drag.pointer else {
    return
  }
  let tree = by_id("explorer")
  if e.number("buttons") != 1.0 || !tree.contains(item) {
    cancel_list_drag()
    return
  }
  let x = e.number("clientX")
  let y = e.number("clientY")
  if !drag.active {
    // 超过五像素才捕获，轻微手抖仍按普通点击或 Ctrl 多选处理。
    let dx = x - drag.x
    let dy = y - drag.y
    if dx * dx + dy * dy < 25.0 {
      return
    }
    capture(tree, drag.pointer)
    drag.active = true
    tree.toggle("cl-dragging", true)
    body().insert("append", drag.badge)
  }
  e.prevent()
  drag.badge.style("transform", "translate(\{x+14.0}px,\{y+14.0}px)")
  let dest = list_hit(e)
  if drag.over is Some(old) && old.same(dest) {
    return
  }
  clear_drag_target()
  if dest.exists() && tree.contains(dest) {
    drag.over = Some(dest)
    dest.toggle("cl-over", true)
    drag.badge.put("textContent", "移至 " + dest.find("b").str("textContent"))
  } else {
    drag.badge.put("textContent", "拖到变更列表标题")
  }
}

///|
fn bind_list_drag() -> Unit {
  let tree = by_id("explorer")
  drag.badge.attr("class", "cl-drag-badge")
  tree.on("pointerdown", fn(e) {
    if e.number("button") != 0.0 || e.str("pointerType") == "touch" {
      return
    }
    cancel_list_drag()
    let item = e.target().closest("[data-cl-source]")
    if item.exists() && !by_id("dialog").flag("open") {
      drag.source = Some(item)
      drag.pointer = e.number("pointerId")
      drag.x = e.number("clientX")
      drag.y = e.number("clientY")
    }
  })
  @dom.on_document("pointermove", move_list_pointer)
  @dom.on_document("pointerup", fn(e) {
    guard drag.source is Some(item) && e.number("pointerId") == drag.pointer else {
      return
    }
    let moving = drag.active
    cancel_list_drag()
    if !moving || e.number("button") != 0.0 || !tree.contains(item) {
      return
    }
    let dest = list_hit(e)
    if !dest.exists() || !tree.contains(dest) {
      return
    }
    let nul = String::make(1, (0).unsafe_to_char())
    send(
      "cl-drop",
      value=[item.data("action"), item.data("value"), dest.data("clTarget")].join(
        nul,
      ),
    )
  })
  for key in ["pointercancel", "lostpointercapture"] {
    @dom.on_document(key, fn(e) {
      if e.number("pointerId") == drag.pointer {
        cancel_list_drag()
      }
    })
  }
  @dom.on_window("blur", fn(_) { cancel_list_drag() })
}
