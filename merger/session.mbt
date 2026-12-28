///|
/// 每次打开一个文件创建独立会话。CodeMirror 仅提供编辑、几何测量和绘制接口。@author liy
using @dom {type Node, type Event, by_id}

///|
pub(all) struct Input {
  doc : FileInfo
  pieces : FixedArray[@gitcore.MergeBlock]
  remaining : Int32
  dark : Bool
}

///|
pub(all) struct Adapter {
  value : () -> Decisions
  dirty : () -> Bool
  content : () -> String
  size : () -> Int32
  cursor : () -> FixedArray[Int32]
  depth : (Bool) -> Int32
  travel : (Bool) -> Bool
  patch : (Decisions, FixedArray[Edit], Bool) -> Unit
  slice : (Int32, Int32) -> String
  focus : (Int32, Bool) -> Unit
  scroll : (String) -> Node
  position : (String, Int32, Bool) -> Double
  measure : () -> Bool
  paint : (Int32) -> Unit
  configure : () -> Unit
  compare : (Node, Version, Version) -> Unit
  closeCompare : () -> Unit
  search : (String, Bool) -> Bool
  destroy : () -> Unit
}

///|
pub(all) struct Events {
  change : (String, String, Bool, Bool, Int32) -> Unit
  context : (String, Int32, Event) -> Unit
}

///|
pub(all) struct Controls {
  run : (String) -> Unit
  data : (String) -> String
  failure : (String) -> Unit
  destroy : () -> Unit
}

///|
priv struct Session {
  root : Node
  data : Input
  prefs : Preferences
  cm : Adapter
  send : (String, String) -> Unit
  observer : @dom.Observer
  mut active : Int32
  mut attached : Bool
  mut sending : Bool
  mut exit_after : Bool
  mut last_focus : String
  mut dirty_state : String
  mut message : String
  mut needs_paint : Bool
  mut update_frame : Int32
  mut reveal_frame : Int32
  mut lane_frame : Int32
  mut map_key : String
  mut versions : FixedArray[Version]
  previous : Map[String, String]
  scrolls : Map[String, (Double, Double)]
  mut detach : () -> Unit
}

///|
extern "js" fn editor_state(state : String) -> Unit =
  #| s=>window.diffpine.editorState(s)

///|
extern "js" fn capture_keys(handle : (Event) -> Unit) -> () -> Unit =
  #| f=>{document.addEventListener('keydown',f,true);return ()=>document.removeEventListener('keydown',f,true)}

///|
fn Session::screen(self : Session) -> Screen {
  {
    value: (self.cm.value)(),
    active: self.active,
    dirty: (self.cm.dirty)(),
    size: (self.cm.size)(),
    prefs: self.prefs,
    doc: self.data.doc,
    pieces: self.data.pieces,
    remaining: self.data.remaining,
  }
}

///|
fn Session::control(self : Session, name : String) -> Node {
  self.root.find(".mc-work [data-merge=\"\{name}\"]")
}

///|
fn text(id : String, content : String) -> Unit {
  let n = by_id("mc-" + id)
  n.put("textContent", content)
  n.put("title", content)
}

///|
fn Session::info(self : Session, message : String, error : Bool) -> Unit {
  self.message = message
  text("message", if message == "" { hint((self.cm.value)()) } else { message })
  by_id("mc-message").toggle("is-error", error)
}

///|
fn Session::cursor(self : Session) -> Unit {
  let pos = (self.cm.cursor)()
  text("cursor", "行 \{pos[0]}　列 \{pos[1]}")
}

///|
fn Session::refresh(self : Session) -> Unit {
  self.needs_paint = false
  let screen = self.screen()
  let bar = toolbar(screen)
  // 复用工具栏的同一次计算，避免撤销、重做或整份编辑后进度与待办不一致。
  let ring = by_id("mc-ring")
  ring.attr("aria-valuenow", bar.percent.to_string())
  ring.style("--resolved", "\{bar.percent}%")
  ring.toggle("ok", bar.ready)
  text("count", bar.count)
  text("index", bar.index)
  text("status", bar.status)
  text("result-note", bar.description)
  by_id("mc-count").toggle("ok", bar.ready)
  self.control("undo").set_flag("disabled", (self.cm.depth)(true) == 0)
  self.control("redo").set_flag("disabled", (self.cm.depth)(false) == 0)
  for
    key in [
      "smart", "bulk", "filter", "next", "prev", "locate", "left", "lr", "right",
      "reset", "base", "manual", "apply",
    ] {
    self
    .control(key)
    .set_flag("disabled", bar.disabled.iter().any(x => x == key))
  }
  self.control("smart").toggle("can-merge", bar.smart)
  for key in ["filter", "sync"] {
    let enabled = self.prefs.checked(key)
    let btn = self.control(key)
    btn.toggle("active", enabled)
    btn.attr("aria-pressed", enabled.to_string())
  }
  for pair in [("manual", bar.manual), ("apply", bar.apply)] {
    let btn = self.control(pair.0)
    btn.find("span").put("textContent", pair.1)
    btn.attr("aria-label", pair.1)
  }
  self
  .control("apply")
  .put(
    "title",
    if bar.ready {
      "备份、写入并暂存 · Ctrl+Enter"
    } else {
      "还有未确认的区块"
    },
  )
  self.map_key = ""
  (self.cm.paint)(self.active)
  self.schedule()
  self.cursor()
  self.info(self.message, false)
}

///|
/// CodeMirror 会在滚动和重绘期间同步触发通知，仅把更新推迟一次，不在更新监听器中递归派发。
fn Session::changed(
  self : Session,
  reason : String,
  name : String,
  focused : Bool,
  moved : Bool,
  pos : Int32,
) -> Unit {
  if !self.attached || self.sending {
    return
  }
  if reason == "layout" {
    self.schedule()
    return
  }
  if focused {
    self.last_focus = name
  }
  let value = (self.cm.value)()
  if reason == "change" {
    if value.full {
      self.active = 0
    } else if moved && focused {
      let i = locate(value, "result", pos)
      if i >= 0 {
        self.active = i
      }
    }
    self.needs_paint = true
    self.message = ""
    let state = if (self.cm.dirty)() { "dirty" } else { "clean" }
    if self.dirty_state != state {
      self.dirty_state = state
      editor_state(state)
    }
  } else if moved && !value.full {
    let i = locate(value, name, pos)
    if i >= 0 && self.active != i {
      self.active = i
      self.needs_paint = true
    }
  }
  if self.update_frame == 0 {
    self.update_frame = @dom.frame(fn() {
      self.update_frame = 0
      if !self.attached {
        return
      }
      if self.needs_paint {
        self.refresh()
      } else {
        self.cursor()
      }
    })
  }
}

///|
fn locate(value : Decisions, name : String, pos : Int32) -> Int32 {
  for i, g in value.groups {
    let (a, b) = match name {
      "left" => (g.leftFrom, g.leftTo)
      "right" => (g.rightFrom, g.rightTo)
      _ => (g.from, g.to)
    }
    if a <= pos && (pos < b || (a == b && pos == a)) {
      return i
    }
  }
  -1
}

///|
fn Session::key(self : Session, e : Event) -> Unit {
  if !self.attached ||
    !self.root.flag("isConnected") ||
    e.flag("isComposing") ||
    e.number("keyCode") == 229.0 {
    return
  }
  if self.sending {
    e.prevent()
    e.stop()
    return
  }
  let key = e.str("key").to_lower()
  let cmd = if key == "escape" && !e.target().closest(".cm-panel").exists() {
    "leave"
  } else {
    if self.visible(".mc-scrim") ||
      self.visible(".mc-compare") ||
      e.target().closest("input,select,textarea").exists() {
      return
    }
    shortcut(
      key,
      e.flag("ctrlKey") || e.flag("metaKey"),
      e.flag("shiftKey"),
      e.flag("altKey"),
    )
  }
  if cmd != "" {
    e.prevent()
    e.stop()
    self.run(cmd)
  }
}

///|
fn Session::bind(self : Session) -> Unit {
  let doc = self.data.doc
  text("filename", @gitcore.filename(doc.path))
  text("path", @gitcore.dirname(doc.path))
  text(
    "encoding",
    (if doc.bom { "UTF-8 BOM" } else { "UTF-8" }) + " · " + doc.eol,
  )
  for side in ["left", "right"] {
    let (name, exists, branch, id) = if side == "left" {
      ("本地", doc.leftExists, doc.leftName, doc.leftId)
    } else {
      ("传入", doc.rightExists, doc.rightName, doc.rightId)
    }
    let label = by_id("mc-" + side + "-label")
    label.put("textContent", if exists { branch } else { "此侧已删除" })
    label.put("title", branch + " " + id)
    let btn = self.control("take-" + side)
    btn.attr(
      "aria-label",
      if exists {
        "整份采用" + name
      } else {
        "按" + name + "删除文件"
      },
    )
    if !exists {
      btn.put("textContent", "按此删除")
      btn.toggle("danger-text", true)
    }
  }
  self.root
  .find(".mc-right .mc-pane-label b")
  .put("textContent", if doc.remoteSource { "远端" } else { "传入" })
  // 监听绑定到本次挂载的子节点，销毁后不会在常驻根节点上积累事件。
  for selector in [".mc-work", "#mc-prefs", "#mc-menu", ".mc-compare"] {
    self.root
    .find(selector)
    .on("click", fn(e) {
      let btn = e.target().closest("button[data-merge]")
      if !btn.exists() || btn.flag("disabled") || !self.root.contains(btn) {
        return
      }
      let index = @string.parse_int(btn.closest("[data-block]").data("block")) catch {
        _ => -1
      }
      self.run(btn.data("merge"), index~)
    })
  }
  self.root
  .find(".mc-work")
  .on("pointerdown", fn(e) {
    if !e.target().closest("[data-merge=more],[data-merge=settings]").exists() {
      self.hide_popup()
    }
  })
  by_id("mc-prefs").on("change", fn(e) {
    self.prefs.read_field(e.target())
    self.configure()
    self.refresh()
  })
  for id in ["mc-a", "mc-b"] {
    by_id(id).on("change", fn(_) { self.draw_compare() })
  }
  self.detach = capture_keys(fn(e) { self.key(e) })
  self.bind_grips()
}

///|
fn Session::destroy(self : Session) -> Unit {
  self.attached = false
  (self.detach)()
  for id in [self.update_frame, self.reveal_frame, self.lane_frame] {
    @dom.cancel_frame(id)
  }
  self.observer.disconnect()
  (self.cm.closeCompare)()
  (self.cm.destroy)()
  editor_state(if self.exit_after { "exit" } else { "clean" })
  self.root.call("replaceChildren")
}

///|
/// 初始化时先创建编辑器，等 DOM、滚动监听和状态均齐备后再处理首次定位。
#export_name("openEditor")
pub fn open_editor(
  data : Input,
  send : (String, String) -> Unit,
  create : (Input, Document, Preferences, Events) -> Adapter,
) -> Controls {
  let root = by_id("merge-root")
  root.put("innerHTML", layout())
  root.attr("aria-label", "三栏合并编辑器")
  let prefs = preferences(false)
  let base = assemble(data.pieces, prefs.auto)
  let doc = data.doc
  let restored = if doc.draft == "" {
    None
  } else {
    restore(doc.version, doc.draft, base)
  }
  let initial = restored.unwrap_or(base)
  let mut owner : Session? = None
  let events : Events = {
    change: fn(reason, name, focused, moved, pos) {
      if owner is Some(s) {
        s.changed(reason, name, focused, moved, pos)
      }
    },
    context: fn(name, pos, e) {
      guard owner is Some(s) else { return }
      let value = (s.cm.value)()
      if value.full {
        return
      }
      let index = locate(value, name, pos)
      if index >= 0 {
        e.prevent()
        s.run("context", index~, event=Some(e))
      }
    },
  }
  let cm = create(data, initial, prefs, events)
  let observer = @dom.resize(fn() { if owner is Some(s) { s.schedule() } })
  let s : Session = {
    root,
    data,
    prefs,
    cm,
    send,
    observer,
    active: initial.active,
    attached: true,
    sending: false,
    exit_after: false,
    last_focus: "result",
    dirty_state: "",
    message: "",
    needs_paint: false,
    update_frame: 0,
    reveal_frame: 0,
    lane_frame: 0,
    map_key: "",
    versions: [],
    previous: Map([]),
    scrolls: Map([]),
    detach: fn() { () },
  }
  owner = Some(s)
  s.bind()
  s.refresh()
  s.info(
    if restored is Some(_) {
      "已恢复本机草稿"
    } else if doc.draft != "" {
      "草稿无法还原，可从原始版本重新合并。"
    } else if doc.note != "" {
      doc.note
    } else if doc.present && !doc.marked {
      "工作区已有无标记版本，可在更多菜单载入。"
    } else {
      ""
    },
    false,
  )
  s.reveal_frame = @dom.frame(fn() {
    if s.attached && root.flag("isConnected") {
      s.reveal()
    }
  })
  {
    run: fn(key) { s.run(key) },
    data: fn(kind) {
      if kind == "draft" {
        draft_text(doc.version, (cm.content)(), (cm.value)(), s.active)
      } else {
        (cm.content)()
      }
    },
    failure: fn(message) { s.failure(message) },
    destroy: fn() {
      owner = None
      s.destroy()
    },
  }
}
