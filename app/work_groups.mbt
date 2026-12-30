///|
/// 界面仅保存产物浏览和分页状态。@author liy
using @gitcore {type WorkGroups, group_work, is_untracked, fragments}

///|
struct WorkView {
  mut classified : WorkGroups
  mut groups : WorkGroups
  mut conflicts : Array[Change]
  mut artifacts : Bool
  mut offset : Int32
  mut matches : Int32
}

///|
let work : WorkView = {
  classified: { changes: [], candidates: [], generated: [], reasons: {}, },
  groups: { changes: [], candidates: [], generated: [], reasons: {}, },
  conflicts: [],
  artifacts: false,
  offset: 0,
  matches: 0,
}

///|
fn regroup() -> Unit {
  work.classified = group_work(
    app.files,
    load("keep:" + app.repo.root),
    load("skip:" + app.repo.root),
  )
  // 仅 ?? 文件可能被自动归入产物。快照变化时计算一次冲突，避免为每个勾选框扫描整仓。
  work.conflicts = work.classified.changes.filter(f => f.conflict())
  load_lists()
  if work.groups.generated.is_empty() || lists.current != "" {
    work.artifacts = false
  }
}

///|
fn working_group() -> Array[Change] {
  if work.artifacts {
    work.groups.generated
  } else {
    list_members(lists.current)
  }
}

///|
fn browsing_artifacts() -> Bool {
  app.tab == "work" && work.artifacts
}

///|
fn show_artifacts(show : Bool) -> Unit {
  if app.tab != "work" {
    return
  }
  reset_list_tree()
  lists.current = ""
  work.artifacts = show && !work.groups.generated.is_empty()
  render_header()
  render_composer()
  clear_filter()
  app.folded.clear()
  effect("reset", "file-scroll")
  update_seen()
  choose_visible(
    if work.artifacts {
      ""
    } else {
      app.selections.get_or_default("work", "")
    },
    force=true,
    reveal=true,
  )
  render_footer()
}

///|
/// 主树只折叠疑似产物。即使当前没有产物，也能调整新文件分类规则。
fn artifact_bar() -> String {
  let count = work.groups.generated.length()
  if app.tab != "work" || (count == 0 && work.groups.candidates.is_empty()) {
    return ""
  }
  let rules = button(
    "file-rules", "settings", "", "未跟踪文件分类规则",
  )
  if browsing_artifacts() {
    return "<div class='new-tabs'>\{button("back-changes","undo","返回改动","返回改动文件")}\{rules}</div>"
  }
  let link = if count > 0 {
    "<button class='untracked-link' \{action("browse-new","")} title='浏览疑似产物，不参与改动文件全选'>\{icon("folder")}<b>疑似产物</b><span>\{count}</span>浏览\{icon("right")}</button>"
  } else {
    "<span>未跟踪文件分类规则</span>"
  }
  "<div class='artifact-bar'>\{link}\{rules}</div>"
}

///|
fn file_rules() -> Unit {
  let root = app.repo.root
  let body = "<p>只给未跟踪文件分类。自动识别 IDE 配置、target、node_modules、日志、编译缓存和带散列资源的静态输出。疑似产物仍可查看和逐个暂存。</p>" +
    input_row(
      "keep-path",
      "优先显示在改动文件",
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
  show_artifacts(false)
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
  if !browsing_artifacts() {
    return files
  }
  work.matches = files.length()
  let (start, part) = new_page(files, work.offset)
  work.offset = start
  part
}

///|
fn group_pager() -> String {
  if !browsing_artifacts() || work.matches <= 100 {
    return ""
  }
  let end = (work.offset + 100).min(work.matches)
  "<div class='new-pager'>\{button("new-prev","up","","上一页",off=work.offset==0)}<span>\{work.offset+1}–\{end} / \{work.matches} · 仅选本页</span>\{button("new-next","down","","下一页",off=end==work.matches)}</div>"
}

///|
fn turn_page(offset : Int32, prefer~ : String = "") -> Unit {
  if !browsing_artifacts() {
    return
  }
  work.offset = offset
  app.folded.clear()
  effect("reset", "file-scroll")
  choose_visible(prefer, reveal=true)
}
