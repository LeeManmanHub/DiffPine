///|
/// 分隔线、联动滚动和可视区操作带。实际文本高度由编辑器适配器测量。@author liy
let pane_names : ReadOnlyArray[String] = ["left", "result", "right"]

///|
fn Session::scroll(
  self : Session,
  name : String,
  y : Double,
  x~ : Double? = None,
) -> Unit {
  let node = (self.cm.scroll)(name)
  node.set_number("scrollTop", y)
  if x is Some(left) {
    node.set_number("scrollLeft", left)
  }
  self.scrolls[name] = (node.number("scrollTop"), node.number("scrollLeft"))
}

///|
fn Session::sync(self : Session, source : String) -> Unit {
  let origin = (self.cm.scroll)(source)
  let full = (self.cm.value)().full
  for name in pane_names {
    if name == source {
      continue
    }
    let mut y = origin.number("scrollTop")
    if full {
      let range = (origin.number("scrollHeight") - origin.number("clientHeight")).max(
        1.0,
      )
      let dest = (self.cm.scroll)(name)
      y = y /
        range *
        (dest.number("scrollHeight") - dest.number("clientHeight")).max(0.0)
    }
    self.scroll(name, y, x=Some(origin.number("scrollLeft")))
  }
}

///|
extern "js" fn capture(node : Node, id : Double) -> Unit =
  #| (node,id)=>node.setPointerCapture(id)

///|
extern "js" fn dragging(node : Node, id : Double) -> Bool =
  #| (node,id)=>node.hasPointerCapture(id)

///|
fn Session::bind_grips(self : Session) -> Unit {
  self.resize()
  for name in pane_names {
    let node = (self.cm.scroll)(name)
    node.on("scroll", fn(_) {
      if !self.attached {
        return
      }
      let suppressed = match self.scrolls.get(name) {
        Some((y, x)) =>
          (node.number("scrollTop") - y).abs() <= 1.0 &&
          (node.number("scrollLeft") - x).abs() <= 1.0
        None => false
      }
      if self.prefs.sync && !suppressed {
        self.sync(name)
      }
      self.schedule()
    })
  }
  let grid = self.root.find(".mc-split")
  self.observer.observe(grid)
  let prefs = self.prefs
  for grip in grid.all("[data-resize]") {
    let lhs = grip.data("resize") == "left"
    let sign = if lhs { 1.0 } else { -1.0 }
    let mut start = 0.0
    let mut base = 0.0
    fn width() -> Double {
      if lhs {
        prefs.left
      } else {
        prefs.right
      }
    }
    fn adjust(next : Double) -> Unit {
      let other = if lhs { prefs.right } else { prefs.left }
      let size = next.min(50.0).min(80.0 - other).max(18.0)
      if lhs {
        prefs.left = size
      } else {
        prefs.right = size
      }
      self.resize()
    }
    grip.on("pointerdown", fn(e) {
      if e.number("button") != 0.0 {
        return
      }
      start = e.number("clientX")
      base = width()
      capture(grip, e.number("pointerId"))
    })
    grip.on("pointermove", fn(e) {
      if dragging(grip, e.number("pointerId")) {
        adjust(
          base +
          sign *
          (e.number("clientX") - start) *
          100.0 /
          grid.number("clientWidth").max(1.0),
        )
      }
    })
    grip.on("lostpointercapture", fn(_) { prefs.persist() })
    grip.on("dblclick", fn(_) {
      prefs.left = 32.0
      prefs.right = 32.0
      self.resize()
      prefs.persist()
    })
    grip.on("keydown", fn(e) {
      let key = e.str("key")
      if key == "ArrowLeft" || key == "ArrowRight" {
        e.prevent()
        adjust(width() + sign * (if key == "ArrowRight" { 2.0 } else { -2.0 }))
        prefs.persist()
      }
    })
  }
}

///|
fn Session::resize(self : Session) -> Unit {
  let p = self.prefs
  p.line = p.size + 9
  self.root.style("--mc-size", "\{p.size}px")
  self.root.style("--mc-line", "\{p.line}px")
  self.root.style("--mc-left", "\{p.left}fr")
  self.root.style("--mc-right", "\{p.right}fr")
  self.root.style("--mc-center", "\{100.0-p.left-p.right}fr")
  self.map_key = ""
  self.schedule()
}

///|
fn Session::configure(self : Session) -> Unit {
  self.resize()
  (self.cm.configure)()
  self.prefs.persist()
}

///|
fn Session::reveal(self : Session) -> Unit {
  let value = (self.cm.value)()
  if value.full || self.active < 0 || self.active >= value.groups.length() {
    return
  }
  for name in pane_names {
    let top = (self.cm.position)(name, self.active, false)
    let offset = ((self.cm.scroll)(name).number("clientHeight") * 0.3).min(
      140.0,
    )
    self.scroll(name, top - offset)
  }
  self.schedule()
}

///|
/// 同一帧多个滚动或折行事件只触发一次测量，重算后以中间结果为滚动基准。
fn Session::schedule(self : Session) -> Unit {
  if !self.attached || self.lane_frame != 0 {
    return
  }
  self.lane_frame = @dom.frame(fn() {
    self.lane_frame = 0
    if !self.attached {
      return
    }
    let value = (self.cm.value)()
    if !value.full && (self.cm.measure)() {
      (self.cm.paint)(self.active)
      if self.prefs.sync {
        self.sync("result")
      }
      self.map_key = ""
    }
    self.fill_lanes(value)
  })
}

///|
fn Session::fill_lanes(self : Session, value : Decisions) -> Unit {
  let panel = self.root.find(".mc-map")
  let height = panel.number("clientHeight").to_int()
  let content = (self.cm.scroll)("result").number("scrollHeight").to_int()
  let key = "\{height}/\{content}/\{self.active}/\{value.full}"
  if self.map_key != key {
    self.map_key = key
    let html = overview(value, self.active, height, content, i => {
      (self.cm.position)("result", i, true)
    })
    panel.put("innerHTML", html)
  }
  for name in ["left", "right"] {
    let el = (self.cm.scroll)(name)
    let h = el.number("clientHeight")
    let html = arrows(
      value,
      name,
      self.active,
      el.number("scrollTop"),
      if h > 0.0 {
        h
      } else {
        900.0
      },
      i => (self.cm.position)(name, i, false),
    )
    if self.previous.get(name) != Some(html) {
      by_id("mc-" + name + "-lane").put("innerHTML", html)
      self.previous[name] = html
    }
  }
}
