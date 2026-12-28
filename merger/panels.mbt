///|
/// 弹层、双栏对比与确认。文件路径、Git 分支和消息一律通过文本节点展示。@author liy
fn Session::visible(self : Session, selector : String) -> Bool {
  !self.root.find(selector).flag("hidden")
}

///|
fn Session::hide_popup(self : Session) -> Unit {
  self.root.find("#mc-menu").set_flag("hidden", true)
  by_id("mc-prefs").set_flag("hidden", true)
}

///|
fn Session::lock(self : Session, locked : Bool) -> Unit {
  self.root.find(".mc-work").set_flag("inert", locked)
}

///|
fn Session::cancel(self : Session) -> Unit {
  self.root.find(".mc-scrim").set_flag("hidden", true)
  self.lock(false)
  by_id("mc-options").call("replaceChildren")
  (self.cm.focus)(-1, false)
}

///|
fn Session::ask(
  self : Session,
  question : String,
  detail : String,
  actions : FixedArray[Action],
) -> Unit {
  self.hide_popup()
  by_id("mc-question").put("textContent", question)
  by_id("mc-description").put("textContent", detail)
  let zone = by_id("mc-options")
  zone.call("replaceChildren")
  fn add(label : String, css : String, run : () -> Unit) -> Node {
    let btn = @dom.create("button")
    btn.put("className", "btn " + css)
    btn.put("textContent", label)
    btn.on("click", fn(_) {
      self.cancel()
      run()
    })
    zone.insert("append", btn)
    btn
  }
  let cancel = add("取消", "outlined", fn() { () })
  for item in actions {
    ignore(add(item.label, item.style, item.run))
  }
  self.lock(true)
  self.root.find(".mc-scrim").set_flag("hidden", false)
  cancel.call("focus")
}

///|
fn Session::options(self : Session) -> Unit {
  let panel = by_id("mc-prefs")
  let show = panel.flag("hidden")
  self.hide_popup()
  if !show {
    return
  }
  for field in panel.all("[data-pref]") {
    let key = field.data("pref")
    match key {
      "size" => field.put("value", self.prefs.size.to_string())
      "tab" => field.put("value", self.prefs.tab.to_string())
      _ => field.set_flag("checked", self.prefs.checked(key))
    }
  }
  panel.set_flag("hidden", false)
}

///|
fn Session::show_menu(self : Session, event : Event?) -> Unit {
  let popup = by_id("mc-menu")
  let again = event is None && !popup.flag("hidden")
  self.hide_popup()
  if again {
    return
  }
  popup.put("innerHTML", menu(self.screen(), event is Some(_)))
  popup.set_flag("hidden", false)
  let rect = self.root.rect()
  let (x, y) = match event {
    Some(e) =>
      (
        e.number("clientX") - rect.number("left"),
        e.number("clientY") - rect.number("top"),
      )
    None => (rect.number("width"), 93.0)
  }
  let left = x
    .min(rect.number("width") - popup.number("offsetWidth") - 10.0)
    .max(6.0)
  let top = y
    .min(rect.number("height") - popup.number("offsetHeight") - 8.0)
    .max(6.0)
  popup.style("left", "\{left}px")
  popup.style("top", "\{top}px")
}

///|
fn Session::preview(self : Session) -> Unit {
  self.hide_popup()
  self.versions = versions(self.data.doc, (self.cm.content)())
  by_id("mc-compare-file").put("textContent", self.data.doc.path)
  for i, id in ["mc-a", "mc-b"] {
    let dropdown = by_id(id)
    dropdown.call("replaceChildren")
    for k, version in self.versions {
      let item = @dom.create("option")
      item.put("textContent", version.label)
      item.put("value", k.to_string())
      dropdown.insert("append", item)
    }
    dropdown.put("value", i.to_string())
  }
  self.lock(true)
  self.root.find(".mc-compare").set_flag("hidden", false)
  self.draw_compare()
  self.root.find("[data-merge=back]").call("focus")
}

///|
fn Session::draw_compare(self : Session) -> Unit {
  let a = by_id("mc-a").number("selectedIndex").to_int()
  let b = by_id("mc-b").number("selectedIndex").to_int()
  if a < 0 ||
    b < 0 ||
    a >= self.versions.length() ||
    b >= self.versions.length() {
    return
  }
  (self.cm.closeCompare)()
  let node = self.root.find(".mc-comparison")
  node.call("replaceChildren")
  (self.cm.compare)(node, self.versions[a], self.versions[b])
}

///|
fn Session::close_preview(self : Session) -> Unit {
  (self.cm.closeCompare)()
  self.versions = []
  self.root.find(".mc-comparison").call("replaceChildren")
  self.lock(false)
  self.root.find(".mc-compare").set_flag("hidden", true)
  (self.cm.focus)(-1, false)
}

///|
/// Esc 先关闭最上层交互，再处理离开编辑器；窗口退出始终检查未保存内容。
fn Session::escape(self : Session) -> Bool {
  if self.visible(".mc-scrim") {
    self.cancel()
    return true
  }
  if self.visible("#mc-menu") || self.visible("#mc-prefs") {
    self.hide_popup()
    return true
  }
  if self.visible(".mc-compare") {
    self.close_preview()
    return true
  }
  for name in pane_names {
    if (self.cm.search)(name, true) {
      return true
    }
  }
  false
}

///|
fn Session::port(self : Session) -> Port {
  {
    read: fn() { self.screen() },
    slice: self.cm.slice,
    patch: fn(value, edits, reset) {
      (self.cm.patch)(value, edits, reset)
      self.refresh()
    },
    focus: fn(index, cursor) {
      self.active = index
      let value = (self.cm.value)()
      if cursor && index >= 0 && index < value.groups.length() {
        (self.cm.focus)(value.groups[index].from, false)
      }
      self.refresh()
      if value.full {
        (self.cm.focus)(-1, false)
      } else {
        self.reveal()
      }
    },
    ask: fn(question, detail, actions) { self.ask(question, detail, actions) },
    notice: fn(message, error) { self.info(message, error) },
    send: fn(key, arg, exit) {
      if self.sending {
        return
      }
      self.exit_after = exit
      if key != "merge-discard" {
        self.sending = true
        self.lock(true)
        self.info(
          if key == "merge-save" {
            "正在保存本机草稿…"
          } else {
            "正在核对文件并暂存…"
          },
          false,
        )
      }
      (self.send)(key, arg)
    },
    travel: fn(back) {
      let changed = (self.cm.travel)(back)
      if changed {
        self.refresh()
      }
      changed
    },
    toggle: fn(key) {
      let prefs = self.prefs
      if key == "sync" {
        prefs.sync = !prefs.sync
      } else {
        prefs.filter = !prefs.filter
      }
      prefs.persist()
      self.refresh()
      if key == "sync" && prefs.sync {
        self.sync("result")
      }
      prefs.checked(key)
    },
  }
}

///|
fn Session::failure(self : Session, message : String) -> Unit {
  self.sending = false
  self.exit_after = false
  self.lock(false)
  self.info(message, true)
  self.ask(
    "未能完成操作",
    message + " 编辑内容仍在，可以继续修改或复制。",
    [action("选中合并结果", fn() { (self.cm.focus)(0, true) })],
  )
}

///|
fn Session::run(
  self : Session,
  key : String,
  index~ : Int32 = -1,
  event~ : Event? = None,
) -> Unit {
  if !self.attached || self.sending || @dom.body().matches(".busy") {
    return
  }
  if key == "exit" {
    self.hide_popup()
    if self.visible(".mc-compare") {
      self.close_preview()
    }
    if self.visible(".mc-scrim") {
      self.cancel()
    }
  } else if key == "leave" && self.escape() {
    return
  }
  if self.visible(".mc-scrim") {
    return
  }
  if key == "back" {
    self.close_preview()
    return
  }
  if self.visible(".mc-compare") {
    return
  }
  if key == "settings" {
    self.options()
    return
  }
  if key == "more" {
    self.show_menu(None)
    return
  }
  self.hide_popup()
  if index >= 0 && index < (self.cm.value)().groups.length() {
    self.active = index
    self.refresh()
  }
  match key {
    "context" => self.show_menu(event)
    "search" | "replace" => {
      let target = if key == "replace" { "result" } else { self.last_focus }
      for name in pane_names {
        if name != target {
          ignore((self.cm.search)(name, true))
        }
      }
      ignore((self.cm.search)(target, false))
      if key == "replace" {
        self.root.find("#mc-find-result input[name=replace]").call("focus")
      }
    }
    "compare" => self.preview()
    "reset-prefs" => {
      self.prefs.reset()
      self.configure()
      self.refresh()
    }
    _ => command(self.port(), key)
  }
}
