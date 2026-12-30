///|
/// 本机工作台。只记录仓库路径和分组，状态按需顺序读取，不复用写操作的令牌。@author liy
#derive(ToJson, @json.FromJson)
struct ProjectGroup {
  name : String
  roots : Array[String]
}

///|
struct ProjectSummary {
  path : String
  detail : String
  changes : Int32
  pending : Int32
  staged : Int32
  held : Int32
  custom : Int32
  conflicts : Int32
  artifacts : Int32
  ahead : Int32
  behind : Int32
}

///|
struct ProjectBoard {
  mut groups : Array[ProjectGroup]
  mut index : Int32
  mut generation : Int32
  mut paths : Array[String]
  stats : Map[String, ProjectSummary]
  errors : Map[String, String]
  mut editing : Int32
  mut options : Array[String]
}

///|
let board : ProjectBoard = {
  groups: [],
  index: -1,
  generation: 0,
  paths: [],
  stats: {},
  errors: {},
  editing: -1,
  options: [],
}

///|
fn normalized_root(path : String) -> String {
  path.replace_all(old="\\", new="/").trim_end(chars="/").to_owned().to_lower()
}

///|
fn same_root(a : String, b : String) -> Bool {
  normalized_root(a) == normalized_root(b)
}

///|
/// 和工作区使用相同的产物分类和双侧已阅规则，防止暂存版及磁盘版相互冒充。
fn summarize_project(snap : Snapshot) -> ProjectSummary {
  let classified = group_work(
    parse_status(snap.raw),
    load("keep:" + snap.root),
    load("skip:" + snap.root),
  )
  let book = parse_book(load(list_key(snap.root))).unwrap_or(empty_book())
  let group = prefer_lists(classified, book)
  // 对齐打开仓库时的默认列表。冲突期间必须把受影响的文件全部展示。
  let all = snap.operation != "" || snap.state != "" || group.changes.any(f => f.conflict())
  let (groups, _) = partition_lists(group, book, all~)
  let visible = groups[""]
  let held = groups[hold_name].length()
  let marks : Map[String, String] = read_saved(branch_key("reviewed", snap), {})
  let mut pending = 0
  let mut staged = 0
  let mut conflicts = 0
  for file in visible {
    let path = file.path
    let index = snap.indexStamps.get_or_default(path, "")
    let work = snap.stamps.get_or_default(path, "")
    if file.staged() {
      staged += 1
    }
    if file.conflict() {
      conflicts += 1
    }
    if file.conflict() ||
      (
        file.staged() &&
        (index == "" || marks.get("work-index:" + path) != Some(index))
      ) ||
      (
        file.pending() &&
        (work == "" || marks.get("work:" + path) != Some(work))
      ) {
      pending += 1
    }
  }
  {
    path: snap.root,
    detail: snap.branch + " · " + tracking_label(snap.tracking),
    changes: visible.length(),
    held,
    custom: group.changes.length() - visible.length() - held,
    pending,
    staged,
    conflicts,
    artifacts: group.generated.length(),
    ahead: tracking_count(snap.tracking, "ahead"),
    behind: tracking_count(snap.tracking, "behind"),
  }
}

///|
fn project_rows() -> String {
  let out = StringBuilder()
  let mut files = 0
  let mut pending = 0
  let mut ahead = 0
  let mut behind = 0
  let mut conflicts = 0
  for path in board.paths {
    let name = filename(path.replace_all(old="\\", new="/"))
    let current = same_root(path, app.repo.root)
    out.write_string(
      "<article class='dp-project dp-box'><div class='dp-actions'><b class='truncate'>\{h(name)}</b>",
    )
    if current {
      out.write_string("<span class='dp-chip'>当前</span>")
    }
    if board.stats.get(path) is Some(s) {
      files += s.changes
      pending += s.pending
      conflicts += s.conflicts
      ahead += s.ahead
      behind += s.behind
      out.write_string(
        "<span class='dp-sub truncate'>\{h(s.detail)}</span></div><small class='dp-sub truncate' title='\{h(path)}'>\{h(path)}</small><div class='dp-actions dp-numbers'><b>\{s.changes} 改动</b><span>\{s.pending} 待审</span><span>\{s.staged} 暂存</span>",
      )
      if s.conflicts > 0 {
        out.write_string(
          "<strong class='sum-delete'>\{s.conflicts} 冲突</strong>",
        )
      }
      if s.held > 0 {
        out.write_string("<span class='dp-sub'>\{s.held} 暂不提交</span>")
      }
      if s.custom > 0 {
        out.write_string("<span class='dp-sub'>\{s.custom} 其他列表</span>")
      }
      if s.artifacts > 0 {
        out.write_string(
          "<span class='dp-sub'>\{s.artifacts} 疑似产物</span>",
        )
      }
      out.write_string(
        "<span class='sum-add'>↑ \{s.ahead}</span><span class='sum-modify'>↓ \{s.behind}</span>",
      )
      out.write_string(
        button(
          "project-review",
          "tree",
          "审阅",
          "切到此仓库的工作区",
          data=s.path,
          cls="outlined end",
        ),
      )
      out.write_string(
        button(
          "project-pull",
          "pull",
          "",
          "打开此仓库的拉取面板",
          data=s.path,
        ),
      )
      out.write_string(
        button(
          "project-push",
          "push",
          "",
          "打开此仓库的推送面板",
          data=s.path,
        ),
      )
    } else {
      out.write_string(
        "</div><small class='dp-sub truncate'>\{h(path)}</small><div class='dp-sub'>",
      )
      if board.errors.get(path) is Some(error) {
        out.write_string("<span class='dp-error'>\{h(error)}</span>")
      } else {
        out.write_string("正在读取本地状态…")
      }
    }
    out.write_string("</div></article>")
  }
  if board.paths.is_empty() {
    return empty(
      "folder", "新建一个项目组", "可把同一需求涉及的前端、后端或工作树放到一起。",
    )
  }
  let status = if board.errors.is_empty() {
    ""
  } else {
    " · \{board.errors.length()} 无法读取"
  }
  "<div class='dp-actions dp-summary'><b>\{board.stats.length()} / \{board.paths.length()} 仓库\{status}</b><span>\{files} 改动</span><span>\{pending} 待审</span><span>\{conflicts} 冲突</span><span class='sum-add'>↑ \{ahead}</span><span class='sum-modify'>↓ \{behind}</span></div>" +
  out.to_string()
}

///|
/// 关闭或切组时立刻停止后续读取，单个已移动的项目不影响其他仓库。
fn next_project(serial : Int32, i : Int32) -> Unit {
  if board.generation != serial || app.dialog != "projects" {
    return
  }
  put("project-rows", project_rows())
  guard board.paths.get(i) is Some(path) else { return }
  request(
    "overview",
    { "path": Json(path) },
    fn(snap : Snapshot) {
      if board.generation != serial || app.dialog != "projects" {
        return
      }
      board.stats[path] = summarize_project(snap)
      next_project(serial, i + 1)
    },
    fail=fn(err) {
      if board.generation != serial || app.dialog != "projects" {
        return
      }
      board.errors[path] = err
      next_project(serial, i + 1)
    },
  )
}

///|
fn show_projects(i : Int32) -> Unit {
  board.generation += 1
  board.index = if i >= 0 && i < board.groups.length() { i } else { -1 }
  board.stats.clear()
  board.errors.clear()
  let selected = board.index
  board.paths = if selected >= 0 {
    board.groups[selected].roots
  } else if app.repo.root != "" {
    [app.repo.root]
  } else {
    []
  }
  let out = StringBuilder()
  out.write_string("<div class='dp-stack'><div class='dp-actions dp-tabs'>")
  if app.repo.root != "" {
    out.write_string(
      button(
        "project-group",
        "folder",
        "当前仓库",
        "",
        data="-1",
        cls="outlined" + active(selected < 0),
      ),
    )
  }
  for n, g in board.groups {
    out.write_string(
      button(
        "project-group",
        "box",
        g.name,
        g.name,
        data=n.to_string(),
        cls="outlined" + active(selected == n),
      ),
    )
  }
  out.write_string(
    button("project-new", "plus", "新建组", "", cls="outlined"),
  )
  out.write_string(
    "</div><div class='dp-stack' id='project-rows' data-keep></div></div>",
  )
  let foot = if selected >= 0 {
    button(
      "project-edit",
      "settings",
      "编辑分组",
      "更名或增减仓库",
      cls="outlined",
    )
  } else {
    ""
  }
  let trees = if app.repo.root != "" {
    button(
      "trees",
      "branch",
      "工作树",
      "当前仓库的工作树",
      cls="outlined",
    )
  } else {
    ""
  }
  modal(
    "projects",
    "多仓库工作台",
    out.to_string(),
    footer="<span class='dp-sub'>上游进度来自本地记录，操作按仓库分别确认。</span>" +
      foot +
      trees +
      button(
        "project-refresh",
        "refresh",
        "刷新",
        "仅刷新本组的本地状态",
        cls="primary",
      ),
  )
  next_project(board.generation, 0)
}

///|
fn projects() -> Unit {
  board.groups = read_saved("project-groups", [])
  show_projects(
    board.groups.search_by(g => g.name == load("project-active")).unwrap_or(-1),
  )
}

///|
fn edit_group(index : Int32) -> Unit {
  board.editing = index
  let old : ProjectGroup = if index >= 0 {
    board.groups[index]
  } else {
    { name: "", roots: [], }
  }
  board.options = old.roots.copy()
  for path in app.recent {
    if !board.options.any(p => same_root(p, path)) {
      board.options.push(path)
    }
  }
  let out = StringBuilder()
  out.write_string(
    "<div class='dp-stack'>" +
    input_row(
      "project-title",
      "分组名称",
      "例如 订单管理",
      initial=old.name,
    ),
  )
  out.write_string("<div class='dp-list dp-options scroll'>")
  for n, path in board.options {
    let on = if old.roots.contains(path) ||
      (index < 0 && same_root(path, app.repo.root)) {
      " checked"
    } else {
      ""
    }
    out.write_string(
      "<label class='dp-box'><input id='project-\{n}' type='checkbox'\{on}><span class='truncate' title='\{h(path)}'>\{h(path)}</span></label>",
    )
  }
  out.write_string(
    "</div><div class='dp-fields'><input id='project-path' type='text' placeholder='其他本地 Git 仓库根目录（可选）'>" +
    button("project-pick", "open", "", "选择仓库根目录", cls="outlined") +
    "</div><small class='dp-sub'>分组只保存在本机。请添加可信的仓库，打开分组时将读取各仓库状态。</small></div>",
  )
  let del = if index < 0 {
    ""
  } else {
    button(
      "project-delete",
      "minus",
      "删除组",
      "只删除本机分组",
      cls="outlined",
    )
  }
  modal(
    "project-edit",
    if index < 0 {
      "新建项目组"
    } else {
      "编辑项目组"
    },
    out.to_string(),
    footer=del +
      button("project-refresh", "", "返回", "", cls="outlined") +
      button("project-save", "check", "保存分组", "", cls="primary"),
  )
}

///|
fn persist_groups(index : Int32) -> Unit {
  let text = Json(board.groups).stringify()
  save("project-groups", text)
  if load("project-groups") != text {
    report("本机存储空间不足，分组未保存。")
    return
  }
  save("project-active", if index < 0 { "" } else { board.groups[index].name })
  show_projects(index)
}

///|
fn save_group() -> Unit {
  let i = board.editing
  let name = value("project-title").trim().to_owned()
  if name == "" || name.length() > 40 {
    report("请输入 1 到 40 个字符的组名。")
    return
  }
  let roots = []
  for n, g in board.groups {
    if i != n && g.name == name {
      report("组名已经存在。")
      return
    }
  }
  for n, path in board.options {
    if checked("project-\{n}") {
      roots.push(path)
    }
  }
  let extra = value("project-path").trim().to_owned()
  if extra != "" && !roots.any(p => same_root(p, extra)) {
    roots.push(extra)
  }
  if roots.is_empty() {
    report("请至少选择或填写一个仓库路径。")
    return
  }
  let group : ProjectGroup = { name, roots, }
  if i < 0 {
    board.groups.push(group)
  } else {
    board.groups[i] = group
  }
  persist_groups(if i < 0 { board.groups.length() - 1 } else { i })
}

///|
fn project_event(key : String, data : String) -> Unit {
  match key {
    "projects" => projects()
    "project-group" => {
      let i = number(data)
      save(
        "project-active",
        if i >= 0 && i < board.groups.length() {
          board.groups[i].name
        } else {
          ""
        },
      )
      show_projects(i)
    }
    "project-refresh" => show_projects(board.index)
    "project-new" => edit_group(-1)
    "project-edit" => edit_group(board.index)
    "project-save" => save_group()
    "project-delete" =>
      if board.editing >= 0 {
        confirm(
          "删除这个项目组？",
          "<p>保留仓库、提交计划和审阅进度。</p>",
          "删除分组",
          fn() {
            board.groups.remove(board.editing) |> ignore
            persist_groups(-1)
          },
        )
      }
    "project-pick" =>
      request("pick", {}, fn(result : Location) {
        if result.path != "" {
          set_input("project-path", result.path)
        }
      })
    "project-push" | "project-pull" | "project-review" => {
      board.generation += 1
      open_repo(data, then=key[8:].to_owned())
    }
    _ => tree_event(key, data)
  }
}
