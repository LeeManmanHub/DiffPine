///|
/// Git 的完整状态始终保留。仅在工作区按跟踪状态组织显示、导航和批量暂存范围。@author liy
struct WorkGroups {
  tracked : Array[Change]
  candidates : Array[Change]
  generated : Array[Change]
  reasons : Map[String, String]
}

///|
struct WorkView {
  mut groups : WorkGroups
  mut mode : String
  mut offset : Int32
  mut matches : Int32
}

///|
let work : WorkView = {
  groups: { tracked: [], candidates: [], generated: [], reasons: {}, },
  mode: "tracked",
  offset: 0,
  matches: 0,
}

///|
/// 识别 Vite 等工具生成的散列资源。单独出现 static、assets 或 index.html 不作为依据。
fn bundle_root(path : String) -> String? {
  let dir = dirname(path)
  if filename(dir) != "assets" {
    return None
  }
  let file = filename(path)
  let parts = file.split(".").to_array()
  if parts.length() < 2 {
    return None
  }
  let base = parts[0]
  if base.length() < 10 || base[base.length() - 9:base.length() - 8] != "-" {
    return None
  }
  let token = base[base.length() - 8:].to_owned()
  if !token
    .iter()
    .all(c => {
      (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-'
    }) {
    return None
  }
  Some(dirname(dir))
}

///|
/// 只在同一输出目录存在入口文件和多份带散列的资源时分组。保留独立手写静态页。
fn generated_roots(files : Array[Change]) -> Map[String, Bool] {
  let entries : Map[String, Bool] = Map([])
  let bundles : Map[String, Int32] = Map([])
  for f in files {
    let path = f.path.to_lower()
    if filename(path) == "index.html" {
      let dir = dirname(path)
      if filename(dir) == "static" {
        entries[dir] = true
      }
    } else if bundle_root(path) is Some(dir) {
      bundles[dir] = bundles.get_or_default(dir, 0) + 1
    }
  }
  let result : Map[String, Bool] = Map([])
  for root, _ in entries {
    if bundles.get_or_default(root, 0) >= 5 {
      result[root] = true
    }
  }
  result
}

///|
fn local_artifact(path : String, roots : Map[String, Bool]) -> String {
  let name = filename(path)
  if name.has_suffix(".iml") ||
    name.has_suffix(".iws") ||
    name == ".ds_store" ||
    name == "thumbs.db" {
    return "本机配置"
  }
  if name.has_suffix(".log") ||
    name.has_suffix(".log.gz") ||
    name.has_suffix(".class") ||
    name.has_suffix(".pyc") ||
    name.has_suffix(".tsbuildinfo") {
    return "日志或编译缓存"
  }
  let mut dir = dirname(path)
  while dir != "" {
    match filename(dir) {
      ".idea" | ".vscode" | ".vs" | ".settings" => return "编辑器配置"
      "target"
      | "dist"
      | "build"
      | "out"
      | ".gradle"
      | ".next"
      | ".nuxt"
      | ".vite"
      | "coverage"
      | "__pycache__"
      | ".pytest_cache"
      | ".cache" => return "构建输出或缓存"
      "node_modules" | ".venv" => return "依赖目录"
      "static" if roots.contains(dir) =>
        return "同目录存在入口页和多份打包资源"
      _ => ()
    }
    dir = dirname(dir)
  }
  ""
}

///|
fn fragments(raw : String) -> Array[String] {
  raw
  .replace_all(old="\\", new="/")
  .split("|")
  .map(s => s.trim().to_owned().to_lower())
  .filter(s => s != "")
  .to_array()
}

///|
fn group_work(
  files : Array[Change],
  include_rules : String,
  exclude : String,
) -> WorkGroups {
  let groups : WorkGroups = {
    tracked: [],
    candidates: [],
    generated: [],
    reasons: {},
  }
  let unknown = []
  for f in files {
    // 暂存删除后同名文件又出现的 D? 状态也必须保留在主列表。
    if f.x == "?" && f.y == "?" {
      unknown.push(f)
    } else {
      groups.tracked.push(f)
    }
  }
  let roots = generated_roots(unknown)
  let keep = fragments(include_rules)
  let skip = fragments(exclude)
  for f in unknown {
    let path = f.path.to_lower()
    let reason = if keep.any(s => path.contains(s)) {
      ""
    } else if skip.any(s => path.contains(s)) {
      "项目自定义规则"
    } else {
      local_artifact(path, roots)
    }
    if reason == "" {
      groups.candidates.push(f)
    } else {
      groups.generated.push(f)
      groups.reasons[f.path] = reason
    }
  }
  groups
}

///|
fn regroup() -> Unit {
  work.groups = group_work(
    app.files,
    load("keep:" + app.repo.root),
    load("skip:" + app.repo.root),
  )
  if working_group().is_empty() {
    work.mode = "tracked"
  }
}

///|
fn working_group() -> Array[Change] {
  match work.mode {
    "candidates" => work.groups.candidates
    "generated" => work.groups.generated
    _ => work.groups.tracked
  }
}

///|
fn browsing_new() -> Bool {
  app.tab == "work" && work.mode != "tracked"
}

///|
fn untracked_count() -> Int32 {
  work.groups.candidates.length() + work.groups.generated.length()
}

///|
fn show_group(mode : String) -> Unit {
  if app.tab != "work" {
    return
  }
  let previous = app.focus
  if work.mode == "tracked" {
    app.selections["tracked"] = previous
  }
  work.mode = mode
  if working_group().is_empty() {
    work.mode = "tracked"
  }
  clear_filter()
  app.folded.clear()
  effect("reset", "file-scroll")
  update_seen()
  choose_visible(
    if work.mode == "tracked" {
      app.selections.get_or_default("tracked", "")
    } else {
      previous
    },
    force=true,
    reveal=true,
  )
  render_footer()
}

///|
fn untracked_bar() -> String {
  if app.tab != "work" || untracked_count() == 0 {
    return ""
  }
  let count = work.groups.candidates.length()
  if !browsing_new() {
    return "<button class='untracked-link' \{action("browse-new","")} title='未跟踪文件单独管理，不参与改动文件全选'>\{icon("folder")}<b>未跟踪文件</b><span>\{untracked_count()}</span><em>待确认 \{count}</em>浏览\{icon("right")}</button>"
  }
  "<div class='new-tabs'>\{button("work-group","undo","返回改动","返回改动文件",data="tracked")}\{button("work-group","","待确认 \{count}","待确认的新文件",data="candidates",cls=active(work.mode=="candidates"),off=count==0)}\{button("work-group","","疑似产物 \{work.groups.generated.length()}","疑似构建产物和本机配置",data="generated",cls=active(work.mode=="generated"),off=work.groups.generated.is_empty())}\{button("file-rules","settings","","未跟踪文件分类规则")}</div>"
}

///|
fn file_rules() -> Unit {
  let root = app.repo.root
  let body = "<p>只给未跟踪文件分类。自动识别 IDE 配置、target、node_modules、日志、编译缓存和带散列资源的静态输出。疑似产物仍可查看和逐个暂存。</p>" +
    input_row(
      "keep-path",
      "优先放入待确认",
      "例如 tools/build/ | project.iml",
      initial=load("keep:" + root),
    ) +
    input_row(
      "skip-path",
      "放入疑似产物",
      "例如 generated/ | local-config/",
      initial=load("skip:" + root),
    ) +
    "<p class='subtle'>填写路径片段，用 | 分隔，不区分大小写。仅本机当前项目生效，不修改 .gitignore 或磁盘文件，也不影响 Stash 与检查点的范围。</p>"
  modal(
    "file-rules",
    "未跟踪文件分类",
    body,
    footer=button("dismiss", "", "取消", "", cls="outlined") +
      button("save-file-rules", "", "保存分类", "", cls="primary"),
  )
}

///|
fn save_file_rules() -> Unit {
  let root = app.repo.root
  save("keep:" + root, value("keep-path"))
  save("skip:" + root, value("skip-path"))
  close_dialog()
  regroup()
  show_group(
    if work.groups.candidates.is_empty() {
      "generated"
    } else {
      "candidates"
    },
  )
}

///|
/// 先筛完整组，再限制本页可见路径。全选、目录勾选和连续预览使用同一范围。
fn new_page(files : Array[Change], offset : Int32) -> (Int32, Array[Change]) {
  let start = offset.max(0).min((files.length() - 1).max(0) / 100 * 100)
  (start, files[start:(start + 100).min(files.length())].to_owned())
}

///|
fn visible_files() -> Array[Change] {
  let files = filtered_files()
  if !browsing_new() {
    return files
  }
  work.matches = files.length()
  let (start, part) = new_page(files, work.offset)
  work.offset = start
  part
}

///|
fn group_pager() -> String {
  if !browsing_new() || work.matches <= 100 {
    return ""
  }
  let end = (work.offset + 100).min(work.matches)
  "<div class='new-pager'>\{button("new-prev","up","","上一页",off=work.offset==0)}<span>\{work.offset+1}–\{end} / \{work.matches} · 仅选本页</span>\{button("new-next","down","","下一页",off=end==work.matches)}</div>"
}

///|
fn turn_page(offset : Int32, prefer~ : String = "") -> Unit {
  if !browsing_new() {
    return
  }
  work.offset = offset
  app.folded.clear()
  effect("reset", "file-scroll")
  choose_visible(prefer, reveal=true)
}
