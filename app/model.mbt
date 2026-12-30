///|
/// DiffPine 的桌面状态和宿主协议。所有视图都以同一个仓库快照为基准。@author liy
#derive(@json.FromJson)
struct Snapshot {
  root : String
  name : String
  branch : String
  tracking : String
  head : String
  state : String
  operation : String
  mergeHead : String
  mergeMessage : String
  author : String
  raw : String
  token : String
  indexStamps : Map[String, String]
  stamps : Map[String, String]
}

///|
#derive(@json.FromJson)
struct Intro {
  initial : String
  git : String
}

///|
#derive(@json.FromJson)
struct Location {
  path : String
}

///|
#derive(@json.FromJson)
struct RawLog {
  raw : String
}

///|
#derive(@json.FromJson)
struct HistoryFiles {
  raw : String
  body : String
}

///|
#derive(@json.FromJson)
struct Preview {
  text : String
  notice : String
  version : String
  canHunk : Bool
  canLines : Bool
  paged : Bool
  blockKeys : Array[String]
  canRestore : Bool
}

///|
#derive(@json.FromJson)
struct WriteResult {
  snapshot : Snapshot
  notice : String
}

///|
#derive(@json.FromJson)
struct Record {
  ticket : String
  label : String
  path : String
  date : String
  before : String
  after : String
  restored : Bool
  index : Bool
}

///|
#derive(@json.FromJson)
struct Records {
  items : Array[Record]
  folder : String
}

///|
/// 记录每个视图的焦点和搜索条件，避免在历史中丢失当前改动的位置。
struct Model {
  mut repo : Snapshot
  mut recent : Array[String]
  mut tab : String
  mut files : Array[Change]
  mut commits : Array[Revision]
  mut selected : String
  mut changes : Array[Change]
  mut body : String
  mut query : String
  mut log_path : String
  mut more : Bool
  mut log_loading : Bool
  mut log_error : String
  mut history_loading : Bool
  mut focus : String
  mut kind : String
  mut search : String
  mut filter : String
  mut preview : Preview
  mut patch : Patch
  mut loading : Bool
  mut busy : Bool
  mut serial : Int32
  mut log_serial : Int32
  mut epoch : Int32
  mut draft : String
  mut reviewed : Map[String, String]
  mut seen : Map[String, Bool]
  folded : Map[String, Bool]
  selections : Map[String, String]
  mut split : Bool
  mut wrap : Bool
  mut compact : Bool
  mut flat : Bool
  mut dark : Bool
  mut context : Int32
  mut dialog : String
  mut confirm : (() -> Unit)?
}

///|
fn blank_preview() -> Preview {
  {
    text: "",
    notice: "",
    version: "",
    canHunk: false,
    canLines: false,
    paged: false,
    blockKeys: [],
    canRestore: false,
  }
}

///|
let app : Model = {
  repo: {
    root: "",
    name: "",
    branch: "",
    tracking: "",
    head: "",
    state: "",
    operation: "",
    mergeHead: "",
    mergeMessage: "",
    author: "",
    raw: "",
    token: "",
    indexStamps: {},
    stamps: {},
  },
  recent: [],
  tab: "work",
  files: [],
  commits: [],
  selected: "",
  changes: [],
  body: "",
  query: "",
  log_path: "",
  more: false,
  log_loading: false,
  log_error: "",
  history_loading: false,
  focus: "",
  kind: "",
  search: "",
  filter: "all",
  preview: blank_preview(),
  patch: parse_patch(""),
  loading: false,
  busy: false,
  serial: 0,
  log_serial: 0,
  epoch: 0,
  draft: "",
  reviewed: {},
  seen: {},
  folded: {},
  selections: {},
  split: false,
  wrap: false,
  compact: true,
  flat: false,
  dark: false,
  context: 3,
  dialog: "",
  confirm: None,
}

///|
fn is_past() -> Bool {
  app.tab == "history"
}

///|
fn is_index() -> Bool {
  app.tab == "index"
}

///|
fn staged_files() -> Array[Change] {
  // 包括其他列表和「暂不提交」的真实暂存项，才能在部分提交时完整保留索引。
  work.classified.changes.filter(f => f.staged())
}

///|
fn read_only() -> Bool {
  app.repo.state != "" || !work.conflicts.is_empty()
}

///|
fn scope_files() -> Array[Change] {
  if is_past() {
    app.changes
  } else if is_index() {
    selected_files()
  } else {
    working_group()
  }
}

///|
/// 审阅标记与工作区文件状态或历史对象绑定。外部编辑后会自动失效。
fn review_key(path : String) -> String {
  if is_past() {
    app.selected + ":" + path
  } else {
    "work:" + path
  }
}

///|
fn file_stamp(path : String) -> String {
  if is_past() {
    app.selected
  } else {
    app.repo.stamps.get_or_default(path, "")
  }
}

///|
fn update_seen() -> Unit {
  app.seen = {}
  for file in scope_files() {
    let done = if is_past() {
      side_reviewed(file.path, "history")
    } else if is_index() {
      side_reviewed(file.path, preview_kind(file))
    } else {
      (!file.pending() || side_reviewed(file.path, "work")) &&
      (!file.staged() || side_reviewed(file.path, "index")) &&
      !file.conflict()
    }
    if done {
      app.seen[file.path] = true
    }
  }
}

///|
fn filtered_files() -> Array[Change] {
  scope_files().filter(f => {
    matches(f, app.search) &&
    (match app.filter {
      "again" | "fresh" | "done" => delta_status(f) == app.filter
      "unseen" => !app.seen.get_or_default(f.path, false)
      "pending" => f.pending()
      "partial" => f.partial()
      "staged" => f.staged()
      "untracked" => is_untracked(f)
      "new" => f.x == "A" && !f.conflict()
      _ => true
    })
  })
}

///|
fn active_file() -> Change? {
  for file in scope_files() {
    if app.focus == file.path {
      return Some(file)
    }
  }
  None
}

///|
fn revision() -> Revision? {
  for item in app.commits {
    if item.id == app.selected {
      return Some(item)
    }
  }
  None
}

///|
fn short_id(value : String) -> String {
  if value.length() > 8 {
    value[:8].to_owned()
  } else {
    value
  }
}
