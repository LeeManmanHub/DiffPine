///|
/// 按 Git 的拓扑顺序绘制分支轨迹。完整提交号用于连线，短编号只作显示。@author liy
#derive(@json.FromJson)
struct GraphData {
  raw : String
  names : String
}

///|
struct LogGraph {
  mut mode : String
  mut target : String
  mut rows : Array[Revision]
  mut names : String
  mut serial : Int32
  mut filter : String
  mut selected : String
  mut limit : Int32
}

///|
let graph : LogGraph = {
  mode: "all",
  target: "",
  rows: [],
  names: "",
  serial: 0,
  filter: "",
  selected: "",
  limit: 120,
}

///|
fn graph_labels(names : String) -> Map[String, Array[String]] {
  let map : Map[String, Array[String]] = Map([])
  for row in names.split("\n") {
    let parts = row.trim_end(chars="\r").split("\t").to_array()
    if parts.length() != 3 {
      continue
    }
    let id = (if parts[1].is_empty() { parts[0] } else { parts[1] }).to_owned()
    let list = map.get_or_default(id, [])
    list.push(parts[2].to_owned())
    map[id] = list
  }
  map
}

///|
fn short_ref(name : String) -> String {
  if name.has_prefix("refs/tags/") {
    return "标签 " + name[10:].to_owned()
  }
  if name.has_prefix("refs/heads/") {
    return name[11:].to_owned()
  }
  if name.has_prefix("refs/remotes/") {
    return name[13:].to_owned()
  }
  name
}

///|
fn reference_list(names : String) -> String {
  let out = StringBuilder()
  out.write_string(
    "<datalist id='local-revisions'><option value='HEAD'>当前提交</option>",
  )
  for _, items in graph_labels(names) {
    for item in items {
      out.write_string(
        "<option value='\{h(item)}'>\{h(short_ref(item))}</option>",
      )
    }
  }
  out.write_string("</datalist>")
  out.to_string()
}

///|
fn lane_index(lanes : Array[String], id : String) -> Int32 {
  for n, item in lanes {
    if item == id {
      return n
    }
  }
  -1
}

///|
/// 使用第一父提交接续当前轨道，其余父提交复用已有轨道或插入新轨道。
fn next_lanes(
  lanes : Array[String],
  id : String,
  parents : Array[String],
) -> Array[String] {
  let next = []
  for item in lanes {
    if item != id {
      next.push(item)
      continue
    }
    for parent in parents {
      if !lanes.contains(parent) && !next.contains(parent) {
        next.push(parent)
      }
    }
  }
  next
}

///|
fn graph_x(index : Int32) -> Int32 {
  10 + index * 14
}

///|
fn trace_arc(from : Int32, to : Int32, color : Int32) -> String {
  let x = graph_x(from)
  let y = graph_x(to)
  "<path class='lane-\{color%6}' d='M\{x} 24 C\{x} 38 \{y} 34 \{y} 48'/>"
}

///|
fn graph_line(
  before : Array[String],
  after : Array[String],
  id : String,
  parents : Array[String],
  head : Bool,
  new_tip : Bool,
) -> String {
  let out = StringBuilder()
  let width = before.length().max(after.length()) * 14 + 6
  let slot = lane_index(before, id)
  out.write_string(
    "<svg class='dp-graph' width='\{width}' height='48' aria-hidden='true'>",
  )
  for i, item in before {
    let x = graph_x(i)
    if item != id || !new_tip {
      out.write_string("<path class='lane-\{i%6}' d='M\{x} 0 V24'/>")
    }
    if item != id {
      out.write_string(trace_arc(i, lane_index(after, item), i))
    } else {
      for parent in parents {
        let dest = lane_index(after, parent)
        if dest >= 0 {
          out.write_string(trace_arc(i, dest, dest))
        }
      }
    }
  }
  let radius = if head { 5 } else { 3 }
  out.write_string(
    "<circle class='lane-\{slot%6}' cx='\{graph_x(slot)}' cy='24' r='\{radius}'/></svg>",
  )
  out.to_string()
}

///|
fn load_graph(
  mode : String,
  more~ : Bool = false,
  target~ : String = "",
) -> Unit {
  graph.serial += 1
  let serial = graph.serial
  if !more {
    graph.mode = mode
    graph.target = if mode == "branch" { target } else { "" }
    graph.filter = ""
    graph.limit = 120
  } else {
    graph.limit = (graph.limit + 120).min(4620)
  }
  let args : Json = {
    "kind": Json(mode),
    "target": Json(graph.target),
    "skip": Json(graph.limit - 120),
  }
  repo_wait("历史与分支", "正在读取本地提交与引用…")
  request(
    "graph",
    args,
    fn(result : GraphData) {
      busy(false)
      if serial != graph.serial {
        return
      }
      graph.rows = parse_log(result.raw)
      graph.names = result.names
      graph_view()
    },
    fail=repo_problem,
  )
}

///|
fn graph_view() -> Unit {
  let tabs = StringBuilder()
  tabs.write_string("<div class='dp-actions'><div class='segments'>")
  for
    item in [
      ("all", "全部分支"),
      ("branch", "当前分支"),
      ("reflog", "引用日志"),
    ] {
    let is_branch = item.0 == "branch"
    let name = if is_branch && graph.mode == "branch" && graph.target != "HEAD" {
      "指定分支"
    } else {
      item.1
    }
    tabs.write_string(
      button(
        "graph-page",
        "",
        name,
        "",
        data=item.0,
        cls=active(graph.mode == item.0),
        off=is_branch && app.repo.head == "",
      ),
    )
  }
  tabs.write_string(
    "</div><span class='end dp-sub'>已检出　\{h(app.repo.branch)}</span></div>",
  )
  let filter = "<div class='dp-fields'><input id='graph-search' type='search' value='\{h(graph.filter)}' placeholder='查找已加载的说明、作者、编号或标签'><input id='graph-branch' list='local-revisions' placeholder='查看范围 · 分支或标签' value='\{h(graph.target)}'>\{button("graph-ref","arrow","","查看此引用的历史",cls="outlined")}\{reference_list(graph.names)}</div>"
  let note = if graph.mode == "reflog" {
    "本机引用变动 · 点击提交可新建分支找回"
  } else {
    "点击一条提交可查看差异、拣选或比较"
  }
  let footer = "<small>\{note}</small>" +
    button("compare-form", "split", "比较版本", "", cls="outlined") +
    button(
      "graph-more",
      "down",
      "更早记录",
      "",
      cls="outlined",
      off=graph.rows.length() < graph.limit || graph.limit >= 4620,
    )
  modal(
    "graph",
    "分支图与引用日志",
    "<div class='dp-stack'>\{tabs.to_string()}\{filter}<div class='dp-graph-list scroll' id='graph-list'></div></div>",
    footer~,
  )
  filter_graph(graph.filter)
  if graph.selected != "" {
    effect("graph-focus", graph.selected)
  }
}

///|
fn filter_graph(value : String) -> Unit {
  graph.filter = value
  let query = value.trim().to_owned().to_lower()
  let labels = graph_labels(graph.names)
  let mut lanes = []
  let out = StringBuilder()
  let mut shown = 0
  for row in graph.rows {
    let is_head = row.id == app.repo.head
    let tags = labels.get_or_default(row.id, [])
    if query != "" &&
      !(row.title + " " + row.author + " " + row.id + " " + tags.join(" "))
      .to_lower()
      .contains(query) {
      continue
    }
    shown += 1
    let mut trace = ""
    if graph.mode != "reflog" && query == "" {
      let parents = row.parents
        .split(" ")
        .filter(s => !s.is_empty())
        .map(s => s.to_owned())
        .to_array()
      let start = !lanes.contains(row.id)
      if start {
        lanes.push(row.id)
      }
      let next = next_lanes(lanes, row.id, parents)
      trace = graph_line(lanes, next, row.id, parents, is_head, start)
      lanes = next
    }
    let tooltip = tags.join(" · ") + "\n" + row.title + "\n" + row.id
    out.write_string(
      "<button class='dp-graph-row\{active(row.id==graph.selected)}' \{action("graph-select",row.id)} title='\{h(tooltip)}'>\{trace}<span class='truncate'>",
    )
    if is_head {
      out.write_string("<em>HEAD</em>")
    }
    for tag in tags[:tags.length().min(3)] {
      out.write_string("<em class='dp-tag'>\{h(short_ref(tag))}</em>")
    }
    if tags.length() > 3 {
      out.write_string("<em>+\{tags.length()-3}</em>")
    }
    out.write_string(
      "\{h(row.title)}</span><small class='truncate'>\{h(row.author)}</small><time>\{h(local_date(row.date))}</time><code>\{h(short_id(row.id))}</code></button>",
    )
  }
  put(
    "graph-list",
    if shown == 0 {
      empty(
        "history", "没有匹配的记录", "可更换查看范围，或加载更早记录。",
      )
    } else {
      out.to_string()
    },
  )
}
