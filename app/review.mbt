///|
/// 项目和分支隔离。只保留变化行摘要、路径和位置，不在浏览器保存代码。@author liy
struct ReviewState {
  mut blocks : Map[String, Array[String]]
  mut ids : Array[String]
  mut pending : Bool
  mut cursor : Cursor
  mut rules : Array[Rule]
  mut modules : Bool
}

///|
#derive(ToJson, @json.FromJson)
struct Cursor {
  tab : String
  path : String
  kind : String
  oid : String
}

///|
let review : ReviewState = {
  blocks: {},
  ids: [],
  pending: false,
  rules: [],
  modules: false,
  cursor: { tab: "work", path: "", kind: "", oid: "", },
}

///|
using @gitcore {block_ids}

///|
fn block_key(kind : String) -> String {
  review_key(app.focus) + "|" + kind
}

///|
/// 两份差异独立标记。工作区的进度只有在所有可见版本均已读后才计入。
fn version_key(path : String, kind : String) -> String {
  if !is_past() && kind == "index" {
    "work-index:" + path
  } else {
    review_key(path)
  }
}

///|
fn version_stamp(path : String, kind : String) -> String {
  if kind == "index" {
    app.repo.indexStamps.get_or_default(path, "")
  } else {
    file_stamp(path)
  }
}

///|
fn side_reviewed(path : String, kind : String) -> Bool {
  let stamp = version_stamp(path, kind)
  stamp != "" && app.reviewed.get(version_key(path, kind)) == Some(stamp)
}

///|
fn known_blocks() -> Map[String, Bool] {
  let marks : Map[String, Bool] = Map([])
  let list = if side_reviewed(app.focus, app.kind) {
    review.ids
  } else {
    review.blocks.get_or_default(block_key(app.kind), [])
  }
  for key in list {
    marks[key] = true
  }
  marks
}

///|
fn store_blocks() -> Unit {
  if review.blocks.length() > 1800 {
    let keys = review.blocks.keys().to_array()
    for i = 0; i < 200; i = i + 1 {
      review.blocks.remove(keys[i])
    }
  }
  save(branch_key("blocks", app.repo), Json(review.blocks).stringify())
}

///|
fn mark_block(index : Int32) -> Unit {
  guard review.ids.get(index) is Some(id) &&
    !app.loading &&
    reader.files.is_empty() else {
    return
  }
  let marked = known_blocks()
  if marked.contains(id) {
    marked.remove(id)
  } else {
    marked[id] = true
  }
  let kept = review.ids.filter(k => marked.contains(k))
  review.blocks[block_key(app.kind)] = kept
  store_blocks()
  let key = version_key(app.focus, app.kind)
  if kept.length() == review.ids.length() {
    app.reviewed[key] = version_stamp(app.focus, app.kind)
  } else {
    app.reviewed.remove(key)
  }
  finish_marks()
}

///|
fn was_side_reviewed(path : String, kind : String) -> Bool {
  app.reviewed.contains(version_key(path, kind)) ||
  !review.blocks.get_or_default(review_key(path) + "|" + kind, []).is_empty()
}

///|
/// 只检查当前范围内仍然存在的版本。暂存内容提交后，不把剩余的磁盘改动误报为已读后变化。
fn was_reviewed(file : Change) -> Bool {
  if is_past() || is_index() {
    return was_side_reviewed(file.path, preview_kind(file))
  }
  (file.staged() && was_side_reviewed(file.path, "index")) ||
  (file.pending() && was_side_reviewed(file.path, "work"))
}

///|
fn delta_status(file : Change) -> String {
  if app.seen.contains(file.path) {
    "done"
  } else if was_reviewed(file) {
    "again"
  } else {
    "fresh"
  }
}

///|
fn review_hub() -> Unit {
  let counts : Map[String, Int32] = Map([])
  for f in scope_files() {
    let state = delta_status(f)
    counts[state] = counts.get_or_default(state, 0) + 1
  }
  let out = StringBuilder()
  out.write_string(
    "<p class='subtle'>按当前分支和视图统计。仅保存已阅标记和区块摘要，不保存代码。已撤销的改动不再列出。</p>",
  )
  for
    pair in [
      ("again", "已审阅后变化或部分已阅"),
      ("fresh", "尚未审阅"),
      ("done", "已审阅且未变化"),
    ] {
    let n = counts.get_or_default(pair.0, 0)
    out.write_string(
      "<button class='v5-item' \{action("delta",pair.0)}><span>\{pair.1}</span><b>\{n}</b>\{icon("right")}</button>",
    )
  }
  out.write_string(
    "<h3>审阅工具</h3><div class='v5-row'>\{button("modules","tree","业务模块","",cls="outlined")}\{button("points","history","本地检查点","",cls="outlined")}\{button("audit","merge","合并复查","",cls="outlined")}</div>",
  )
  modal(
    "review-hub",
    "自上次审阅以来",
    out.to_string(),
    footer=button("delta", "", "全部改动", "", data="all", cls="outlined") +
      button(
        "delta",
        "",
        "只看待审文件",
        "",
        data="unseen",
        cls="primary",
      ),
  )
}

///|
fn review_bar() -> String {
  let count = scope_files().length() - app.seen.length()
  "<div class='review-bar'>\{button("review-hub","check-circle","待审 \{count}","自上次审阅以来")}\{button("modules","tree",if review.modules {"模块视图"} else {"业务模块"},"自定义业务模块",cls=active(review.modules))}\{button("points","history","检查点","本地检查点")}</div>"
}

///|
fn init_review() -> Unit {
  review.blocks = read_saved(branch_key("blocks", app.repo), {})
  // 合并旧预览页的标记，只在内容版本一致时沿用；不混用索引和磁盘两侧。
  for key in app.reviewed.keys().to_array() {
    let staged = key.has_prefix("index:")
    if staged || key.has_prefix("preview-work:") {
      let prefix = if staged { "index:" } else { "preview-work:" }
      let path = key[prefix.length():].to_owned()
      let stamp = app.reviewed[key]
      let stamps = if staged { app.repo.indexStamps } else { app.repo.stamps }
      if stamp != "" && stamps.get(path) == Some(stamp) {
        app.reviewed[(if staged { "work-index:" } else { "work:" }) + path] = stamp
      }
      app.reviewed.remove(key)
    }
  }
  for key in review.blocks.keys().to_array() {
    if key.has_prefix("index:") {
      let dest = "work:" + key["index:".length():].to_owned()
      if !review.blocks.contains(dest) { review.blocks[dest] = review.blocks[key] }
      review.blocks.remove(key)
    }
  }
  review.ids = []
  review.pending = false
  review.cursor = read_saved(branch_key("cursor", app.repo), {
    tab: "work",
    path: "",
    kind: "",
    oid: "",
  })
  review.rules = parse_rules(load("rules:" + app.repo.root))
  review.modules = !review.rules.is_empty() &&
    load("modules:" + app.repo.root) == "1"
  let pos = review.cursor
  if pos.path != "" {
    app.selections[pos.tab] = pos.path
  }
}

///|
fn remember_position() -> Unit {
  if browsing_artifacts() ||
    app.focus == "" ||
    app.loading ||
    !reader.files.is_empty() {
    return
  }
  let pos : Cursor = {
    tab: app.tab,
    path: app.focus,
    kind: app.kind,
    oid: app.selected,
  }
  review.cursor = pos
  save(branch_key("cursor", app.repo), Json(pos).stringify())
  track_scroll(
    branch_key("scroll-" + app.tab, app.repo),
    Json(pos).stringify(),
    version_stamp(app.focus, app.kind),
  )
}

///|
/// 只绑定当前差异滚动区，重绘后旧元素自动释放。版本变化时从第一处改动开始。
extern "js" fn track_scroll(key : String, tag : String, stamp : String) -> Unit =
  #| (key,tag,stamp)=>{
  #|   const el=document.getElementById("diff-scroll"), bridge=window.diffpine;
  #|   if(!el){return}
  #|   try {
  #|     const old=JSON.parse(bridge.load(key)||"null");
  #|     if(old?.tag===tag && old.stamp===stamp){el.scrollTop=old.top}
  #|   }catch{}
  #|   let armed=false;
  #|   const record=()=>{if(el.isConnected){bridge.save(key,JSON.stringify({tag,stamp,top:el.scrollTop}))}armed=false};
  #|   record();
  #|   el.onscroll=()=>{if(!armed){armed=true;requestAnimationFrame(record)}};
  #| }
