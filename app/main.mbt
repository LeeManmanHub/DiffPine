///|
/// 桌面应用入口与用户命令。DOM 只传递事件，视图状态由 MoonBit 维护。@author liy
fn remember_flag(name : String, on : Bool) -> Unit {
  save(name, if on { "1" } else { "0" })
}

///|
fn set_theme() -> Unit {
  effect("theme", if app.dark { "dark" } else { "light" })
}

///|
fn update_settings() -> Unit {
  if app.dialog == "settings" {
    settings()
  }
}

///|
/// 弹窗的回调先取出再关闭，保证一次确认只执行一次。
fn event(key : String, data : String) -> Unit {
  if key == "watch-later" {
    nav.changed = true
    return
  }
  if key == "watch" {
    watch_changed()
    return
  }
  if key == "watch-ready" {
    drain_watch()
    return
  }
  if app.busy {
    return
  }
  if key.has_prefix("cl-") {
    list_event(key, data)
    return
  }
  match key {
    "auto-watch" => {
      nav.watching = !nav.watching
      remember_flag("auto-watch", nav.watching)
      if nav.watching {
        nav.changed = true
      }
      update_settings()
    }
    "folder-history" => show_path_history(data, true)
    "folder-discard" => discard_folder(data)
    "backup-diff" => inspect_backup(data)
    "find-code" => code_search()
    "find-start" => start_search()
    "find-jump" => choose_match(number(data))
    "find-step" => next_match(number(data))
    "find-close" => clear_matches()
    "diff-space" => {
      nav.space = data
      fetch_diff()
    }
    "points" => point_request("pointList", {})
    "point-settings" | "point-clean" | "point-create" => point_options(key)
    "point-drop" => remove_points([data])
    "point-other" => point_other(data)
    "point-pair" => compare_points(points.source, data)
    "point-live" => compare_points(data, "")
    "point-select" => point_select(data)
    "point-folder" | "point-file" | "point-block" => point_restore(key, data)
    "tree-menu" => tree_menu(data)
    "block-menu" => block_menu(number(data))
    "ignore-file" | "ignore-folder" =>
      confirm_ignore(data, key == "ignore-folder")
    "copy-path" => copy_text(data)
    "browse-new" => show_artifacts(true)
    "back-changes" => show_artifacts(false)
    "new-prev" => turn_page(work.offset - 100)
    "new-next" => turn_page(work.offset + 100)
    "file-rules" => file_rules()
    "save-file-rules" => save_file_rules()
    "review-hub" => review_hub()
    "delta" => {
      close_dialog()
      app.search = ""
      work.offset = 0
      app.filter = data
      choose_visible(app.focus, reveal=true)
    }
    "block-seen" => mark_block(number(data))
    "pending-blocks" => {
      chosen_lines.clear()
      review.pending = !review.pending
      effect("reset", "diff-scroll")
      render_review()
    }
    "modules" => modules_dialog()
    "module-save" => use_modules(true)
    "module-tree" => use_modules(false)
    "module-read" => {
      let files = visible_files().filter(f => {
        module_name(f.path, review.rules) == data
      })
      if !files.is_empty() {
        review_files(files, data)
      }
    }
    "open" => open_dialog()
    "clone" => clone_form()
    "clone-pick" =>
      request("pick", {}, fn(result : Location) {
        if result.path != "" {
          set_input("clone-parent", result.path)
        }
      })
    "clone-start" => clone_start()
    "remotes" => load_refs("remotes")
    "remote-add" => remote_edit("add", value("add-name").trim().to_owned())
    "remote-fetch" | "remote-push" | "remote-rename" | "remote-remove" =>
      remote_edit(key[7:].to_owned(), data)
    "remote-apply" => if app.confirm is Some(apply) { apply() }
    "shelves" => show_shelves()
    "shelf-save" => save_shelf()
    "shelf-inspect" => inspect_shelf(data)
    "shelf-apply" =>
      repo_write(
        "shelfApply",
        { "oid": Json(data), "track": Json(checked("restore-index")) },
        "恢复临时保存",
        "正在恢复改动，保留原记录…",
      )
    "pick" =>
      request("pick", {}, fn(result : Location) {
        if result.path != "" {
          open_repo(result.path)
        }
      })
    "by-path" =>
      open_repo(
        value(if app.dialog == "open" { "path" } else { "welcome-path" }),
      )
    "repository" => open_repo(data)
    "forget" => {
      app.recent.retain(s => s != data)
      save("recent", Json(app.recent).stringify())
      if app.repo.root == "" {
        render_welcome()
      }
      if app.dialog == "open" {
        open_dialog()
      }
    }
    "folder" => signal("folder", {}, "")
    "backup-folder" => signal("folder", { "kind": "backup" }, "")
    "refresh" => refresh()
    "branches" | "push" | "pull" => {
      refs.committed = ""
      load_refs(key)
    }
    "branch-pane" => {
      refs.pane = data
      refs.query = ""
      branch_dialog()
    }
    "branch-filter" => branch_filter(data)
    "branch-fetch" => remote_refresh()
    "branch-new" => branch_form("new", "")
    "branch-local" => branch_form("local", data)
    "local-preview" => inspect_local(data)
    "branch-remote" => branch_form("remote", data)
    "branch-back" => branch_dialog()
    "switch-confirm" => switch_confirm(data)
    "remote-name" => choose_remote(data)
    "remote-target" => remote_target(data)
    "sync-track" => refs.track = data == "1"
    "sync-inspect" => inspect_sync()
    "sync-back" => sync_dialog()
    "plan-commit" => review_in_plan(data)
    "plan-file" => select_plan_file(data)
    "plan-back" => if refs.plan is Some(plan) { plan_dialog(plan) }
    "reload-repo" => {
      close_dialog()
      refresh()
    }
    "activate" => refresh(automatic=true)
    "records" => records()
    "recover" => recover_file(data)
    "shortcuts" => shortcuts_dialog()
    "shortcut-set" => capture_shortcut(data)
    "shortcut-store" => assign_shortcut(data)
    "shortcut-default" => assign_shortcut("")
    "settings" => settings()
    "details" => details()
    "dismiss" => {
      refs.committed = ""
      if app.dialog == "merge-editor" {
        merge_command("leave")
      } else {
        close_dialog()
      }
    }
    "conflicts" => merge_queue()
    "prepare-simple" => confirm_prepare()
    "prepare-now" => start_prepare()
    "open-conflict" => open_conflict(data)
    "take-left" => open_conflict(data, side="left")
    "take-right" => open_conflict(data, side="right")
    "merge-discard" => {
      merge_session.file = None
      merge_queue()
    }
    "merge-save" => save_merge_draft()
    "merge-apply" => apply_merge(data)
    "merge-finish" => end_merge(false)
    "merge-abort" => end_merge(true)
    "merge-submit" => submit_merge(data == "abort")
    "audit" => audit_dialog(data)
    "audit-file" => {
      close_dialog()
      app.selections["index"] = data
      switch_tab("index")
    }
    "merge-review" => {
      close_dialog()
      switch_tab("index")
    }
    "rollback-delete" if app.dialog == "rollback" =>
      put("rollback-submit", rollback_submit(checked("rollback-delete")))
    // 新文件的删除选项必须在关闭弹窗、释放 DOM 前读取。
    "confirm" if app.dialog == "rollback" => {
      if app.confirm is Some(yes) {
        yes()
      }
    }
    "confirm" => {
      let next = app.confirm
      close_dialog()
      if next is Some(yes) {
        yes()
      }
    }
    "tab" => {
      if data == "index" {
        // 每次进入预览都显示全部勾选内容，返回时恢复原列表的搜索和阅读位置。
        nav.pages.remove("index")
      }
      if data == "history" && is_past() && app.log_path != "" {
        app.query = ""
        app.log_path = ""
        nav.folder = false
      }
      switch_tab(data, remember=true)
    }
    "filter" => {
      list_tree.collapsed = false
      work.offset = 0
      app.search = data
      choose_visible(app.focus)
    }
    "scope" => {
      list_tree.collapsed = false
      work.offset = 0
      app.filter = data
      choose_visible(app.focus)
    }
    "reset-filter" => {
      clear_filter()
      choose_visible(app.focus, reveal=true)
    }
    "fold" => {
      if app.folded.get_or_default(data, false) {
        app.folded.remove(data)
      } else {
        app.folded[data] = true
      }
      render_tree()
    }
    "fold-all" => {
      if app.folded.is_empty() {
        for file in visible_files() {
          let mut dir = dirname(file.path)
          while dir != "" {
            app.folded[dir] = true
            dir = dirname(dir)
          }
        }
      } else {
        app.folded.clear()
      }
      render_tree()
    }
    "flat" => {
      if review.modules {
        use_modules(false)
        return
      }
      app.flat = !app.flat
      remember_flag("flat", app.flat)
      render_tree()
      effect("reveal", "file")
    }
    "read-dir" => read_directory(data)
    "read-more" => read_more(data)
    "read-next" => reader_page(reader.offset + 8)
    "read-prev" => reader_page((reader.offset - 8).max(0))
    "read-close" => pick_file(app.focus, reload=true)
    "read-single" =>
      if reader.tasks.get(number(data)) is Some((path, kind)) {
        app.focus = path
        app.kind = kind
        end_reader()
        pick_file(path, reload=true, reveal=true)
      }
    "pick-line" => toggle_line(data)
    "apply-lines" => apply_lines()
    "clear-lines" => {
      chosen_lines.clear()
      render_review()
    }
    "select" => pick_file(data)
    "kind" => {
      app.kind = data
      fetch_diff()
    }
    "toggle-file" => toggle_file(data)
    "toggle-dir" => toggle_folder(data)
    "menu-stage"
    | "menu-unstage"
    | "menu-seen"
    | "menu-external"
    | "menu-blame"
    | "menu-discard"
    | "menu-restore"
    | "menu-reveal"
    | "menu-history" => file_command(key, data)
    "folder-stage" | "folder-unstage" | "folder-seen" =>
      folder_command(key, data)
    "hunk" => write_git("hunk", current_payload(idx=number(data)))
    "drop-hunk" => discard_hunk(number(data))
    "all-staged" => {
      nav.pages.remove("index")
      switch_tab("index", remember=true)
    }
    "commit-push" => submit(push=true)
    "commit" => submit()
    "message" => {
      app.draft = data
      save(branch_key("draft", app.repo), data)
    }
    "undo" => undo_or_revert(true)
    "revert" => undo_or_revert(false)
    "clear-log" => {
      app.query = ""
      app.log_path = ""
      nav.folder = false
      fetch_log()
    }
    "all-history" => {
      app.log_path = ""
      nav.folder = false
      fetch_log()
    }
    "search-log" => {
      app.query = value("log-input")
      fetch_log()
    }
    "more-log" => fetch_log(more=true)
    "revision" => choose_commit(data)
    "copy-full" =>
      if app.focus != "" {
        copy_text(
          app.repo.root.trim_end(chars="\\").to_owned() +
          "\\" +
          app.focus.replace_all(old="/", new="\\"),
        )
      }
    "reveal" => if app.focus != "" { signal("reveal", current_payload(), "") }
    "copy-head" => copy_text(app.repo.head)
    "copy-rev" => copy_text(app.selected)
    "seen" => toggle_seen()
    "next-unseen" => direction(1, true)
    "next" => direction(1, false)
    "prev" => direction(-1, false)
    "next-block" => effect("block", "next")
    "prev-block" => effect("block", "prev")
    "layout" => {
      app.split = data == "split"
      remember_flag("split", app.split)
      render_review()
    }
    "wrap" => {
      app.wrap = !app.wrap
      remember_flag("wrap", app.wrap)
      render_review()
      update_settings()
    }
    "compact" => {
      app.compact = !app.compact
      remember_flag("compact", app.compact)
      render_tree()
      update_settings()
    }
    "theme" => {
      app.dark = !app.dark
      remember_flag("dark", app.dark)
      set_theme()
      update_settings()
    }
    "context" => {
      app.context = number(data)
      save("context", data)
      fetch_diff()
      update_settings()
    }
    "accent" | "density" => {
      save(key, data)
      effect(key, data)
      update_settings()
    }
    "font" => {
      save("font", data)
      effect("font", data)
      update_settings()
    }
    _ => history_event(key, data)
  }
}

///|
fn main {
  nav.watching = load("auto-watch") != "0"
  app.recent = read_saved("recent", [])
  app.split = load("split") == "1"
  app.flat = load("flat") == "1"
  app.dark = load("dark") == "1"
  app.wrap = load("wrap") == "1"
  app.compact = load("compact") != "0"
  let context = number(load("context"))
  if context == 8 || context == 20 {
    app.context = context
  }
  bind(event)
  load_shortcuts(load("shortcuts"))
  set_theme()
  effect("accent", load("accent"))
  effect("density", load("density"))
  effect("font", load("font"))
  rerender()
  request("ready", {}, fn(info : Intro) {
    if info.git == "" {
      report("请安装 Git for Windows，再启动 DiffPine。")
    } else if info.initial != "" {
      open_repo(info.initial)
    }
  })
}
