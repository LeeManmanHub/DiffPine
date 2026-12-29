///|
/// 审阅工具只传递确切路径。分类、折叠和临时显示规则都不能扩大丢弃范围。@author liy
fn can_discard(file : Change) -> Bool {
  !file.conflict() && (file.y == "M" || file.y == "D")
}

///|
fn discard_folder(folder : String) -> Unit {
  if read_only() || app.tab != "work" || folder == "" {
    return
  }
  let paths = menu_folder(folder).filter(can_discard).map(f => f.path)
  if paths.is_empty() {
    return
  }
  let message = "<p>以下 \{paths.length()} 个文件将恢复到各自的暂存版本。只处理当前列表中已跟踪的修改和删除，保留新文件、忽略文件和暂存区。操作前会逐个备份。</p>"
  confirm(
    "丢弃目录内未暂存改动？",
    message + "<pre class='target'>\{h(paths.join("\n"))}</pre>",
    "备份并丢弃",
    () => {
      write_git("discardFiles", { "path": Json(folder), "paths": Json(paths) })
    },
  )
}

///|
fn inspect_backup(ticket : String) -> Unit {
  let epoch = app.epoch
  request("backupDiff", { "ticket": Json(ticket) }, fn(data : Preview) {
    if epoch != app.epoch || app.dialog != "records" {
      return
    }
    let out = StringBuilder()
    out.write_string(
      "<p class='dp-sub'>从当前文件或暂存版本到原备份。红色为将移除的内容，绿色为将恢复的内容。</p><div class='dp-patch'>",
    )
    render_patch(
      out,
      preview=data,
      patch=parse_patch(data.text),
      browsing=true,
      region="backup-scroll",
    )
    out.write_string("</div>")
    modal(
      "backup-diff",
      "恢复前对比",
      out.to_string(),
      footer=button("records", "undo", "返回恢复记录", "", cls="outlined"),
    )
  })
}

///|
fn space_control() -> String {
  let out = StringBuilder()
  out.write_string(
    "<select class='dp-space' id='diff-space' aria-label='空白对比方式' title='仅改变显示，原始差异支持逐行操作'>",
  )
  for
    item in [
      ("", "原始差异"),
      ("cr", "忽略换行符"),
      ("end", "忽略行末空白"),
      ("all", "忽略所有空白"),
    ] {
    out.write_string(
      "<option value='\{item.0}'\{if item.0 == nav.space {" selected"} else {""}}>\{item.1}</option>",
    )
  }
  out.write_string("</select>")
  out.to_string()
}

///|
/// 每条命中只在当前页面内存中保留简短片段和版本号。切换项目、刷新或离开此视图时立即作废。
struct CodeHit {
  path : String
  kind : String
  key : String
  snippet : String
  version : String
  start : Int32
  byte_at : Int32
}

///|
struct CodeSearch {
  mut serial : Int32
  mut needle : String
  mut exact : Bool
  mut hits : Array[CodeHit]
  mut current : Int32
  mut reveal : Bool
  mut omitted : Int32
  mut matched : Int32
}

///|
let search_code : CodeSearch = {
  serial: 0,
  needle: "",
  exact: false,
  hits: [],
  current: -1,
  reveal: false,
  omitted: 0,
  matched: 0,
}

///|
fn clear_matches() -> Unit {
  search_code.serial += 1
  search_code.hits = []
  search_code.current = -1
  search_code.needle = ""
  search_code.reveal = false
  remove_match_bar()
}

///|
extern "js" fn remove_match_bar() -> Unit =
  #| () => {
  #|   if(typeof document==="undefined"){return}
  #|   document.getElementById("find-bar")?.remove();
  #|   document.querySelector("#diff-scroll .dp-target")?.classList.remove("dp-target");
  #|   const mark=document.querySelector("#diff-scroll mark.dp-token");
  #|   if(mark){mark.replaceWith(mark.textContent)}
  #| }

///|
fn code_search() -> Unit {
  if app.repo.root == "" {
    return
  }
  let label = if is_past() {
    "该次提交"
  } else if is_index() {
    "本次提交预览"
  } else {
    "工作区和暂存区"
  }
  let content = "<div class='dp-stack'><div class='dp-fields'><input id='code-needle' type='search' maxlength='300' spellcheck='false' placeholder='查找新增或删除的代码' value='\{h(search_code.needle)}'>\{button("find-start","search","搜索","",cls="primary")}</div>" +
    "<div class='dp-options'><label><input type='checkbox' id='case-exact'\{if search_code.exact {" checked"} else {""}}>区分大小写</label><span>\{label} · 当前筛选内 \{filtered_files().length()} 个文件 · 仅搜索原始增删行</span></div><div id='code-results'></div></div>"
  modal("code-search", "搜索改动内容", content)
  effect("focus", "code-needle")
  if !search_code.hits.is_empty() {
    show_matches(false)
  }
}

///|
fn start_search() -> Unit {
  let needle = value("code-needle")
  if needle == "" {
    report("请输入搜索内容")
    return
  }
  clear_matches()
  search_code.needle = needle
  search_code.exact = checked("case-exact")
  search_code.omitted = 0
  search_code.matched = 0
  let tasks = []
  for f in filtered_files() {
    if f.conflict() {
      search_code.omitted += 1
      continue
    }
    if !is_past() && !is_index() && f.partial() {
      tasks.push((f.path, "work"))
    }
    tasks.push((f.path, preview_kind(f)))
  }
  search_next(tasks, search_code.serial, 0)
}

///|
/// 按照每次出现的位置记录结果，同一行出现多次也可以逐项跳转。
fn collect_hits(path : String, kind : String, data : Preview) -> Unit {
  let patch = parse_patch(data.text)
  if data.notice != "" || patch.binary {
    search_code.omitted += 1
    return
  }
  let word = if search_code.exact {
    search_code.needle
  } else {
    search_code.needle.to_lower()
  }
  if word == "" {
    return
  }
  for part in patch.hunks {
    for line in part.lines {
      if line.sign != "+" && line.sign != "-" {
        continue
      }
      let txt = if search_code.exact { line.text } else { line.text.to_lower() }
      let mut offset = 0
      while offset < txt.length() {
        guard txt[offset:].find(word) is Some(p) else { break }
        let start = p + offset
        let snippet = match_snippet(line.text, start, word.length())
        search_code.hits.push({
          path,
          kind,
          version: data.version,
          start,
          snippet,
          byte_at: -1,
          key: line.sign +
          (if line.sign == "+" { line.after } else { line.before }).to_string(),
        })
        if search_code.hits.length() >= 1000 {
          return
        }
        offset = start + word.length()
      }
    }
  }
}

///|
/// 一次最多一个请求。关闭搜索窗口或开始新查询后停止读取余下文件。
fn search_next(
  tasks : Array[(String, String)],
  serial : Int32,
  i : Int32,
) -> Unit {
  if serial != search_code.serial || app.dialog != "code-search" {
    return
  }
  if i == tasks.length() || search_code.hits.length() >= 1000 {
    show_matches(search_code.hits.length() >= 1000)
    return
  }
  put(
    "code-results",
    "<div class='dp-sub'>正在查找 \{i+1} / \{tasks.length()} · 已找到 \{search_code.hits.length()} 处，关闭可停止。</div>",
  )
  let (path, kind) = tasks[i]
  let args : Json = {
    "path": Json(path),
    "kind": Json(kind),
    "context": Json(app.context),
    "oid": Json(app.selected),
  }
  request(
    "diff",
    args,
    fn(data : Preview) {
      if serial != search_code.serial || app.dialog != "code-search" {
        return
      }
      if data.paged {
        let file = { ..file_versions(path, kind), space: "", }
        scan_large(file, serial, fn() { search_next(tasks, serial, i + 1) })
        return
      }
      let before = search_code.hits.length()
      collect_hits(path, kind, data)
      if before != search_code.hits.length() {
        search_code.matched += 1
      }
      search_next(tasks, serial, i + 1)
    },
    fail=fn(_) {
      if serial != search_code.serial || app.dialog != "code-search" {
        return
      }
      search_code.omitted += 1
      search_next(tasks, serial, i + 1)
    },
  )
}

///|
fn show_matches(limited : Bool) -> Unit {
  let out = StringBuilder()
  let suffix = if limited {
    " · 仅列前 1000 处，请缩小范围"
  } else {
    ""
  }
  out.write_string(
    "<p class='dp-sub'>找到 \{search_code.hits.length()} 处 · \{search_code.matched} 份差异 · 跳过 \{search_code.omitted} 份不可读或超限内容\{suffix}</p><div class='dp-list'>",
  )
  for i, hit in search_code.hits {
    let label = match hit.kind {
      "work" => "工作区"
      "index" => "暂存"
      _ => "历史"
    }
    let style = if hit.key.has_prefix("+") { "sum-add" } else { "sum-delete" }
    out.write_string(
      "<button class='dp-item' \{action("find-jump", i.to_string())}><span class='truncate'><b>\{h(hit.path)}</b><small><code>\{h(hit.snippet)}</code></small></span><span class='dp-chip'>\{label}</span><code class='\{style}'>\{hit.key}</code></button>",
    )
  }
  out.write_string("</div>")
  put("code-results", out.to_string())
}

///|
fn choose_match(i : Int32) -> Unit {
  guard search_code.hits.get(i) is Some(hit) else { return }
  if app.dialog == "code-search" {
    close_dialog()
  }
  search_code.current = i
  search_code.reveal = true
  nav.space = ""
  if browsing_artifacts() {
    for n, file in filtered_files() {
      if file.path == hit.path {
        work.offset = n / 100 * 100
        break
      }
    }
  }
  end_reader()
  app.focus = hit.path
  app.kind = hit.kind
  pick_file(hit.path, reload=true, reveal=true)
}

///|
fn next_match(step : Int32) -> Unit {
  let size = search_code.hits.length()
  if size > 0 {
    choose_match((search_code.current + size + step) % size)
  }
}

///|
fn match_bar(out : StringBuilder) -> Unit {
  if search_code.current < 0 {
    return
  }
  out.write_string(
    "<div class='dp-actions dp-hitbar' id='find-bar'>\{button("find-code","search",search_code.needle,"返回搜索结果",cls="truncate")}\{search_code.current+1} / \{search_code.hits.length()}<span class='end'></span>\{button("find-step","up","","上一处",data="-1")}\{button("find-step","down","","下一处",data="1")}\{button("find-close","close","","关闭结果")}</div>",
  )
}

///|
fn reveal_match() -> Unit {
  if !search_code.reveal {
    return
  }
  search_code.reveal = false
  guard search_code.hits.get(search_code.current) is Some(hit) else { return }
  if hit.byte_at >= 0 &&
    hit.path == app.focus &&
    hit.kind == app.kind &&
    app.preview.paged {
    start_inspection(file_versions(hit.path, hit.kind), "hit")
    return
  }
  if hit.path != app.focus ||
    hit.kind != app.kind ||
    hit.version != app.preview.version {
    clear_matches()
    toast("差异已变化，请重新搜索")
    return
  }
  highlight_hit(hit.key, hit.start, search_code.needle.length())
}

///|
/// 行号由本地差异解析器产生。用文本节点范围定位，避免把搜索内容拼入 HTML。
extern "js" fn highlight_hit(
  key : String,
  start : Int32,
  length : Int32,
) -> Unit =
  #| (key,start,length)=>{
  #|   const row=[...document.querySelectorAll("#diff-scroll .code-line")].find(n=>n.dataset.lineKey===key);
  #|   if(!row){return}
  #|   row.classList.add("dp-target");row.scrollIntoView({block:"center"});
  #|   const node=row.querySelector(".fragment"),text=node.textContent;
  #|   const mark=document.createElement("mark");mark.className="dp-token";mark.textContent=text.slice(start,start+length);
  #|   node.replaceChildren(text.slice(0,start),mark,text.slice(start+length));mark.scrollIntoView({block:"nearest",inline:"center"});
  #| }
