///|
/// 文件树渲染。目录勾选、展开、选择文件是三个互相独立的操作。@author liy
fn checkbox(state : String, path : String, dir : Bool) -> String {
  if is_past() || (in_hold() && !list_tree.picking) || list_tree.collapsed {
    return ""
  }
  let glyph = match state {
    "mixed" => "minus"
    "on" => "check"
    _ => ""
  }
  let checked = match state {
    "on" => "true"
    "mixed" => "mixed"
    _ => "false"
  }
  let key = if list_tree.picking {
    if dir { "cl-pick-dir" } else { "cl-pick" }
  } else if dir { "toggle-dir" } else { "toggle-file" }
  let tip = if list_tree.picking {
    if state == "on" { "取消移动选择" } else { "选入批量移动" }
  } else { match state {
    "locked" => "只读"
    "on" => "移出本次提交，保留 Git 状态"
    _ => "选入本次提交"
  } }
  let locked = state == "locked" || read_only()
  "<button class='check \{state}' role='checkbox' aria-checked='\{checked}' title='\{tip}' aria-label='\{tip} \{h(path)}' \{action(key,path)}\{disabled(locked)}>\{icon(glyph)}</button>"
}

///|
fn file_row(out : StringBuilder, file : Change, level : Int32) -> Unit {
  let path = file.path
  let label = if review.modules {
    filename(path)
  } else if app.flat {
    path
  } else {
    filename(path)
  }
  let code = file.kind((is_index() && file.staged()) || is_past())
  let state = if file.conflict() {
    "locked"
  } else if tree_checked(file) {
    "on"
  } else {
    "off"
  }
  let seen = app.seen.get_or_default(path, false)
  let desc = if browsing_artifacts() {
    path + " · " + work.groups.reasons.get_or_default(path, "")
  } else if file.old == "" {
    path
  } else {
    file.old + " → " + path
  }
  out.write_string(
    "<div class='row file\{active(in_reader(path) || (path == app.focus && reader.files.is_empty()))}' style='--level:\{level}' title='\{h(desc)} · \{status_name(code)}'>",
  )
  out.write_string("<span class='space'></span>\{checkbox(state,path,false)}")
  let entry = if file.conflict() && !is_past() {
    " data-unmerged='1'"
  } else {
    ""
  }
  out.write_string(
    "<button class='file-name'\{entry}\{drag_attribute()} \{action("select",path)}>\{file_icon(path)}<span class='truncate'>\{h(label)}</span>",
  )
  let plans = if is_past() { "" } else { batch_names(file.path) }
  if plans != "" {
    out.write_string(
      "<span class='in-plan' title='提交计划 · \{h(plans)}'>\{icon("box")}</span>",
    )
  }
  if file.partial() && !is_past() {
    out.write_string("<span class='partial'>部分暂存</span>")
  } else if file.staged() && !is_past() && !is_index() {
    out.write_string("<span class='index-label'>已暂存</span>")
  }
  if !seen && was_reviewed(file) {
    out.write_string(
      "<span class='partial' title='有新改动或尚有区块未审'>待复查</span>",
    )
  }
  if seen {
    out.write_string(
      "<span class='seen' title='已审阅'>\{icon("check")}</span>",
    )
  }
  if is_untracked(file) {
    out.write_string("<span class='status st-new fresh-file'>未跟踪</span>")
  } else {
    out.write_string(badge(code))
  }
  out.write_string("</button></div>")
}

///|
/// 压缩只有单个子目录的链；存在直系文件时保留该层。
fn show_folder(out : StringBuilder, first : Folder, level : Int32) -> Unit {
  let mut dir = first
  let mut label = filename(dir.path)
  if app.compact {
    while dir.files.is_empty() && dir.dirs.length() == 1 {
      let children = dir.dirs.values().to_array()
      dir = children[0]
      label += "/" + filename(dir.path)
    }
  }
  let collapsed = app.folded.get_or_default(dir.path, false) && app.search == ""
  let chevron = if collapsed { "right" } else { "down" }
  let glyph = if collapsed { "folder" } else { "folder-open" }
  let attr = action("fold", dir.path)
  let name = h(dir.path)
  out.write_string(
    "<div class='row directory' data-first='\{h(first.path)}' style='--level:\{level}' title='\{name} · \{dir.seen}/\{dir.count} 已审阅\n\{folder_summary(dir)}'>",
  )
  out.write_string(
    "<button class='space' \{attr} aria-expanded='\{!collapsed}' aria-label='展开或折叠 \{name}'>\{icon(chevron)}</button>",
  )
  out.write_string(checkbox(dir.check(), dir.path, true))
  out.write_string(
    "<button class='file-name'\{drag_attribute()} \{action("read-dir",dir.path)} aria-label='连续查看 \{name}'><span class='dir-icon'>\{icon(glyph)}</span><span class='truncate'>\{h(label)}</span>\{if collapsed {folder_numbers(dir)} else {""}}<small class='folder-progress\{active(dir.seen == dir.count)}'>\{dir.seen}/\{dir.count}</small></button></div>",
  )
  if !collapsed {
    show_children(out, dir, level + 1)
  }
}

///|
fn show_children(out : StringBuilder, dir : Folder, level : Int32) -> Unit {
  let children = dir.dirs.values().to_array()
  children.sort_by((a, b) => {
    a.path.to_lower().lexical_compare(b.path.to_lower())
  })
  for child in children {
    show_folder(out, child, level)
  }
  dir.files.sort_by((a, b) => {
    a.path.to_lower().lexical_compare(b.path.to_lower())
  })
  for file in dir.files {
    file_row(out, file, level)
  }
}

///|
fn filter_option(key : String, title : String) -> String {
  let chosen = if app.filter == key { " selected" } else { "" }
  "<option value='\{key}'\{chosen}>\{title}</option>"
}

///|
fn render_tree() -> Unit {
  let files = visible_files()
  let tree = make_tree(files, app.seen)
  let count = scope_files().length()
  let title = if list_tree.picking {
    "批量移动"
  } else if is_past() {
    "本次变更"
  } else if is_index() {
    "本次提交"
  } else if browsing_artifacts() {
    "疑似产物"
  } else {
    "改动文件"
  }
  let stats = if browsing_artifacts() {
    "\{work.matches}"
  } else if count == tree.count {
    "\{count}"
  } else {
    "\{tree.count} / \{count}"
  }
  let out = StringBuilder()
  out.write_string(
    "<div class='section-title'>\{checkbox(tree.check(),"",true)}<b>\{title}</b><span class='qty'>\{stats}</span><div class='tools end'>",
  )
  out.write_string(
    button(
      "read-dir",
      "doc",
      "",
      "连续预览当前列表",
      off=files.is_empty(),
    ),
  )
  out.write_string(
    button(
      "find-code",
      "search",
      "",
      "搜索改动内容  \{shortcut("find-code")}",
      off=files.is_empty(),
    ),
  )
  if !app.flat && !review.modules {
    let folding = app.folded.is_empty()
    out.write_string(
      button(
        "fold-all",
        if folding {
          "collapse"
        } else {
          "expand"
        },
        "",
        if folding {
          "全部折叠"
        } else {
          "全部展开"
        },
        off=app.search != "",
      ),
    )
  }
  out.write_string(
    button(
      "flat",
      if app.flat {
        "tree"
      } else {
        "list"
      },
      "",
      if app.flat {
        "目录树"
      } else {
        "切换为路径列表"
      },
    ),
  )
  out.write_string(
    "</div></div><div class='finder'><label>\{icon("search")}<input id='filter' type='search' spellcheck='false' value='\{h(app.search)}' placeholder='筛选路径或文件名' title='搜索文件  \{shortcut("focus-filter")}'></label>",
  )
  out.write_string(
    "<select id='scope' title='筛选范围'>\{filter_option("all","全部")}\{filter_option("unseen","未审阅")}",
  )
  out.write_string(
    filter_option("again", "待复查") +
    filter_option("fresh", "首次审阅") +
    filter_option("done", "已审阅"),
  )
  if !is_index() && !is_past() && !browsing_artifacts() {
    out.write_string(
      filter_option("pending", "未暂存") +
      filter_option("staged", "已暂存") +
      filter_option("partial", "部分暂存") +
      filter_option("untracked", "未跟踪") +
      filter_option("new", "已添加"),
    )
  }
  out.write_string(
    "</select></div>\{review_bar()}\{list_bar()}",
  )
  if list_tree_enabled() {
    out.write_string("<div class='cl-bar cl-stack scroll' id='cl-stack' data-keep>")
    list_heads(out, before=true)
  }
  if browsing_artifacts() { out.write_string(artifact_bar()+group_pager()) }
  let hidden = if list_tree.collapsed && list_tree_enabled() { " hidden" } else { "" }
  out.write_string("<div class='scroll tree-scroll' id='file-scroll' data-keep\{hidden}>")
  if files.is_empty() {
    if app.history_loading {
      out.write_string("<div class='loading'>正在读取提交…</div>")
    } else if count > 0 {
      out.write_string(
        "<div class='no-results'>没有符合条件的文件\{button("reset-filter","","清除筛选","",cls="outlined")}</div>",
      )
    } else {
      out.write_string(
        "<div class='no-results'>\{if is_index() { "勾选文件后会显示在这里" } else if is_past() { "没有文件改动" } else if lists.current != "" { "此列表暂无改动" } else if !work.groups.changes.is_empty() { "其他列表中还有改动" } else if !work.groups.generated.is_empty() {"只有疑似产物"} else { "没有待提交的文件" }}</div>",
      )
    }
  } else if review.modules {
    render_modules(out, files)
  } else if app.flat {
    files.sort_by((a, b) => a.path.to_lower().lexical_compare(b.path.to_lower()))
    for file in files {
      file_row(out, file, 0)
    }
  } else {
    show_children(out, tree, 0)
  }
  out.write_string("</div>")
  list_heads(out, before=false)
  if !browsing_artifacts() {
    out.write_string(artifact_bar())
  }
  if list_tree_enabled() { out.write_string("</div>") }
  put("explorer", out.to_string())
}

///|
fn render_history() -> Unit {
  if !is_past() {
    put("history", "")
    return
  }
  let out = StringBuilder()
  out.write_string(
    "<div class='section-title'><b>提交记录</b><span class='qty'>\{app.commits.length()}\{if app.more { "+" } else { "" }}</span><div class='tools end'>",
  )
  out.write_string(
    button("graph", "branch", "", "分支图与引用日志") +
    button("compare-form", "split", "", "比较任意两个版本"),
  )
  out.write_string(
    button(
      "clear-log",
      "reset",
      "",
      "清除历史筛选",
      off=app.log_path == "" && app.query == "",
    ),
  )
  out.write_string(
    "</div></div><div class='finder log-search'><label>\{icon("search")}<input type='search' id='log-input' value='\{h(app.query)}' placeholder='说明、哈希、@作者、代码:关键词' title='按回车搜索，代码:关键词 只查实际增删行' spellcheck='false'></label>\{button("search-log","arrow","","搜索提交")}</div>",
  )
  if app.log_path != "" {
    out.write_string(
      "<button class='log-chip' data-action='all-history' title='取消文件筛选 · \{h(app.log_path)}'>\{icon(if nav.folder {"folder"} else {"file"})}<span class='truncate'>\{h(if nav.folder {app.log_path} else {filename(app.log_path)})}</span>\{icon("close")}</button>",
    )
  }
  out.write_string(
    "<div class='scroll log-scroll' id='history-scroll' data-keep>",
  )
  for item in app.commits {
    let when = local_date(item.date)
    let label = if item.title == "" {
      "（无提交说明）"
    } else {
      item.title
    }
    let head = if item.id == app.repo.head { "<em>HEAD</em>" } else { "" }
    out.write_string(
      "<button class='log-item\{active(item.id == app.selected)}' \{action("revision",item.id)} title='\{h(label)}\n\{h(item.author)}  ·  \{h(when)}\n\{item.id}'>",
    )
    out.write_string(
      "<span class='timeline'></span><span class='log-line'>\{head}<code>\{short_id(item.id)}</code><time>\{h(when)}</time></span><b>\{h(label)}</b><small>\{h(item.author)}</small></button>",
    )
  }
  if app.log_loading {
    out.write_string("<div class='loading'>正在读取历史…</div>")
  } else if app.log_error != "" {
    out.write_string(empty("alert", "读取失败", app.log_error))
  } else if app.commits.is_empty() {
    out.write_string(
      empty(
        "history",
        "暂无记录",
        if app.repo.head == "" {
          "此仓库还没有提交。"
        } else {
          "换个关键词试试。"
        },
      ),
    )
  } else if app.more {
    out.write_string(
      button("more-log", "down", "加载更早的提交", "", cls="more"),
    )
  }
  out.write_string("</div>")
  put("history", out.to_string())
}
