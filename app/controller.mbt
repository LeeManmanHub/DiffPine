///|
/// 导航和异步加载。仓库、提交、文件请求分别使用序号，晚到的响应不能覆盖新选择。@author liy
fn busy(state : Bool) -> Unit {
  app.busy = state
  if !state {
    retry_watch()
  }
  effect("busy", if state { "1" } else { "" })
}

///|
fn rerender() -> Unit {
  // 只看勾选是工作区内的临时范围，保留独立的部分暂存版本和筛选上下文。
  effect("page", if app.repo.root == "" { "welcome" } else if is_past() { "history" } else { "work" })
  render_header()
  if app.repo.root == "" {
    render_welcome()
    return
  }
  render_history()
  render_tree()
  render_composer()
  render_review()
  render_footer()
}

///|
fn current_payload(idx~ : Int32 = -1) -> Json {
  {
    "path": Json(app.focus),
    "kind": Json(app.kind),
    "oid": Json(app.selected),
    "version": Json(app.preview.version),
    "context": Json(app.context),
    "space": Json(nav.space),
    "hunk": Json(idx),
  }
}

///|
fn fetch_diff(reset~ : Bool = true) -> Unit {
  end_reader()
  chosen_lines.clear()
  review.ids = []
  review.pending = false
  app.serial += 1
  let serial = app.serial
  app.preview = blank_preview()
  inspector.picture = ""
  app.patch = parse_patch("")
  if reset {
    effect("reset", "diff-scroll")
  }
  if app.focus == "" ||
    (!is_past() && conflicts().any(f => f.path == app.focus)) {
    app.loading = false
    render_review()
    return
  }
  app.loading = true
  render_review()
  request(
    "diff",
    current_payload(),
    fn(data : Preview) {
      if app.serial != serial {
        return
      }
      app.loading = false
      app.preview = data
      app.patch = parse_patch(data.text)
      if picture_file(app.focus) && app.patch.hunks.is_empty() {
        read_pictures(file_versions(app.focus, app.kind), fn(html) {
          if app.serial == serial && html != "" {
            inspector.picture = html
            render_review()
          }
        })
      }
      review.ids = block_ids(app.patch)
      render_review()
      reveal_match()
    },
    fail=fn(msg) {
      if app.serial != serial {
        return
      }
      app.loading = false
      app.preview = { ..blank_preview(), notice: msg, }
      render_review()
    },
  )
}

///|
fn pick_file(
  path : String,
  reveal~ : Bool = false,
  reload~ : Bool = false,
) -> Unit {
  let reading = !reader.files.is_empty()
  end_reader()
  let changed = app.focus != path || reading
  app.focus = path
  if path != "" {
    if !browsing_artifacts() {
      app.selections[app.tab] = path
    }
    if reveal {
      if review.modules {
        app.folded.remove(":" + module_name(path, review.rules))
      }
      let mut dir = dirname(path)
      while dir != "" {
        app.folded.remove(dir)
        dir = dirname(dir)
      }
    }
  }
  let previous = app.kind
  let restored = nav.returning is Some(saved) &&
    saved.path == path &&
    saved.kind == "index"
  app.kind = match active_file() {
    Some(file) =>
      if is_past() {
        "history"
      } else if is_index() {
        preview_kind(file)
      } else if !file.pending() {
        "index"
      } else if file.partial() &&
        (
          restored ||
          (!changed && previous == "index") ||
          (
            changed &&
            review.cursor.tab == app.tab &&
            review.cursor.path == path &&
            review.cursor.kind == "index"
          )
        ) {
        "index"
      } else {
        "work"
      }
    None => ""
  }
  render_tree()
  if reveal {
    effect("reveal", "file")
  }
  if changed || reload || previous != app.kind {
    fetch_diff()
  } else {
    render_review()
  }
}

///|
fn ordered_visible() -> Array[Change] {
  let files = visible_files()
  if review.modules {
    let ordered = []
    for _, items in module_groups(files) {
      ordered.append(items[:])
    }
    ordered
  } else if app.flat {
    files.sort_by((a, b) => a.path.to_lower().lexical_compare(b.path.to_lower()))
    files
  } else {
    make_tree(files, app.seen).ordered()
  }
}

///|
fn choose_visible(
  preferred : String,
  force~ : Bool = false,
  reveal~ : Bool = false,
) -> Unit {
  if !is_past() && !merging() && !in_hold() && !list_tree.picking {
    put("range-warning", range_hint())
  }
  let files = ordered_visible()
  let path = if files.any(f => f.path == preferred) {
    preferred
  } else if files.is_empty() {
    ""
  } else {
    files[0].path
  }
  pick_file(path, reload=force, reveal~)
}

///|
fn direction(step : Int32, unseen : Bool) -> Unit {
  let files = ordered_visible()
  let size = files.length()
  if size == 0 {
    return
  }
  let mut pos = 0
  for i, f in files {
    if f.path == app.focus {
      pos = i
      break
    }
  }
  for distance = 1; distance <= size; distance = distance + 1 {
    let file = files[(pos + distance * step + size) % size]
    if !unseen || !app.seen.get_or_default(file.path, false) {
      pick_file(file.path, reveal=true)
      return
    }
  }
  if unseen && browsing_artifacts() && work.matches > 100 {
    for i, file in filtered_files() {
      if !app.seen.contains(file.path) {
        turn_page(i / 100 * 100, prefer=file.path)
        return
      }
    }
  }
  toast("当前筛选范围已全部审阅")
}

///|
fn toggle_seen() -> Unit {
  if nav.space != "" || (app.preview.version == "" && app.preview.notice != "") {
    toast("请切回完整的原始差异再标记已阅")
    return
  }
  if !reader.files.is_empty() || app.focus == "" || app.loading {
    return
  }
  let key = version_key(app.focus, app.kind)
  if side_reviewed(app.focus, app.kind) {
    app.reviewed.remove(key)
    review.blocks.remove(block_key(app.kind))
  } else {
    app.reviewed[key] = version_stamp(app.focus, app.kind)
    review.blocks[block_key(app.kind)] = review.ids
  }
  store_blocks()
  finish_marks()
}

///|
fn finish_marks() -> Unit {
  // 仅持久化每个仓库最近的审阅标记，不保存代码内容。
  if app.reviewed.length() > 12000 {
    let keys = app.reviewed.keys().to_array()
    for i = 0; i < 2000; i = i + 1 {
      app.reviewed.remove(keys[i])
    }
  }
  save(branch_key("reviewed", app.repo), Json(app.reviewed).stringify())
  update_seen()
  if ["again", "fresh", "done", "unseen"].contains(app.filter) {
    choose_visible(app.focus, reveal=true)
  } else {
    render_tree()
    render_review()
  }
  render_footer()
}

///|
fn clear_filter() -> Unit {
  work.offset = 0
  app.search = ""
  app.filter = "all"
}

///|
fn choose_commit(id : String, preserve~ : Bool = false) -> Unit {
  app.serial += 1
  end_reader()
  clear_matches()
  let prior = if nav.returning is Some(saved) && saved.oid == id {
    saved.path
  } else if preserve {
    app.focus
  } else if app.log_path == "" && review.cursor.oid == id {
    review.cursor.path
  } else {
    app.log_path
  }
  app.selected = id
  if nav.returning is Some(view) && view.oid != id {
    nav.returning = None
  }
  app.changes = []
  app.focus = ""
  app.body = ""
  app.loading = false
  app.history_loading = id != ""
  if !preserve {
    clear_filter()
    app.folded.clear()
    effect("reset", "file-scroll")
  }
  update_seen()
  rerender()
  if id == "" {
    return
  }
  let epoch = app.epoch
  request(
    "changed",
    { "oid": Json(id) },
    fn(data : HistoryFiles) {
      if app.selected != id || !is_past() || epoch != app.epoch {
        return
      }
      app.history_loading = false
      app.changes = parse_changes(data.raw)
      app.body = data.body
      restore_view()
      update_seen()
      choose_visible(prior, force=true, reveal=nav.returning is None)
      restore_tree_scroll()
      render_footer()
    },
    fail=fn(msg) {
      if app.selected != id || !is_past() || epoch != app.epoch {
        return
      }
      app.history_loading = false
      render_tree()
      render_review()
      report(msg)
    },
  )
}

///|
fn fetch_log(more~ : Bool = false, preserve~ : Bool = false) -> Unit {
  app.log_serial += 1
  let serial = app.log_serial
  app.log_loading = true
  app.log_error = ""
  let former = app.selected
  if !more {
    app.commits = []
    app.more = false
    if !preserve {
      app.selected = ""
      app.changes = []
      app.focus = ""
      app.history_loading = false
      app.loading = false
      app.serial += 1
      update_seen()
      effect("reset", "history-scroll")
    }
    rerender()
  } else {
    render_history()
  }
  let args : Json = {
    "skip": Json(app.commits.length()),
    "query": Json(app.query),
    "path": Json(app.log_path),
    "kind": Json(if nav.folder { "folder" } else { "file" }),
  }
  request(
    "log",
    args,
    fn(data : RawLog) {
      if serial != app.log_serial || !is_past() {
        return
      }
      app.log_loading = false
      let entries = parse_log(data.raw)
      app.more = entries.length() == 80
      app.commits.append(entries[:])
      if more {
        render_history()
        return
      }
      let id = if nav.returning is Some(view) &&
        entries.any(rev => rev.id == view.oid) {
        view.oid
      } else if preserve && entries.any(rev => rev.id == former) {
        former
      } else if !preserve &&
        review.cursor.tab == "history" &&
        app.query == "" &&
        app.log_path == "" &&
        entries.any(rev => rev.id == review.cursor.oid) {
        review.cursor.oid
      } else if entries.is_empty() {
        ""
      } else {
        entries[0].id
      }
      choose_commit(id, preserve~)
      effect("reveal", "commit")
    },
    fail=fn(msg) {
      if serial != app.log_serial || !is_past() {
        return
      }
      app.log_loading = false
      app.log_error = msg
      render_history()
      render_review()
    },
  )
}

///|
fn switch_tab(tab : String, remember~ : Bool = false) -> Unit {
  reset_list_tree()
  if app.repo.root == "" {
    return
  }
  clear_matches()
  if remember && tab != app.tab {
    save_view()
  }
  nav.returning = if remember && tab != app.tab {
    nav.pages.get(tab)
  } else {
    None
  }
  end_reader()
  let previous = app.focus
  app.tab = tab
  work.artifacts = false
  review.pending = false
  app.epoch += 1
  app.log_serial += 1
  app.log_loading = false
  app.history_loading = false
  app.serial += 1
  app.focus = ""
  app.kind = ""
  app.folded.clear()
  clear_filter()
  effect("reset", "file-scroll")
  if is_past() {
    if !resume_log() {
      fetch_log()
    }
  } else {
    app.selected = ""
    restore_view()
    update_seen()
    rerender()
    let preferred = if nav.returning is Some(view) {
      view.path
    } else {
      app.selections.get_or_default(tab, previous)
    }
    choose_visible(preferred, force=true, reveal=nav.returning is None)
    restore_tree_scroll()
  }
}

///|
fn remember(root : String) -> Unit {
  app.recent.retain(s => s.to_lower() != root.to_lower())
  app.recent.insert(0, root)
  if app.recent.length() > 12 {
    let _ = app.recent.pop()
  }
  save("recent", Json(app.recent).stringify())
}

///|
/// 同一项目的不同分支各自保存草稿和已阅标记，仓库路径不含竖线。
fn branch_key(kind : String, snap : Snapshot) -> String {
  kind + ":branch:" + snap.root + "|" + snap.branch
}

///|
/// 旧版按仓库保存，首次打开时迁移到当前分支。确认写入后才清掉旧值。
fn migrate_pref(kind : String, snap : Snapshot) -> Unit {
  let old = kind + ":" + snap.root
  let key = branch_key(kind, snap)
  let text = load(old)
  if text != "" && load(key) == "" {
    save(key, text)
    if load(key) == text {
      save(old, "")
    }
  }
}

///|
/// 按操作种类保留当前文件和草稿。提交成功后回到剩余改动。
fn accept(snap : Snapshot, reason : String) -> Unit {
  let previous = app.focus
  app.epoch += 1
  app.serial += 1
  let changed = app.repo.branch != snap.branch || app.repo.root != snap.root
  let same_head = app.repo.head == snap.head
  if changed ||
    app.repo.mergeHead != snap.mergeHead ||
    app.repo.operation != snap.operation {
    draft_batch.created.clear()
  }
  clear_matches()
  app.repo = snap
  app.files = parse_status(snap.raw)
  let previous_list = lists.current
  let old_group = work.artifacts
  if changed || reason == "open" || reason == "switch" {
    reset_list_tree()
    lists.current = ""
    lists.moving = []
  }
  regroup()
  if previous_list != lists.current || !list_tree_enabled() {
    reset_list_tree()
  } else if list_tree.picking {
    // 自动刷新时仅保留仍在当前列表中的移动选择，避免切回提交勾选。
    let retained = move_picks()
    list_tree.picks.clear()
    for file in retained { list_tree.picks[file.path] = true }
  }
  sync_choices(changed || reason == "open" || reason == "switch", reason)
  if old_group != work.artifacts {
    clear_filter()
    app.folded.clear()
    effect("reset", "file-scroll")
  }
  if reason == "open" || changed || reason == "switch" {
    migrate_pref("draft", snap)
    migrate_pref("reviewed", snap)
    app.reviewed = read_saved(branch_key("reviewed", snap), {})
    app.draft = load(branch_key("draft", snap))
    app.selections.clear()
    nav.pages.clear()
    nav.folder = false
    nav.changed = false
    nav.space = ""
    remember(snap.root)
    app.log_path = ""
    app.query = ""
    app.focus = ""
    init_review()
    init_batches()
    switch_tab(
      if review.cursor.tab == "history" && !merging() && snap.head != "" {
        "history"
      } else {
        "work"
      },
    )
    return
  }
  if reason == "commit" {
    app.draft = ""
    save(branch_key("draft", snap), "")
  }
  if reason == "commit" ||
    reason == "batch-commit" ||
    reason == "resolve" ||
    reason == "finishMerge" ||
    reason == "abortMerge" ||
    reason == "undo" ||
    (reason == "restore" && is_past()) ||
    reason == "recover" {
    switch_tab("work")
    return
  }
  if is_past() {
    if same_head &&
      reason == "refresh" &&
      app.selected != "" &&
      !app.log_loading &&
      app.commits.length() > 80 {
      choose_commit(app.selected, preserve=true)
    } else {
      fetch_log(preserve=reason == "refresh")
    }
  } else {
    update_seen()
    render_header()
    render_composer()
    render_footer()
    choose_visible(previous, force=true)
  }
}

///|
fn open_repo(path : String, then~ : String = "") -> Unit {
  if path.trim().is_empty() {
    report("请先选择或填写项目路径")
    return
  }
  busy(true)
  request(
    "open",
    { "path": Json(path) },
    fn(snap : Snapshot) {
      busy(false)
      close_dialog()
      refs.committed = ""
      refs.mode = ""
      accept(snap, "open")
      if merging() {
        merge_queue()
      } else if then == "review" && app.tab != "work" {
        switch_tab("work")
      } else if then == "push" || then == "pull" {
        if read_only() {
          report(
            "当前仓库处于只读状态，请先处理进行中的操作。",
          )
        } else {
          load_refs(then)
        }
      }
    },
    fail=fn(msg) {
      busy(false)
      report(msg)
    },
  )
}

///|
fn refresh(automatic~ : Bool = false) -> Unit {
  if app.repo.root == "" || app.busy || app.dialog != "" {
    return
  }
  let epoch = app.epoch
  if automatic && nav.refreshing {
    nav.changed = true
    return
  }
  nav.refreshing = true
  if !automatic {
    busy(true)
  }
  request(
    "refresh",
    {},
    fn(snap : Snapshot) {
      nav.refreshing = false
      retry_watch()
      if !automatic {
        busy(false)
      }
      if epoch != app.epoch || (automatic && (app.busy || app.dialog != "")) {
        nav.changed = true
        retry_watch()
        return
      }
      if !automatic || snap.token != app.repo.token || load(list_key(snap.root)) != lists.saved {
        accept(snap, "refresh")
        if !automatic {
          toast("已刷新")
        }
      }
    },
    fail=fn(msg) {
      nav.refreshing = false
      retry_watch()
      if !automatic {
        busy(false)
      }
      report(msg)
    },
  )
}
