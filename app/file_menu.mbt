///|
/// 文件树右键与预览标题栏共用。所有命令都绑定实际右键路径，不依赖当前选中行。@author liy
fn menu_kind(f : Change) -> String {
  if is_past() || is_index() {
    preview_kind(f)
  } else if app.focus == f.path && reader.files.is_empty() {
    app.kind
  } else if f.pending() {
    "work"
  } else {
    "index"
  }
}

///|
fn tree_menu(data : String) -> Unit {
  let parts = data.split(@gitcore.nul).to_array()
  guard app.dialog == "" && parts.length() == 2 else { return }
  let path = parts[0].to_owned()
  let first = parts[1].to_owned()
  let out = StringBuilder()
  out.write_string(
    "<div class='menu-label' title='\{h(path)}'>\{h(path)}</div>",
  )
  if first != "" {
    let files = menu_folder(path)
    if files.is_empty() {
      return
    }
    list_menu(out, path, true)
    if !is_past() && !read_only() && !in_hold() {
      out.write_string(
        button(
          "batch-folder",
          "box",
          "加入提交计划",
          "仅分配当前列表中的文件",
          data=path,
        ),
      )
      if !is_index() && files.any(f => f.pending()) {
        out.write_string(
          button(
            "folder-stage",
            "plus",
            "暂存目录内的改动",
            "",
            data=path,
          ),
        )
      }
      if files.any(f => f.staged()) {
        out.write_string(
          button("folder-unstage", "minus", "取消目录暂存", "", data=path),
        )
      }
    }
    if !is_past() {
      out.write_string(
        button(
          "folder-history",
          "history",
          "查看目录历史",
          "按完整目录筛选提交",
          data=path,
        ),
      )
    }
    if app.tab == "work" && !read_only() && files.any(can_discard) {
      out.write_string(
        button(
          "folder-discard",
          "undo",
          "丢弃目录内未暂存改动",
          "仅处理列表中的已跟踪修改和删除",
          data=path,
          cls="danger-text",
        ),
      )
    }
    let label = if files.all(f => app.seen.contains(f.path)) {
      "标为未阅"
    } else {
      "标为已阅"
    }
    out.write_string(
      button(
        "folder-seen",
        "check-circle",
        label + "（当前列表）",
        "",
        data=path,
      ),
    )
  } else {
    guard scope_files().filter(f => f.path == path).get(0) is Some(file) else {
      return
    }
    let kind = menu_kind(file)
    list_menu(out, path, false)
    if !is_past() && !read_only() && !in_hold() {
      if file.pending() && !is_index() {
        let label = if is_untracked(file) {
          "添加到 Git"
        } else if file.partial() {
          "暂存整个文件"
        } else {
          "暂存文件"
        }
        out.write_string(button("menu-stage", "plus", label, "", data=path))
      }
      out.write_string(
        button(
          "batch-file",
          "box",
          "加入提交计划",
          "使用提交预览中的版本",
          data=path,
        ),
      )
      if file.staged() {
        out.write_string(
          button("menu-unstage", "minus", "取消暂存", "", data=path),
        )
      }
    }
    if !file.conflict() {
      let seen = side_reviewed(path, kind)
      let suffix = if file.partial() && app.tab == "work" {
        if kind == "index" {
          "（已暂存）"
        } else {
          "（未暂存）"
        }
      } else {
        ""
      }
      let label = (if seen { "标为未阅" } else { "标为已阅" }) + suffix
      out.write_string(
        button(
          "menu-seen",
          if seen {
            "circle"
          } else {
            "check-circle"
          },
          label,
          "",
          data=path,
        ),
      )
    }
    if !file.conflict() {
      if is_past() || (file.x != "?" && file.x != "A") {
        out.write_string(
          button("menu-blame", "list", "逐行追溯", "Git Blame", data=path),
        )
      }
      out.write_string(
        button("menu-external", "split", "外部工具对比", "", data=path),
      )
    }
    if !is_past() {
      out.write_string(
        button("menu-history", "history", "查看文件历史", "", data=path),
      )
    }
    out.write_string(
      button(
        "menu-reveal",
        "folder-open",
        "在资源管理器中定位",
        "",
        data=path,
      ),
    )
    if !read_only() {
      if is_past() {
        if app.focus != path || !reader.files.is_empty() || app.preview.canRestore {
          let title = if file.x == "D" { "恢复删除前版本" } else { "还原此版本" }
          out.write_string(button("menu-restore", "undo", title, "", data=path, cls="danger-text"))
        }
      } else {
        if file.partial() && kind == "work" && can_discard(file) {
          out.write_string(button("menu-discard", "undo", "仅丢弃未暂存改动", "保留暂存版本", data=path, cls="danger-text"))
        }
        if file.rollback_kind() != "" {
          out.write_string(button("menu-restore", "undo", "回滚", "回滚此文件的全部改动", data=path, cls="danger-text"))
        }
      }
    }
  }
  out.write_string(
    button("copy-path", "copy", "复制相对路径", "", data=path),
  )
  if app.tab == "work" {
    out.write_string("<hr>")
    ignore_menu(out, path, first)
  }
  put("tree-menu", out.to_string())
}

///|
fn file_command(key : String, path : String) -> Unit {
  guard scope_files().filter(f => f.path == path).get(0) is Some(file) else {
    return
  }
  let kind = menu_kind(file)
  match key {
    "menu-stage" | "menu-unstage" => stage([file], key == "menu-stage")
    "menu-seen" =>
      if path == app.focus && reader.files.is_empty() && !app.loading {
        toggle_seen()
      } else {
        set_menu_mark(path, kind, !side_reviewed(path, kind))
        store_blocks()
        finish_marks()
      }
    "menu-blame" | "menu-external" =>
      start_inspection(file_versions(path, kind), key[5:].to_owned())
    "menu-restore" if !is_past() => rollback_preview(file)
    "menu-restore" | "menu-discard" => restore_file(file, kind)
    "menu-reveal" =>
      signal(
        "reveal",
        { "path": Json(path), "kind": Json(kind), "oid": Json(app.selected) },
        "",
      )
    "menu-history" => show_path_history(path, false)
    _ => ()
  }
}

///|
fn set_menu_mark(path : String, kind : String, seen : Bool) -> Unit {
  let key = version_key(path, kind)
  let blocks = review_key(path) + "|" + kind
  if seen {
    app.reviewed[key] = version_stamp(path, kind)
    if path == app.focus && kind == app.kind && !app.loading {
      review.blocks[blocks] = review.ids
    }
  } else {
    app.reviewed.remove(key)
    review.blocks.remove(blocks)
  }
}

///|
fn menu_folder(path : String) -> Array[Change] {
  visible_files().filter(f => belongs(f.path, path) && !f.conflict())
}

///|
fn folder_command(key : String, path : String) -> Unit {
  let files = menu_folder(path)
  if key == "folder-seen" {
    let mark = !files.all(f => app.seen.contains(f.path))
    for file in files {
      if app.tab == "work" && file.partial() {
        set_menu_mark(file.path, "work", mark)
      }
      set_menu_mark(file.path, preview_kind(file), mark)
    }
    store_blocks()
    finish_marks()
  } else {
    stage(files, key == "folder-stage", bulk=true)
  }
}

///|
/// 区块的标记与暂存只处理右键所在区块，不对整份文件执行操作。@author liy
fn block_menu(index : Int32) -> Unit {
  guard nav.space == "" &&
    review.ids.get(index) is Some(id) &&
    !app.loading &&
    reader.files.is_empty() else {
    return
  }
  let data = index.to_string()
  let seen = known_blocks().contains(id)
  let out = StringBuilder()
  out.write_string(
    "<div class='menu-label'>区块 \{index+1} / \{review.ids.length()}</div>",
  )
  out.write_string(
    button(
      "block-seen",
      "check-circle",
      if seen {
        "此块标为未阅"
      } else {
        "此块标为已阅"
      },
      "",
      data~,
    ),
  )
  if app.preview.canHunk && !read_only() && !is_past() && !in_hold() {
    out.write_string(
      button("batch-block", "box", "此块加入提交计划", "", data~),
    )
    let staged = app.kind == "index"
    out.write_string(
      button(
        "hunk",
        if staged {
          "minus"
        } else {
          "plus"
        },
        if staged {
          "取消暂存此块"
        } else {
          "暂存此块"
        },
        "",
        data~,
      ),
    )
    if !staged {
      out.write_string(
        button(
          "drop-hunk",
          "undo",
          "丢弃此块",
          "",
          data~,
          cls="danger-text",
        ),
      )
    }
  }
  put("tree-menu", out.to_string())
}
