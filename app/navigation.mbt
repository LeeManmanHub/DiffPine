///|
/// 各视图保持独立的筛选、目录展开和阅读位置。切换项目或分支时不沿用上一份上下文。@author liy
struct ViewPoint {
  path : String
  kind : String
  search : String
  filter : String
  folded : Array[String]
  oid : String
  head : String
  entries : Array[Revision]
  has_more : Bool
  query : String
  log_path : String
  log_folder : Bool
  tree : Double
  log : Double
  artifacts : Bool
  offset : Int32
}

///|
struct Navigation {
  pages : Map[String, ViewPoint]
  mut folder : Bool
  mut returning : ViewPoint?
  mut space : String
  mut watching : Bool
  mut refreshing : Bool
  mut changed : Bool
}

///|
let nav : Navigation = {
  pages: {},
  folder: false,
  returning: None,
  space: "",
  watching: true,
  refreshing: false,
  changed: false,
}

///|
extern "js" fn scroll_top(id : String) -> Double =
  #| id => document.getElementById(id)?.scrollTop || 0

///|
extern "js" fn scroll_to(id : String, top : Double) -> Unit =
  #| (id,top)=>{const el=document.getElementById(id);if(el){el.scrollTop=top}}

///|
fn save_view() -> Unit {
  if app.tab != "" && app.repo.root != "" {
    nav.pages[app.tab] = {
      path: app.focus,
      kind: app.kind,
      search: app.search,
      filter: app.filter,
      folded: app.folded.keys().to_array(),
      oid: app.selected,
      head: app.repo.head,
      entries: if is_past() {
        app.commits.copy()
      } else {
        []
      },
      has_more: app.more,
      query: app.query,
      log_path: app.log_path,
      log_folder: nav.folder,
      tree: scroll_top("file-scroll"),
      log: scroll_top("history-scroll"),
      artifacts: browsing_artifacts(),
      offset: work.offset,
    }
  }
}

///|
/// 历史已加载多页时保留整份列表。同一 HEAD 的不可变提交可直接复用，文件差异仍向 Git 读取。
fn resume_log() -> Bool {
  guard nav.returning is Some(view) &&
    view.head == app.repo.head &&
    view.oid != "" &&
    view.entries.any(entry => entry.id == view.oid) &&
    view.log_path == app.log_path &&
    view.query == app.query &&
    view.log_folder == nav.folder else {
    return false
  }
  app.commits = view.entries.copy()
  app.more = view.has_more
  app.log_error = ""
  choose_commit(view.oid)
  true
}

///|
fn restore_view() -> Unit {
  guard nav.returning is Some(view) else { return }
  if is_past() && view.oid != app.selected {
    nav.returning = None
    return
  }
  app.search = view.search
  app.filter = view.filter
  work.artifacts = view.artifacts && lists.current == "" && !work.groups.generated.is_empty()
  work.offset = view.offset
  app.folded.clear()
  for path in view.folded {
    app.folded[path] = true
  }
}

///|
fn restore_tree_scroll() -> Unit {
  if nav.returning is Some(view) {
    scroll_to("file-scroll", view.tree)
    scroll_to("history-scroll", view.log)
    nav.returning = None
  }
}

///|
fn show_path_history(path : String, folder : Bool) -> Unit {
  nav.folder = folder
  app.log_path = path
  app.query = ""
  nav.pages.remove("history")
  switch_tab("history", remember=true)
}

///|
fn folder_summary(dir : Folder) -> String {
  "新增 \{dir.added} · 修改或移动 \{dir.modified} · 删除 \{dir.deleted} · 未跟踪 \{dir.fresh} · 冲突 \{dir.conflicts} · 部分暂存 \{dir.partial}"
}

///|
fn folder_numbers(dir : Folder) -> String {
  let out = StringBuilder()
  out.write_string("<span class='dir-tally'>")
  for
    item in [
      ("add", "+", dir.added),
      ("modify", "~", dir.modified),
      ("delete", "−", dir.deleted),
      ("fresh", "?", dir.fresh),
      ("delete", "!", dir.conflicts),
      ("partial-count", "◐", dir.partial),
    ] {
    if item.2 > 0 {
      out.write_string("<i class='sum-\{item.0}'>\{item.1}\{item.2}</i>")
    }
  }
  out.write_string("</span>")
  out.to_string()
}

///|
/// 宿主合并文件系统事件。弹窗与输入法编辑期间将刷新延迟到下一次安全时机。
extern "js" fn watch_tick(done : () -> Unit) -> Unit =
  #| done => {setTimeout(done, 200)}

///|
fn retry_watch() -> Unit {
  if nav.changed {
    watch_tick(drain_watch)
  }
}

///|
fn watch_changed() -> Unit {
  if !nav.watching || app.repo.root == "" {
    return
  }
  nav.changed = true
  drain_watch()
}

///|
fn drain_watch() -> Unit {
  if nav.changed &&
    !nav.refreshing &&
    app.dialog == "" &&
    !app.busy &&
    nav.watching {
    nav.changed = false
    refresh(automatic=true)
  }
}
