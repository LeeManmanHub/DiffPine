///|
/// 合并区间使用 UTF-16 位置，与 CodeMirror 的索引一一对应。@author liy
pub(all) struct Group {
  index : Int32
  kind : String
  base : String
  left : String
  right : String
  suggestion : String
  leftFrom : Int32
  leftTo : Int32
  rightFrom : Int32
  rightTo : Int32
  from : Int32
  to : Int32
  status : String
}

///|
#export_name("pending")
pub fn pending(item : Group) -> Bool {
  match item.status {
    "wait" | "edited" | "skipLeft" | "skipRight" => true
    _ => false
  }
}

///|
pub(all) struct Decisions {
  groups : FixedArray[Group]
  full : Bool
  confirmed : Bool
}

///|
pub(all) struct Document {
  result : String
  value : Decisions
  active : Int32
}

///|
pub(all) struct Edit {
  from : Int32
  to : Int32
  insert : String
}

///|
pub(all) struct Patch {
  changed : Bool
  value : Decisions
  changes : FixedArray[Edit]
}

///|
#export_name("title")
pub fn title(status : String) -> String {
  match status {
    "wait" => "待处理"
    "edited" => "手改待确认"
    "skipLeft" => "已忽略本地"
    "skipRight" => "已忽略传入"
    "left" => "保留本地"
    "right" => "保留传入"
    "base" => "保留祖先"
    "same" => "两侧一致"
    "auto" => "自动合入"
    "manual" => "手动解决"
    "smart" => "简单合并"
    "lr" => "先本地后传入"
    "rl" => "先传入后本地"
    _ => ""
  }
}

///|
#export_name("toneFor")
pub fn tone_for(group : Group, name : String) -> String {
  let result = name == "result"
  let kind = group.kind
  let status = group.status
  if !result && (kind == "left" || kind == "right") && kind != name {
    return "mc-unchanged"
  }
  if !result &&
    (
      status == "base" ||
      (name == "left" && (status == "right" || status == "skipLeft")) ||
      (name == "right" && (status == "left" || status == "skipRight"))
    ) {
    return "mc-muted"
  }
  if result && status == "edited" {
    return "mc-edited"
  }
  if pending(group) {
    return if kind == "conflict" { "mc-wait" } else { "mc-single" }
  }
  if (status == "manual" && !result) || (status == "base" && result) {
    "mc-reference"
  } else {
    "mc-done"
  }
}

///|
#export_name("changeLabel")
pub fn change_label(g : Group) -> String {
  match g.kind {
    "both" => "相同改动"
    "conflict" =>
      if g.base == "" {
        "双方新增"
      } else if g.left == "" {
        "本地删除 · 传入修改"
      } else if g.right == "" {
        "本地修改 · 传入删除"
      } else {
        "双方冲突"
      }
    other => {
      let side = if other == "left" { "本地" } else { "传入" }
      let text = if other == "left" { g.left } else { g.right }
      side +
      (if g.base == "" {
        "新增"
      } else if text == "" {
        "删除"
      } else {
        "修改"
      })
    }
  }
}

///|
fn first_pending(groups : FixedArray[Group]) -> Int32 {
  for i, g in groups {
    if pending(g) {
      return i
    }
  }
  0
}

///|
/// 共享部分只参与文本偏移计算。支持把双方相同变更和单侧变更自动带入结果。
#export_name("assemble")
pub fn assemble(
  pieces : FixedArray[@gitcore.MergeBlock],
  auto : Bool,
) -> Document {
  let result = StringBuilder()
  let groups : Array[Group] = []
  let mut left = 0
  let mut right = 0
  let mut pos = 0
  for p in pieces {
    let combined = p.kind == "both"
    let apply = auto && (p.kind == "left" || p.kind == "right")
    let value = if apply || combined {
      if p.kind == "right" {
        p.right
      } else {
        p.left
      }
    } else {
      p.base
    }
    if p.kind != "same" {
      groups.push({
        index: groups.length(),
        kind: p.kind,
        base: p.base,
        left: p.left,
        right: p.right,
        suggestion: p.suggestion,
        leftFrom: left,
        leftTo: left + p.left.length(),
        rightFrom: right,
        rightTo: right + p.right.length(),
        from: pos,
        to: pos + value.length(),
        status: if combined {
          "same"
        } else if apply {
          "auto"
        } else {
          "wait"
        },
      })
    }
    result.write_string(value)
    left += p.left.length()
    right += p.right.length()
    pos += value.length()
  }
  let value : Decisions = {
    groups: FixedArray::from_iter(groups.iter()),
    full: false,
    confirmed: false,
  }
  { result: result.to_string(), value, active: first_pending(value.groups), }
}

///|
/// 跨区编辑必须转为整份确认，防止后续采用一侧时意外覆盖已手改的相邻内容。
#export_name("mapEdit")
pub fn map_edit(
  value : Decisions,
  ranges : FixedArray[FixedArray[Int32]],
  size : Int32,
  map_pos : (Int32, Int32) -> Int32,
) -> Decisions {
  if value.full {
    return { ..value, confirmed: false, }
  }
  let mut full = false
  let mut previous = 0
  let groups = value.groups.map(g => {
    let mut touched = false
    for range in ranges {
      let a = range[0]
      let b = range[1]
      if a == b {
        if a >= g.from &&
          (a < g.to || (a == g.to && (g.from == g.to || b == size))) {
          touched = true
        }
      } else if (a < g.to && b > g.from) ||
        (g.from == g.to && a <= g.from && b >= g.to) {
        touched = true
        if a < g.from || b > g.to {
          full = true
        }
      }
    }
    let from = map_pos(g.from, -1)
    let to = from.max(map_pos(g.to, if touched { 1 } else { -1 }))
    if previous > from {
      full = true
    }
    previous = to
    { ..g, from, to, status: if touched { "edited" } else { g.status }, }
  })
  { groups, full, confirmed: false, }
}

///|
fn joined(a : String, b : String) -> String {
  if a == b {
    a
  } else if a == "" || b == "" || a.has_suffix("\n") {
    a + b
  } else {
    a + "\n" + b
  }
}

///|
/// 每次操作返回要替换的文本和新的决策，忽略两侧会退回祖先。
fn resolution(g : Group, mode : String, content : String) -> (String, String) {
  match mode {
    "left" => (g.left, mode)
    "right" => (g.right, mode)
    "base" => (g.base, mode)
    "lr" => (joined(g.left, g.right), mode)
    "rl" => (joined(g.right, g.left), mode)
    "smart" if g.suggestion != "" => (g.suggestion, mode)
    "manual" => (content, mode)
    "reset" => (g.base, "wait")
    "apply" if g.status == "wait" && (g.kind == "left" || g.kind == "right") =>
      (if g.kind == "left" { g.left } else { g.right }, "auto")
    "skipLeft" | "skipRight" => {
      let skip_left = mode == "skipLeft"
      let opposite = if skip_left { "skipRight" } else { "skipLeft" }
      let kept = if skip_left { "right" } else { "left" }
      if g.kind != "conflict" || g.status == opposite {
        (g.base, "base")
      } else if ["lr", "rl", "smart", kept].contains(g.status) {
        (if skip_left { g.right } else { g.left }, kept)
      } else {
        (g.base, mode)
      }
    }
    _ => (content, g.status)
  }
}

///|
/// 按旧文档坐标提交一次事务，后续区块使用更新后的 UTF-16 偏移。
#export_name("choosePatch")
pub fn choose_patch(
  current : Decisions,
  operation : (Group) -> String,
  slice : (Int32, Int32) -> String,
) -> Patch {
  let changes : Array[Edit] = []
  let mut delta = 0
  let mut changed = false
  let groups = current.groups.map(g => {
    let from = g.from + delta
    let mode = operation(g)
    if mode == "" {
      if delta == 0 {
        g
      } else {
        { ..g, from, to: g.to + delta, }
      }
    } else {
      let before = slice(g.from, g.to)
      let (insert, status) = resolution(g, mode, before)
      if insert != before {
        changes.push({ from: g.from, to: g.to, insert, })
      }
      if status != g.status {
        changed = true
      }
      delta += insert.length() - (g.to - g.from)
      { ..g, from, to: from + insert.length(), status, }
    }
  })
  {
    value: { groups, full: false, confirmed: false, },
    changes: FixedArray::from_iter(changes.iter()),
    changed: changed || !changes.is_empty(),
  }
}

///|
#derive(@json.FromJson, ToJson)
priv struct Draft {
  schema : Int32
  version : String
  result : String
  full : Bool
  confirmed : Bool
  ranges : Array[(Int32, Int32, String)]
  active : Int32
}

///|
#export_name("draftText")
pub fn draft_text(
  version : String,
  result : String,
  value : Decisions,
  active : Int32,
) -> String {
  let ranges = value.groups.iter().map(g => (g.from, g.to, g.status)).to_array()
  let data : Draft = {
    schema: 1,
    version,
    result,
    full: value.full,
    confirmed: value.confirmed,
    ranges,
    active,
  }
  Json(data).stringify()
}

///|
/// 草稿只恢复结果和决策，左右版本必须始终来自 Git。保留 0.3.0 的草稿格式。
#export_name("restore")
pub fn restore(version : String, raw : String, initial : Document) -> Document? {
  let d : Draft = @json.from_json(@json.parse(raw)) catch { _ => return None }
  if d.schema != 1 ||
    version != d.version ||
    d.ranges.length() != initial.value.groups.length() ||
    d.result.contains("\r") {
    return None
  }
  let mut last = 0
  for range in d.ranges {
    let (start, stop, status) = range
    if title(status) == "" ||
      (!d.full && (start < last || stop < start || stop > d.result.length())) {
      return None
    }
    last = stop
  }
  let groups = initial.value.groups.map(g => {
    let (from, to, status) = d.ranges[g.index]
    { ..g, from, to, status, }
  })
  let active = if d.active >= 0 && d.active < groups.length() {
    d.active
  } else {
    first_pending(groups)
  }
  Some({
    result: d.result,
    value: { groups, full: d.full, confirmed: d.confirmed, },
    active,
  })
}
