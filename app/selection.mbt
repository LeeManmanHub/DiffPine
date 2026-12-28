///|
/// 勾选仅决定本次提交范围。已暂存内容默认入选，取消勾选的路径按仓库和分支记住。@author liy
struct CommitChoice {
  mut excluded : Map[String, Bool]
  pending : Map[String, Bool]
}

///|
let choice : CommitChoice = { excluded: {}, pending: {}, }

///|
fn included(f : Change) -> Bool {
  if f.conflict() {
    false
  } else if f.staged() {
    !choice.excluded.contains(f.path)
  } else {
    choice.pending.contains(f.path)
  }
}

///|
fn selected_files() -> Array[Change] {
  if merging() {
    staged_files()
  } else {
    app.files.filter(included)
  }
}

///|
fn save_exclusions() -> Unit {
  save(
    branch_key("exclude-commit", app.repo),
    Json(choice.excluded).stringify(),
  )
}

///|
/// 新建文件不依靠勾选维持 Git 状态。刷新、重开及提交其他文件后仍保留已排除的暂存项。
fn sync_choices(reset : Bool, reason : String) -> Unit {
  if reset {
    choice.excluded = read_saved(branch_key("exclude-commit", app.repo), {})
  }
  if reset || merging() || reason == "commit" {
    choice.pending.clear()
  }
  let before = choice.excluded.length()
  let staged : Map[String, Bool] = Map([])
  let open : Map[String, Bool] = Map([])
  for f in app.files {
    if f.staged() {
      staged[f.path] = true
    } else if !f.conflict() {
      open[f.path] = true
    }
  }
  for key in choice.excluded.keys().to_array() {
    if !staged.contains(key) {
      choice.excluded.remove(key)
    }
  }
  for key in choice.pending.keys().to_array() {
    if !open.contains(key) {
      choice.pending.remove(key)
    }
  }
  if before != choice.excluded.length() {
    save_exclusions()
  }
}

///|
fn preview_kind(file : Change) -> String {
  if is_past() {
    "history"
  } else if file.staged() {
    "index"
  } else {
    "work"
  }
}

///|
/// 文件夹和全选仅针对当前筛选范围。切换选择不会调用 Git 或覆盖部分暂存版本。
fn select_commit(files : Array[Change]) -> Unit {
  if is_past() || read_only() || files.is_empty() {
    return
  }
  let selecting = files.any(f => !included(f))
  for f in files {
    if f.staged() {
      if selecting {
        choice.excluded.remove(f.path)
      } else {
        choice.excluded[f.path] = true
      }
    } else if selecting {
      choice.pending[f.path] = true
    } else {
      choice.pending.remove(f.path)
    }
  }
  save_exclusions()
  render_header()
  render_composer()
  if is_index() {
    update_seen()
    choose_visible(app.focus, reveal=true)
    render_footer()
  } else {
    render_tree()
  }
}

///|
fn choose_commit_items(files : Array[Change]) -> Unit {
  if browsing_artifacts() && files.any(f => !included(f)) {
    confirm(
      "将疑似产物选入本次提交？",
      confirm_path(
        files.map(f => f.path).join("\n"),
        "可能包含构建输出、日志或本机配置。请确认这些文件需要提交。勾选不会立即添加到 Git。",
      ),
      "选入本次提交",
      () => select_commit(files),
    )
  } else {
    select_commit(files)
  }
}

///|
fn toggle_file(path : String) -> Unit {
  choose_commit_items(
    scope_files().filter(f => f.path == path && !f.conflict()),
  )
}

///|
fn toggle_folder(folder : String) -> Unit {
  choose_commit_items(
    visible_files().filter(f => belongs(f.path, folder) && !f.conflict()),
  )
}
