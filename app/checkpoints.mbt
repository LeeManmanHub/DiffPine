///|
/// 检查点由用户手动创建。界面不接触本地副本路径，恢复只能引用上一份比较结果。@author liy
#derive(@json.FromJson)
struct PointInfo {
  id : String
  name : String
  branch : String
  date : String
  count : Int32
  bytes : Double
}

///|
#derive(@json.FromJson)
struct PointList {
  items : Array[PointInfo]
  bytes : Double
}

///|
#derive(@json.FromJson)
struct PointFile {
  path : String
  kind : String
}

///|
#derive(@json.FromJson)
struct PointPair {
  items : Array[PointFile]
  ticket : String
}

///|
struct PointState {
  mut list : PointList
  mut pair : PointPair
  mut source : String
  mut target : String
  mut selected : String
  mut version : String
}

///|
let points : PointState = {
  list: { items: [], bytes: 0.0, },
  pair: { items: [], ticket: "", },
  source: "",
  target: "",
  selected: "",
  version: "",
}

///|
extern "js" fn point_expired(stamp : String, days : Int32) -> Bool =
  #| (s,days)=>Date.now()-Number(s)>days*86400000

///|
fn point_pref(field : String) -> String {
  "points-" + field + ":" + app.repo.root
}

///|
fn point_label(id : String) -> String {
  for p in points.list.items {
    if p.id == id {
      return p.name + " · " + local_date(p.date)
    }
  }
  "当前工作区"
}

///|
fn point_request(op : String, payload : Json) -> Unit {
  repo_wait(
    "本地检查点",
    if op == "pointCreate" {
      "正在保存文件，临时副本不进入 Git…"
    } else {
      "读取本地记录…"
    },
  )
  request(
    op,
    payload,
    fn(list : PointList) {
      busy(false)
      list.items.sort_by((a, b) => b.date.lexical_compare(a.date))
      points.list = list
      points_dialog()
    },
    fail=repo_problem,
  )
}

///|
fn points_dialog() -> Unit {
  let out = StringBuilder()
  let list = points.list
  let limit = load(point_pref("limit"))
  let excluded = load(point_pref("exclude"))
  let days = load(point_pref("days"))
  out.write_string(
    "<p class='subtle'>仅在点击创建后，保存当前仓库的已跟踪文件和未忽略的新文件，可能含敏感代码。副本留在本机，不提交、不改变暂存区。</p>",
  )
  out.write_string(
    input_row("point-name", "检查点名称", "例如 第二轮修改前"),
  )
  out.write_string(
    "<details class='point-options'><summary>排除规则与容量 · 已用 \{(list.bytes/1048576.0).to_int()} MB</summary>",
  )
  out.write_string(
    input_row(
      "point-exclude",
      "排除路径片段，用 | 分隔",
      "例如 .env | config/private/",
      initial=if excluded == "" {
        ".env | .pem | .key | .pfx | id_rsa"
      } else {
        excluded
      },
    ),
  )
  out.write_string(
    "<div class='v5-row'>" +
    input_row(
      "point-quota",
      "容量上限 MB",
      "16–2048",
      initial=if limit == "" { "512" } else { limit },
    ) +
    input_row(
      "point-days",
      "过期天数",
      "1–3650",
      initial=if days == "" { "30" } else { days },
    ) +
    "</div>",
  )
  out.write_string(
    "<div class='v5-row'>\{button("point-clean","","清理过期记录","",cls="danger-text")}\{button("point-settings","","保存设置","",cls="outlined")}</div></details>",
  )
  out.write_string("<h3>项目记录 · \{list.items.length()}</h3>")
  if list.items.is_empty() {
    out.write_string(
      "<p class='subtle'>创建检查点后，可以比较工作区或两个检查点，按文件、目录或区块恢复。</p>",
    )
  }
  for p in list.items {
    out.write_string(
      "<div class='point-row'><div><b>\{h(p.name)}</b><small>\{h(p.branch)} · \{h(local_date(p.date))} · \{p.count} 个文件 · \{(p.bytes/1024.0).to_int()} KB</small></div>\{button("point-live","","比较工作区","",data=p.id,cls="outlined")}\{button("point-other","","互比","选择另一个检查点",data=p.id,off=list.items.length()<2)}\{button("point-drop","close","","删除检查点",data=p.id,cls="danger-text")}</div>",
    )
  }
  modal(
    "points",
    "本地检查点",
    out.to_string(),
    footer=button("dismiss", "", "关闭", "", cls="outlined") +
      button(
        "point-create",
        "plus",
        "创建检查点",
        "",
        off=read_only(),
        cls="primary",
      ),
  )
}

///|
fn point_options(op : String) -> Unit {
  let quota = number(value("point-quota"))
  let days = number(value("point-days"))
  let pattern = value("point-exclude").trim().to_owned()
  if quota < 16 || quota > 2048 || days < 1 || days > 3650 {
    report("容量请填 16–2048 MB，过期天数请填 1–3650。")
    return
  }
  save(point_pref("limit"), quota.to_string())
  save(point_pref("days"), days.to_string())
  save(point_pref("exclude"), if pattern == "" { " " } else { pattern })
  if op == "point-settings" {
    toast("已保存当前仓库的检查点设置")
    return
  }
  if op == "point-clean" {
    let ids = points.list.items
      .filter(p => point_expired(p.date, days))
      .map(p => p.id)
    if ids.is_empty() {
      report("没有到期的检查点。")
      return
    }
    remove_points(ids)
    return
  }
  let name = value("point-name").trim().to_owned()
  if name == "" || name.length() > 80 {
    report("请填写不超过 80 个字符的检查点名称。")
    return
  }
  let excluded = pattern
    .split("|")
    .map(s => s.trim().to_owned())
    .filter(s => s != "")
    .to_array()
  point_request("pointCreate", {
    "message": Json(name),
    "paths": Json(excluded),
    "context": Json(quota),
  })
}

///|
fn remove_points(ids : Array[String]) -> Unit {
  confirm(
    "删除 \{ids.length()} 个检查点？",
    confirm_path(
      ids.map(point_label).join("\n"),
      "永久删除这些本机副本，不修改项目文件。",
    ),
    "删除记录",
    fn() { point_request("pointDelete", { "paths": Json(ids) }) },
  )
}

///|
fn point_other(id : String) -> Unit {
  points.source = id
  let out = StringBuilder()
  out.write_string(
    "<p>左侧 · \{h(point_label(id))}</p><h3>选择右侧版本</h3>",
  )
  for p in points.list.items {
    if p.id != id {
      out.write_string(
        "<button class='v5-item' \{action("point-pair",p.id)}>\{h(point_label(p.id))}\{icon("right")}</button>",
      )
    }
  }
  modal(
    "point-other",
    "比较两个检查点",
    out.to_string(),
    footer=button("points", "", "返回", "", cls="outlined"),
  )
}

///|
fn compare_points(source : String, target : String) -> Unit {
  points.source = source
  points.target = target
  repo_wait("比较版本", "核对文件内容…")
  request(
    "pointCompare",
    { "source": Json(source), "target": Json(target) },
    fn(pair : PointPair) {
      busy(false)
      points.pair = pair
      if pair.items.is_empty() {
        modal(
          "point-same",
          "没有差异",
          "<p>两个版本在共同纳入的范围内一致。</p>",
          footer=button("points", "", "返回", "", cls="outlined"),
        )
        return
      }
      point_select(pair.items[0].path)
    },
    fail=repo_problem,
  )
}

///|
fn point_select(path : String) -> Unit {
  // 读取期间阻止旧差异上的还原动作，响应成功后再一起切换路径与版本。
  busy(true)
  let ticket = points.pair.ticket
  request(
    "pointDiff",
    { "ticket": Json(ticket), "path": Json(path) },
    fn(view : Preview) {
      busy(false)
      if points.pair.ticket != ticket ||
        (app.dialog != "progress" && app.dialog != "point-files") {
        return
      }
      points.selected = path
      points.version = view.version
      point_files(view)
    },
    fail=repo_problem,
  )
}

///|
fn point_files(view : Preview) -> Unit {
  let out = StringBuilder()
  let path = points.selected
  let restore = points.target == "" && !read_only()
  let folders : Map[String, Bool] = Map([])
  out.write_string(
    "<div class='point-caption'>\{h(point_label(points.source))}　→　\{h(point_label(points.target))} · \{points.pair.items.length()} 个差异</div><div class='point-grid'><aside class='scroll' id='point-side' data-keep>",
  )
  for item in points.pair.items {
    let dir = dirname(item.path)
    if dir != "" && !folders.contains(dir) {
      folders[dir] = true
      out.write_string("<strong>\{h(dir)}</strong>")
    }
    out.write_string(
      "<button class='point-file\{active(item.path==path)}' \{action("point-select",item.path)} title='\{h(item.path)}'>\{badge(item.kind)}<span class='truncate'>\{h(filename(item.path))}</span></button>",
    )
  }
  out.write_string(
    "</aside><section><div class='point-caption'>\{h(path)}</div>",
  )
  render_patch(
    out,
    preview=view,
    patch=parse_patch(view.text),
    browsing=true,
    region="point-diff",
  )
  out.write_string("</section></div>")
  let mut footer = button("points", "", "返回检查点", "", cls="outlined")
  if restore {
    let mut dir = dirname(path)
    let mut folders = "<select id='point-dir' aria-label='选择恢复目录'>"
    while dir != "" {
      folders += "<option value='\{h(dir)}'>\{h(dir)}/</option>"
      dir = dirname(dir)
    }
    footer += folders +
      "<option value=''>整个项目</option></select>" +
      button("point-folder", "", "恢复目录", "", cls="outlined") +
      button("point-file", "", "恢复文件", "", cls="primary")
  }
  modal("point-files", "检查点对比", out.to_string(), footer~)
}

///|
fn point_restore(op : String, data : String) -> Unit {
  let folder = value("point-dir")
  let path = points.selected
  let files = points.pair.items.filter(f => {
    if op == "point-folder" {
      belongs(f.path, folder)
    } else {
      f.path == path
    }
  })
  let block = op == "point-block"
  let paths = files.map(f => f.path)
  let deleting = files.any(f => f.kind == "A")
  let list = files.map(f => {
    (if f.kind == "A" {
      "移除新增文件　"
    } else if block {
      "恢复第 \{number(data)+1} 块　"
    } else {
      "恢复　"
    }) +
    f.path
  })
  let payload : Json = {
    "ticket": Json(points.pair.ticket),
    "paths": Json(paths),
    "path": Json(path),
    "kind": Json(if block { "block" } else { "file" }),
    "hunk": Json(number(data)),
    "version": Json(points.version),
    "confirmDelete": Json(deleting),
  }
  confirm(
    "从检查点恢复 \{paths.length()} 个文件？",
    confirm_path(
      list.join("\n"),
      "仅修改工作区，先备份现有内容。" +
      (if deleting {
        "清单中标注移除的新增文件将被删除。"
      } else {
        "暂存区保持不变。"
      }),
    ),
    "确认恢复",
    fn() { write_git("pointRestore", payload) },
  )
}
