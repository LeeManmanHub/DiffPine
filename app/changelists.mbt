///|
/// 仅在本机按工作树保存相对路径，不向仓库写入规则。空名称表示默认列表。@author liy
#derive(ToJson, @json.FromJson)
struct ListBook {
  names : Array[String]
  paths : Map[String, String]
}

///|
let hold_name = "暂不提交"

///|
fn empty_book() -> ListBook {
  { names: [hold_name], paths: {}, }
}

///|
struct ListState {
  mut book : ListBook
  mut saved : String
  mut valid : Bool
  mut current : String
  mut groups : Map[String, Array[Change]]
  mut owners : Map[String, String]
  mut moving : Array[Change]
  mut editing : String
}

///|
let lists : ListState = {
  book: empty_book(),
  saved: "",
  valid: true,
  current: "",
  groups: {},
  owners: {},
  moving: [],
  editing: "",
}

///|
fn list_key(root : String) -> String {
  "changelists:" + normalized_root(root)
}

///|
fn list_label(name : String) -> String {
  if name == "" {
    "默认变更"
  } else {
    name
  }
}

///|
fn valid_list_name(name : String) -> Bool {
  name != "" &&
  name.trim().to_owned() == name &&
  name.length() <= 50 &&
  name != "默认变更" &&
  name != hold_name &&
  !name.contains("\n") &&
  !name.contains("\r") &&
  !name.contains(@gitcore.nul)
}

///|
/// 读不到原来的分组时不能把原本排除的文件自动纳入提交。
fn parse_book(raw : String) -> ListBook? {
  if raw == "" {
    return Some(empty_book())
  }
  let book : ListBook = @json.from_json(@json.parse(raw)) catch {
    _ => return None
  }
  guard book.names.get(0) == Some(hold_name) else { return None }
  let used : Map[String, Bool] = Map([])
  for i, name in book.names {
    if (i != 0 && !valid_list_name(name)) || used.contains(name.to_lower()) {
      return None
    }
    used[name.to_lower()] = true
  }
  for path, name in book.paths {
    if path == "" || !book.names.contains(name) {
      return None
    }
  }
  Some(book)
}

///|
/// 重命名两端在同一次提交中处理。复制出来的新文件不继承原路径的排除状态。
fn list_owner(book : ListBook, file : Change) -> String {
  let name = book.paths.get_or_default(file.path, "")
  if file.old != "" && (file.x == "R" || file.y == "R") {
    let old = book.paths.get_or_default(file.old, "")
    if name == "" || old == hold_name {
      return old
    }
  }
  name
}

///|
fn list_members(name : String) -> Array[Change] {
  lists.groups.get_or_default(name, [])
}

///|
fn in_hold() -> Bool {
  !is_past() && lists.current == hold_name
}

///|
/// 显式分组优先于未跟踪产物推断。例如暂存新增的 .iml 被外部取消暂存，仍可在原列表找回。
/// 保留原始分类，移除绑定时直接恢复，常规列表移动无需重新扫描所有产物。
fn prefer_lists(group : WorkGroups, book : ListBook) -> WorkGroups {
  if !book.paths.keys().any(path => group.reasons.contains(path)) {
    return group
  }
  let changes = group.changes.copy()
  let candidates = group.candidates.copy()
  let generated = []
  for file in group.generated {
    if book.paths.contains(file.path) {
      changes.push(file)
      candidates.push(file)
    } else {
      generated.push(file)
    }
  }
  { changes, candidates, generated, reasons: group.reasons, }
}

///|
/// 建立当前快照的列表索引。未分配的产物沿用原有分页，不逐项渲染。
fn partition_lists(
  group : WorkGroups,
  book : ListBook,
  all~ : Bool,
) -> (Map[String, Array[Change]], Map[String, String]) {
  let groups : Map[String, Array[Change]] = { "": [] }
  let owners : Map[String, String] = Map([])
  for name in book.names {
    groups[name] = []
  }
  for file in group.changes {
    let name = list_owner(book, file)
    if name != "" {
      owners[file.path] = name
    }
    groups[if all || file.conflict() { "" } else { name }].push(file)
  }
  (groups, owners)
}

///|
fn load_lists() -> Unit {
  lists.saved = load(list_key(app.repo.root))
  let parsed = parse_book(lists.saved)
  lists.valid = parsed is Some(_)
  lists.book = parsed.unwrap_or(empty_book())
  work.groups = prefer_lists(work.classified, lists.book)
  let all = merging() || read_only()
  if all || !lists.book.names.contains(lists.current) {
    lists.current = ""
  }
  let (groups, owners) = partition_lists(work.groups, lists.book, all~)
  lists.groups = groups
  lists.owners = owners
}

///|
fn assigned_list(path : String) -> String {
  lists.owners.get_or_default(path, lists.book.paths.get_or_default(path, ""))
}

///|
fn list_allows(path : String) -> Bool {
  lists.valid &&
  lists.current != hold_name &&
  assigned_list(path) == lists.current
}

///|
/// 窗口间共享本机设置。提交确认或保存前再核对，避免另一个窗口已移动的路径被提交。
fn lists_current() -> Bool {
  if !lists.valid {
    report(
      "无法读取本机变更列表，已暂停提交。请在变更列表中检查设置。",
    )
    return false
  }
  if load(list_key(app.repo.root)) != lists.saved {
    report(
      "另一个窗口已更新变更列表，请刷新仓库后重新核对。",
    )
    return false
  }
  true
}

///|
fn check_list_scope(paths : Array[String]) -> Bool {
  if !lists_current() {
    return false
  }
  for path in paths {
    if !list_allows(path) {
      report(
        "「\{path}」在「\{list_label(assigned_list(path))}」中，请先移回当前列表或从提交计划移除。",
      )
      return false
    }
  }
  true
}

///|
fn changed_book(
  book : ListBook,
  files : Array[Change],
  dest : String,
) -> ListBook {
  let paths = book.paths.copy()
  for file in files {
    if file.old != "" && (file.x == "R" || file.y == "R") {
      paths.remove(file.old)
    }
    if dest == "" {
      paths.remove(file.path)
    } else {
      paths[file.path] = dest
    }
  }
  { names: book.names.copy(), paths, }
}

///|
/// 本机移动只撤销勾选。即使原先已暂存，移回默认列表也需要主动重新勾选。
fn save_book(next : ListBook, moved : Array[Change]) -> Bool {
  if !lists_current() {
    return false
  }
  let text = Json(next).stringify()
  let key = list_key(app.repo.root)
  save(key, text)
  if load(key) != text {
    report(
      "本机变更列表保存失败，请检查本地存储空间。没有移动文件。",
    )
    return false
  }
  for file in moved {
    choice.pending.remove(file.path)
    if file.staged() {
      choice.excluded[file.path] = true
    }
  }
  if !moved.is_empty() {
    save_exclusions()
  }
  load_lists()
  lists.moving = []
  nav.pages.remove("index")
  nav.pages.remove("work")
  true
}

///|
fn change_list(name : String) -> Unit {
  if name != "" && !lists.book.names.contains(name) {
    return
  }
  if app.dialog != "" {
    close_dialog()
  }
  lists.current = name
  lists.moving = []
  nav.pages.remove("index")
  nav.pages.remove("work")
  switch_tab("work")
}

///|
fn move_changes(dest : String, create~ : Bool = false) -> Unit {
  let files = lists.moving
  if files.is_empty() || dest == lists.current || read_only() {
    return
  }
  let next = changed_book(lists.book, files, dest)
  if create {
    next.names.push(dest)
  } else if dest != "" && !next.names.contains(dest) {
    return
  }
  if !save_book(next, files) {
    return
  }
  reset_list_tree()
  close_dialog()
  if lists.current != "" && list_members(lists.current).is_empty() {
    change_list("")
  } else if is_index() && selected_files().is_empty() {
    switch_tab("work")
  } else {
    clear_matches()
    end_reader()
    update_seen()
    render_header()
    render_composer()
    choose_visible(app.focus, force=true)
    render_footer()
  }
  toast(
    "已将 \{files.length()} 个文件移至「\{list_label(dest)}」，Git 状态未变",
  )
}
