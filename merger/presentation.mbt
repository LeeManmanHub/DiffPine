///|
/// 可编辑区、工具栏、上下文菜单和缩略导航共用相同状态。@author liy
pub(all) struct Toolbar {
  ready : Bool
  percent : Int32
  count : String
  index : String
  status : String
  description : String
  manual : String
  apply : String
  smart : Bool
  disabled : FixedArray[String]
}

///|
#export_name("toolbar")
pub fn toolbar(screen : Screen) -> Toolbar {
  let v = screen.value
  let todo = v.groups.iter().filter(pending).count()
  let ready = v.ready()
  // 整份手改只在确认后完成。区块模式按实际决策计数，包含自动合入。
  let total = v.groups.length()
  let percent = if ready {
    100
  } else if v.full || total == 0 {
    0
  } else {
    (total - todo) * 100 / total
  }
  let count = if ready {
    "全部已处理"
  } else if v.full {
    "整份待确认"
  } else {
    "\{todo} 处待处理"
  }
  let index = if v.full {
    "整份"
  } else {
    "\{screen.active+1} / \{v.groups.length()}"
  }
  let description = if v.full {
    "整份手改"
  } else if screen.dirty {
    "编辑中"
  } else {
    "可编辑"
  }
  let current = screen.current()
  let status = if v.full {
    "整份手改"
  } else if current is Some(g) {
    change_label(g) + " · " + title(g.status)
  } else {
    "无改动"
  }
  let manual = if v.full { "确认整份手改" } else { "确认手改" }
  let apply = if screen.remaining > 1 {
    "应用并继续"
  } else {
    "应用结果"
  }
  let disabled : Array[String] = []
  let smart = !v.full &&
    current is Some(g) &&
    g.suggestion != "" &&
    g.status != "smart"
  if !smart {
    disabled.push("smart")
  }
  if !ready {
    disabled.push("apply")
  }
  if v.full || !v.groups.iter().any(g => bulk_mode(g, "bulk") != "") {
    disabled.push("bulk")
  }
  if v.full {
    disabled.push("filter")
  }
  if v.full || current is None {
    disabled.append([
      "next", "prev", "locate", "left", "lr", "right", "reset", "base",
    ])
  }
  if (v.full && v.confirmed) ||
    (
      !v.full &&
      (current is None || (current is Some(g) && g.status == "manual"))
    ) {
    disabled.push("manual")
  }
  {
    ready,
    percent,
    count,
    index,
    status,
    description,
    manual,
    apply,
    smart,
    disabled: FixedArray::from_iter(disabled.iter()),
  }
}

///|
#export_name("hint")
pub fn hint(value : Decisions) -> String {
  if value.full {
    if value.confirmed {
      "已确认整份手改，可以应用。"
    } else {
      "编辑跨越区块边界，请确认整份结果，或撤销回到逐块选择。"
    }
  } else if value.ready() {
    "所有区块已处理，应用后只暂存这个文件。"
  } else {
    "点击两侧箭头合入代码，也可以直接编辑中间栏。"
  }
}

///|
#export_name("menu")
pub fn menu(screen : Screen, context : Bool) -> String {
  let out = StringBuilder()
  fn add(cmd : String, label : String, key : String) -> Unit {
    out.write_string(button(cmd, key, label, label))
  }
  if !screen.value.full && screen.current() is Some(item) {
    if context {
      add("left", "采用本地", "right")
      add("right", "采用传入", "left")
      add("manual", "确认手改", "tick")
      add("base", "采用祖先", "")
      add("reset", "重置本块", "undo")
    }
    add("lr", "先本地，后传入", "both")
    add("rl", "先传入，后本地", "both")
    if item.suggestion != "" {
      add("smart", "简单合并当前块", "smart")
    }
    out.write_string("<hr>")
    for
      row in [
        ("bulk-left", "合入本地非冲突改动", ""),
        ("bulk-right", "合入传入非冲突改动", ""),
        ("bulk-smart", "合并所有简单冲突", "smart"),
        ("bulk-edited", "确认所有已手改区块", "tick"),
      ] {
      if screen.value.groups.iter().any(g => bulk_mode(g, row.0) != "") {
        add(row.0, row.1, row.2)
      }
    }
  }
  if screen.doc.present {
    add("working", "载入工作区文件", "file")
  }
  add("restart", "从共同祖先重新开始", "undo")
  add("rebuild", "重新合入非冲突改动", "apply")
  out.to_string()
}

///|
pub(all) struct Version {
  label : String
  text : String
}

///|
#export_name("versions")
pub fn versions(doc : FileInfo, result : String) -> FixedArray[Version] {
  let left = if doc.leftExists { doc.leftName } else { "已删除" }
  let right = if doc.rightExists { doc.rightName } else { "已删除" }
  let items : Array[Version] = [
    { label: "本地 · " + left, text: doc.left, },
    { label: "合并结果 · 当前编辑", text: result, },
    { label: "传入 · " + right, text: doc.right, },
    {
      label: if doc.baseExists {
        "共同祖先"
      } else {
        "共同祖先 · 文件不存在"
      },
      text: doc.ancestor,
    },
  ]
  if doc.present {
    items.push({ label: "当前工作区文件", text: doc.working, })
  }
  FixedArray::from_iter(items.iter())
}

///|
/// 利用有序纵坐标定位可见区。滚动时只为可见区块构造按钮。
#export_name("arrows")
pub fn arrows(
  value : Decisions,
  name : String,
  active : Int32,
  scroll : Double,
  height : Double,
  position : (Int32) -> Double,
) -> String {
  if value.full {
    return ""
  }
  let lhs = name == "left"
  let label = if lhs { "本地" } else { "传入" }
  let skip = if lhs { "skipLeft" } else { "skipRight" }
  let opposite = if lhs { "right" } else { "left" }
  let top = scroll - 32.0
  let bottom = scroll + height
  let groups = value.groups
  let mut index = 0
  let mut limit = groups.length()
  while index < limit {
    let mid = (index + limit) / 2
    if position(mid) < top {
      index = mid + 1
    } else {
      limit = mid
    }
  }
  let out = StringBuilder()
  for i in index..<groups.length() {
    let g = groups[i]
    let y = position(i)
    if y > bottom {
      break
    }
    if g.kind == "both" || g.kind == opposite {
      continue
    }
    let chosen = g.status == name ||
      ["auto", "lr", "rl", "smart", "same"].contains(g.status)
    let css = (if active == i { " is-current" } else { "" }) +
      (if pending(g) { " is-pending" } else { "" })
    let accepted = button(
      name,
      if chosen {
        "tick"
      } else {
        opposite
      },
      "",
      "第 \{i+1} 块采用" + label,
      css=if chosen { "is-chosen" } else { "" },
    )
    let ignored = if g.status == skip {
      button(
        "reset",
        "undo",
        "",
        "第 \{i+1} 块恢复" + label,
        css="mc-ignore",
      )
    } else {
      button(skip, "close", "", "第 \{i+1} 块忽略" + label, css="mc-ignore")
    }
    out.write_string(
      "<div data-block=\"\{i}\" class=\"mc-arrow\{css}\" style=\"top:\{y-scroll}px\">",
    )
    out.write_string(if lhs { ignored + accepted } else { accepted + ignored })
    out.write_string("</div>")
  }
  out.to_string()
}

///|
/// 右侧概览按六像素分组，当前块优先于待处理块，已完成的排在最后。
#export_name("overview")
pub fn overview(
  value : Decisions,
  active : Int32,
  height : Int32,
  content : Int32,
  position : (Int32) -> Double,
) -> String {
  if height <= 0 || content <= 0 || value.full {
    return ""
  }
  let spots : Map[Int32, (Int32, Group)] = Map([])
  for g in value.groups {
    let ratio = height.to_double() * position(g.index) / content.to_double()
    let top = ratio.to_int().min(height - 7).max(0) / 6 * 6
    let rank = if g.index == active { 2 } else if pending(g) { 1 } else { 0 }
    if spots.get(top) is Some(prior) && prior.0 >= rank {
      continue
    }
    spots[top] = (rank, g)
  }
  let out = StringBuilder()
  for top, entry in spots {
    let (rank, g) = entry
    let cls = if rank == 2 {
      "current"
    } else if rank == 1 {
      "waiting"
    } else {
      "done"
    }
    let text = "第 \{g.index+1} 块 · " +
      change_label(g) +
      " · " +
      title(g.status)
    out.write_string(
      "<button type=\"button\" tabindex=\"-1\" data-merge=\"locate\" data-block=\"\{g.index}\" class=\"\{cls}\" style=\"top:\{top}px\" title=\"\{text}\" aria-label=\"\{text}\"></button>",
    )
  }
  out.to_string()
}
