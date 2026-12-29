///|
/// 连续预览仅维护阅读队列，不直接触碰索引。每批按顺序取差异，离开即忽略旧响应。@author liy
struct Reader {
  mut files : Array[Change]
  mut title : String
  mut offset : Int32
  selected : Map[String, Bool]
  mut tasks : Array[(String, String)]
  mut serial : Int32
}

///|
let reader : Reader = {
  files: [],
  title: "",
  offset: 0,
  selected: {},
  tasks: [],
  serial: 0,
}

///|
let chosen_lines : Map[String, Bool] = Map([])

///|
fn end_reader() -> Unit {
  reader.files = []
  reader.selected.clear()
  reader.serial += 1
}

///|
fn in_reader(path : String) -> Bool {
  reader.selected.contains(path)
}

///|
fn read_directory(folder : String) -> Unit {
  let files = ordered_visible().filter(f => belongs(f.path, folder))
  if files.is_empty() {
    return
  }
  review_files(files, if folder == "" { "当前列表" } else { folder })
}

///|
fn review_files(files : Array[Change], title : String) -> Unit {
  reader.selected.clear()
  open_reader(files, title)
}

///|
fn read_more(path : String) -> Unit {
  if reader.selected.is_empty() && app.focus != "" {
    reader.selected[app.focus] = true
  }
  if reader.selected.contains(path) {
    reader.selected.remove(path)
  } else {
    reader.selected[path] = true
  }
  let files = ordered_visible().filter(f => in_reader(f.path))
  if files.is_empty() {
    pick_file(path)
    return
  }
  open_reader(files, "选中文件")
}

///|
fn open_reader(files : Array[Change], title : String) -> Unit {
  reader.files = files
  reader.title = title
  chosen_lines.clear()
  app.serial += 1
  app.loading = false
  render_tree()
  reader_page(0)
}

///|
/// 暂存和工作区同时有改动时，两份差异分别列出，避免看漏已进入提交的内容。
fn reader_page(offset : Int32) -> Unit {
  reader.offset = offset
  reader.serial += 1
  let total = reader.files.length()
  if total == 0 {
    return
  }
  let stop = (offset + 8).min(total)
  let out = StringBuilder()
  out.write_string(
    "<div class='file-toolbar feed-title'>\{icon("folder-open")}<b class='truncate' title='\{h(reader.title)}'>\{h(reader.title)}</b><small>\{offset+1}–\{stop} / \{total}</small><div class='tools end'>",
  )
  if total > 8 {
    out.write_string(
      button("read-prev", "up", "", "上一组", off=offset == 0) +
      button("read-next", "down", "", "下一组", off=stop >= total),
    )
  }
  out.write_string(
    button("read-close", "close", "", "退出连续预览") + "</div></div>",
  )
  out.write_string(
    "<div class='scroll feed' id='feed-scroll'><p class='feed-note'>只读连续预览 · Ctrl 点击文件可多选，点“单独查看”打开文件。</p>",
  )
  let tasks : Array[(String, String)] = []
  for i = offset; i < stop; i = i + 1 {
    let f = reader.files[i]
    let kinds = if is_past() {
      ["history"]
    } else if is_index() {
      [preview_kind(f)]
    } else if !f.pending() {
      ["index"]
    } else if f.partial() {
      ["index", "work"]
    } else {
      ["work"]
    }
    for kind in kinds {
      let label = match kind {
        "index" => "已暂存"
        "work" => "未暂存"
        _ => "历史"
      }
      let n = tasks.length()
      out.write_string(
        "<details open><summary><span class='truncate' title='\{h(f.path)}'>\{h(f.path)}</span><small>\{label}</small></summary><div id='feed-\{n}'><div class='loading'>正在读取差异…</div></div></details>",
      )
      tasks.push((f.path, kind))
    }
  }
  if stop < total {
    out.write_string(
      button("read-next", "down", "继续查看下一组", "", cls="outlined"),
    )
  }
  out.write_string("</div>")
  put("review", out.to_string())
  reader.tasks = tasks
  load_read_item(tasks, reader.serial, 0)
}

///|
fn load_read_item(
  tasks : Array[(String, String)],
  serial : Int32,
  pos : Int32,
) -> Unit {
  if serial != reader.serial || pos >= tasks.length() {
    return
  }
  let (path, kind) = tasks[pos]
  let args : Json = {
    "path": Json(path),
    "kind": Json(kind),
    "context": Json(app.context),
    "space": Json(nav.space),
    "oid": Json(app.selected),
  }
  request(
    "diff",
    args,
    fn(data : Preview) {
      if serial != reader.serial {
        return
      }
      let patch = parse_patch(data.text)
      let out = StringBuilder()
      out.write_string(
        "<div class='feed-actions'><span>+\{patch.plus}　−\{patch.minus}</span>\{button("read-single","right","单独查看","单独查看 "+path,data=pos.to_string(),cls="link")}</div>",
      )
      if patch.plus + patch.minus > 3500 || data.text.length() > 360000 {
        out.write_string(
          "<p class='notice'>该文件较大，请单独查看完整预览。</p>",
        )
      } else {
        render_patch(
          out,
          preview=data,
          patch~,
          browsing=true,
          region="feed-patch-\{pos}",
        )
      }
      put("feed-\{pos}", out.to_string())
      load_read_item(tasks, serial, pos + 1)
    },
    fail=fn(msg) {
      if serial == reader.serial {
        put("feed-\{pos}", "<p class='notice'>\{h(msg)}</p>")
        load_read_item(tasks, serial, pos + 1)
      }
    },
  )
}

///|
fn toggle_line(key : String) -> Unit {
  if !app.preview.canLines || read_only() || app.loading {
    return
  }
  if chosen_lines.contains(key) {
    chosen_lines.remove(key)
  } else {
    chosen_lines[key] = true
  }
  render_review()
}

///|
fn apply_lines() -> Unit {
  if chosen_lines.is_empty() || !app.preview.canLines {
    return
  }
  let args : Json = {
    "kind": Json(app.kind),
    "path": Json(app.focus),
    "oid": Json(app.selected),
    "context": Json(app.context),
    "version": Json(app.preview.version),
    "paths": Json(chosen_lines.keys().to_array()),
  }
  write_git("lines", args)
}
