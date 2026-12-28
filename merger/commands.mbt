///|
/// 合并会话只依赖这些可替换的编辑器端口，按钮和快捷键走同一条决策路径。@author liy
pub(all) struct Port {
  read : () -> Screen
  slice : (Int32, Int32) -> String
  patch : (Decisions, FixedArray[Edit], Bool) -> Unit
  focus : (Int32, Bool) -> Unit
  ask : (String, String, FixedArray[Action]) -> Unit
  notice : (String, Bool) -> Unit
  send : (String, String, Bool) -> Unit
  travel : (Bool) -> Bool
  toggle : (String) -> Bool
}

///|
pub(all) struct Screen {
  value : Decisions
  active : Int32
  dirty : Bool
  size : Int32
  prefs : Preferences
  doc : FileInfo
  pieces : FixedArray[@gitcore.MergeBlock]
  remaining : Int32
}

///|
pub(all) struct FileInfo {
  path : String
  version : String
  draft : String
  note : String
  bom : Bool
  eol : String
  remoteSource : Bool
  leftId : String
  rightId : String
  marked : Bool
  working : String
  present : Bool
  leftExists : Bool
  rightExists : Bool
  leftName : String
  rightName : String
  baseExists : Bool
  ancestor : String
  left : String
  right : String
}

///|
#derive(ToJson)
pub(all) struct Preferences {
  mut advance : Bool
  mut filter : Bool
  mut sync : Bool
  mut auto : Bool
  mut syntax : Bool
  mut numbers : Bool
  mut wrap : Bool
  mut spaces : Bool
  mut words : Bool
  mut size : Int32
  mut tab : Int32
  mut line : Int32
  mut left : Double
  mut right : Double
}

///|
pub(all) struct Action {
  label : String
  style : String
  run : () -> Unit
}

///|
fn action(
  label : String,
  run : () -> Unit,
  style~ : String = "primary",
) -> Action {
  { label, style, run, }
}

///|
fn Screen::current(self : Screen) -> Group? {
  if self.active < 0 || self.active >= self.value.groups.length() {
    None
  } else {
    Some(self.value.groups[self.active])
  }
}

///|
fn Decisions::ready(self : Decisions) -> Bool {
  if self.full {
    self.confirmed
  } else {
    !self.groups.iter().any(pending)
  }
}

///|
/// 跳过已解决的块。最后一块处理完后仍可循环查看全部结果。
fn Port::go(self : Port, dir : Int32, filter : Bool) -> Unit {
  let screen = (self.read)()
  if screen.value.full {
    return
  }
  let groups = screen.value.groups
  let only_pending = filter && groups.iter().any(pending)
  let n = groups.length()
  for k in 1..<(n + 1) {
    let i = (screen.active + dir * k + n) % n
    if !only_pending || pending(groups[i]) {
      (self.focus)(i, true)
      break
    }
  }
}

///|
fn Port::choose(
  self : Port,
  screen : Screen,
  mode : (Group) -> String,
  advance : Bool,
) -> Unit {
  let patch = choose_patch(screen.value, mode, self.slice)
  if !patch.changed {
    return
  }
  (self.patch)(patch.value, patch.changes, false)
  let next = (self.read)()
  if advance &&
    !next.value.ready() &&
    next.current() is Some(item) &&
    !pending(item) {
    self.go(1, true)
  }
}

///|
/// 已经手改的内容不能被箭头直接替换，跨区编辑需要单独确认整份代码。
fn Port::change(self : Port, screen : Screen, key : String) -> Unit {
  let value = screen.value
  if value.full {
    if key == "manual" && !value.confirmed {
      (self.ask)(
        "确认整份手动修改",
        "所有区块都将标为已处理。请特别检查两侧独有的修改。",
        [
          action("确认整份结果", fn() {
            (self.patch)({ ..value, confirmed: true, }, [], false)
          }),
        ],
      )
    }
    return
  }
  guard screen.current() is Some(group) else { return }
  let run = fn() {
    self.choose(
      screen,
      g => if g.index == group.index { key } else { "" },
      screen.prefs.advance,
    )
  }
  if key == "manual" && group.status != "edited" {
    (self.ask)(
      "确认当前块内容",
      "按中间栏当前内容标为已解决。未修改的冲突块会保留共同祖先版本。",
      [action("确认当前块", run)],
    )
  } else if key != "manual" &&
    (group.status == "edited" || group.status == "manual") {
    (self.ask)(
      "替换本块的手动修改",
      "本块手改将被所选操作替换，可通过撤销恢复。",
      [action("替换本块", run)],
    )
  } else {
    run()
  }
}

///|
/// 菜单可用状态和批量实际操作使用相同的选择函数，忽略已决策或未确认的块。
fn bulk_mode(group : Group, key : String) -> String {
  if key == "bulk-edited" {
    return if group.status == "edited" { "manual" } else { "" }
  }
  if group.status != "wait" {
    return ""
  }
  if key == "bulk-smart" {
    return if group.suggestion != "" { "smart" } else { "" }
  }
  let single = group.kind == "left" || group.kind == "right"
  if single && (key == "bulk" || key == "bulk-" + group.kind) {
    "apply"
  } else {
    ""
  }
}

///|
fn Port::bulk(self : Port, screen : Screen, key : String) -> Unit {
  if screen.value.full {
    return
  }
  let mode = fn(group) { bulk_mode(group, key) }
  let count = screen.value.groups.iter().filter(g => mode(g) != "").count()
  if count == 0 {
    return
  }
  let run = fn() {
    self.choose(screen, mode, true)
    (self.notice)("已处理 \{count} 处，可按 Ctrl+Z 撤销。", false)
  }
  if key == "bulk-smart" || key == "bulk-edited" {
    let question = if key == "bulk-smart" {
      "合并所有简单冲突"
    } else {
      "确认已手改的区块"
    }
    (self.ask)(
      question,
      "将处理 \{count} 处，请在应用文件前核对结果。",
      [action("继续", run)],
    )
  } else {
    run()
  }
}

///|
fn Port::restart(self : Port, screen : Screen, key : String) -> Unit {
  let disk = key == "working"
  let question = if disk {
    "从磁盘载入当前文件"
  } else if key == "rebuild" {
    "重新合入非冲突改动"
  } else {
    "从共同祖先重新开始"
  }
  let note = if disk {
    "载入后请直接手改并确认整份结果。文件中的 Git 冲突标记需自行清理。"
  } else {
    "所有区块选择将重置，仍可撤销。"
  }
  let run = fn() {
    let target : Document = if disk {
      {
        value: { ..screen.value, full: true, confirmed: false, },
        result: screen.doc.working,
        active: 0,
      }
    } else {
      assemble(screen.pieces, key == "rebuild")
    }
    (self.patch)(
      target.value,
      [{ from: 0, to: screen.size, insert: target.result, }],
      true,
    )
    (self.focus)(target.active, false)
  }
  (self.ask)(question, note + " 当前操作不会写入工作区。", [
    action(if disk { "载入文件" } else { "重新开始" }, run),
  ])
}

///|
/// 写入确认区分删除、清空、中间结果和整份采用，只有确认后才通知本机。
fn Port::apply(self : Port, screen : Screen, kind : String) -> Unit {
  let manual = kind == "manual"
  if manual && !screen.value.ready() {
    (self.notice)("请先处理并确认剩余区块。", true)
    return
  }
  let remove = (kind == "left" && !screen.doc.leftExists) ||
    (kind == "right" && !screen.doc.rightExists)
  let side = if kind == "left" { "本地" } else { "传入" }
  let empty = manual && screen.size == 0
  let (question, detail) = if remove {
    (
      "确认删除此文件",
      side +
      "一侧没有此文件，将删除工作区文件并暂存删除。",
    )
  } else if empty {
    (
      "将文件内容清空", "结果为空。将保留一个空文件并暂存。",
    )
  } else if manual {
    ("应用合并结果", "将写入中间栏内容，只暂存此文件。")
  } else {
    (
      "整份采用" + side + "版本",
      "将用" +
      side +
      "整份文件替换当前内容，另一侧的非冲突改动和中间栏手改也会被替换。",
    )
  }
  let next = if remove {
    "删除并暂存"
  } else if screen.remaining > 1 {
    "暂存并继续"
  } else {
    "确认暂存"
  }
  let confirm = action(
    next,
    fn() { (self.send)("merge-apply", kind + "-next", false) },
    style=if remove || empty { "danger" } else { "primary" },
  )
  let actions : FixedArray[Action] = if screen.remaining > 1 && !remove {
    [
      action(
        "应用并返回列表",
        fn() { (self.send)("merge-apply", kind + "-list", false) },
        style="outlined",
      ),
      confirm,
    ]
  } else {
    [confirm]
  }
  (self.ask)(
    question,
    screen.doc.path +
    "\n\n" +
    detail +
    " 原文件会先备份，不会自动提交。",
    actions,
  )
}

///|
fn Port::leave(self : Port, screen : Screen, exit : Bool) -> Unit {
  let discard = fn() { (self.send)("merge-discard", "", exit) }
  let save = fn() { (self.send)("merge-save", "", exit) }
  if !screen.dirty {
    discard()
    return
  }
  (self.ask)(
    if exit {
      "退出 DiffPine 前保存合并草稿吗？"
    } else {
      "保留未应用的修改吗？"
    },
    "保存草稿后可在这台电脑上继续处理。放弃本次操作会保留原有草稿。",
    [
      action(
        if exit {
          "放弃并退出"
        } else {
          "放弃本次修改"
        },
        discard,
        style="danger-text",
      ),
      action(if exit { "保存并退出" } else { "保存草稿" }, save),
    ],
  )
}

///|
/// CodeMirror 负责对文本和状态执行同一笔历史事务。恢复后定位实际变化的块。
fn Port::travel_to(self : Port, screen : Screen, back : Bool) -> Unit {
  if !(self.travel)(back) {
    return
  }
  let restored = (self.read)()
  if restored.value.full {
    return
  }
  let previous = screen.value.groups
  for i, item in restored.value.groups {
    if i >= previous.length() || item.status != previous[i].status {
      (self.focus)(i, false)
      return
    }
  }
}

///|
#export_name("command")
pub fn command(port : Port, key : String) -> Unit {
  let screen = (port.read)()
  match key {
    "left"
    | "right"
    | "lr"
    | "rl"
    | "manual"
    | "skipLeft"
    | "skipRight"
    | "base"
    | "smart"
    | "reset" => port.change(screen, key)
    "bulk" | "bulk-left" | "bulk-right" | "bulk-smart" | "bulk-edited" =>
      port.bulk(screen, key)
    "working" | "rebuild" | "restart" => port.restart(screen, key)
    "prev" | "next" =>
      port.go(if key == "next" { 1 } else { -1 }, screen.prefs.filter)
    "locate" =>
      if !screen.value.full && screen.current() is Some(_) {
        (port.focus)(screen.active, true)
      }
    "undo" | "redo" => port.travel_to(screen, key == "undo")
    "leave" | "exit" => port.leave(screen, key == "exit")
    "save" => (port.send)("merge-save", "", false)
    "apply" => port.apply(screen, "manual")
    "take-left" | "take-right" => port.apply(screen, key[5:].to_owned())
    "sync" | "filter" => {
      let enabled = (port.toggle)(key)
      if key == "filter" &&
        enabled &&
        screen.current() is Some(item) &&
        !pending(item) &&
        !screen.value.ready() {
        port.go(1, true)
      }
    }
    _ => ()
  }
}

///|
#export_name("shortcut")
pub fn shortcut(key : String, ctrl : Bool, shift : Bool, alt : Bool) -> String {
  if key == "f7" {
    return if shift { "prev" } else { "next" }
  }
  if ctrl {
    match key {
      "s" => "save"
      "enter" => "apply"
      "y" => "redo"
      "z" => if shift { "redo" } else { "undo" }
      "f" => "search"
      "h" => "replace"
      _ => ""
    }
  } else if alt {
    match key {
      "arrowleft" => "left"
      "arrowright" => "right"
      "enter" => "manual"
      _ => ""
    }
  } else {
    ""
  }
}
