///|
/// 工作区中的变更列表选择器。列表限定勾选范围，和按区块组织的提交计划相互独立。@author liy
fn list_bar() -> String {
  if is_past() || browsing_artifacts() {
    return ""
  }
  if is_index() {
    let title = if merging() {
      "查看全部暂存内容"
    } else {
      "只看勾选 · " + list_label(lists.current)
    }
    return "<div class='cl-bar previewing'>\{button("tab","undo","返回列表","返回列表并恢复筛选",data="work")}<span class='truncate'>\{h(title)}</span></div>"
  }
  if read_only() || merging() {
    return ""
  }
  if !lists.valid {
    return "<div class='cl-bar'>\{icon("alert")}变更列表无法读取\{button("cl-reset","","重置本机列表","",cls="danger-text")}</div>"
  }
  ""
}

///|
fn list_description(name : String) -> String {
  if name == "" {
    "未分组的改动"
  } else if name == hold_name {
    "从全选和日常提交中排除，保留本地文件及暂存"
  } else {
    "在此列表单独勾选和提交"
  }
}

///|
fn list_dialog(moving : Array[Change], focus~ : Bool = false) -> Unit {
  if is_past() || read_only() || merging() || !lists_current() {
    return
  }
  lists.moving = moving
  let assigning = !moving.is_empty()
  let out = StringBuilder()
  out.write_string("<div class='dp-stack'>")
  if assigning {
    let hint = if moving.length() == 1 {
      moving[0].path
    } else {
      "\{moving.length()} 个文件"
    }
    out.write_string(
      "<details class='cl-paths'><summary class='truncate' title='\{h(hint)}'>\{icon("doc")}\{h(hint)}</summary>\{shelf_paths(moving)}</details>",
    )
  }
  out.write_string("<div class='dp-list cl-lists'>")
  let names = [""]
  names.append(lists.book.names[:])
  for name in names {
    let current = name == lists.current
    if assigning && current {
      continue
    }
    let glyph = if name == hold_name { "archive" } else { "list" }
    let label = h(list_label(name))
    let key = if assigning { "cl-move" } else { "cl-switch" }
    out.write_string(
      "<div class='cl-row\{active(current)}'><button class='dp-item' \{action(key,name)}>\{icon(glyph)}<span class='truncate'><b>\{label}</b><small>\{list_description(name)}</small></span><span class='qty'>\{list_members(name).length()}</span>\{icon(if current {"check"} else {"right"})}</button>",
    )
    if !assigning && name != "" {
      out.write_string(
        button(
          "cl-edit",
          "settings",
          "",
          "管理「\{list_label(name)}」",
          data=name,
        ),
      )
    }
    out.write_string("</div>")
  }
  let new_title = if assigning { "新建并移入" } else { "新建列表" }
  out.write_string(
    "</div><div class='dp-fields'><input id='cl-name' type='text' maxlength='50' autocomplete='off' placeholder='新列表名称' aria-label='新列表名称'>\{button("cl-create","plus",new_title,"",cls="outlined")}</div>",
  )
  out.write_string(
    "<div class='dp-sub'>仅本机当前工作树生效。按相对路径记住分组，切换分支后仍保留。移动会取消勾选，不改文件、Git 暂存区或 .gitignore。</div></div>",
  )
  let count = selected_files().length()
  let footer = (if !assigning && count > 0 {
      button(
        "cl-selected",
        "box",
        "移动已勾选的 \{count} 个文件",
        "",
        cls="outlined",
      )
    } else {
      ""
    }) +
    button(
      "dismiss",
      "",
      if assigning {
        "取消"
      } else {
        "完成"
      },
      "",
      cls="outlined",
    )
  modal(
    if assigning {
      "cl-move"
    } else {
      "cl-manage"
    },
    if assigning {
      "移至变更列表"
    } else {
      "变更列表"
    },
    out.to_string(),
    footer~,
  )
  if focus {
    effect("focus", "cl-name")
  }
}

///|
fn list_name_input() -> String? {
  let name = value("cl-name").trim().to_owned()
  if !valid_list_name(name) ||
    lists.book.names.any(n => n.to_lower() == name.to_lower()) {
    report(
      "请输入 1 至 50 个字符的列表名，不能与已有列表重名。",
    )
    return None
  }
  Some(name)
}

///|
fn create_list() -> Unit {
  guard list_name_input() is Some(name) else { return }
  if !lists.moving.is_empty() {
    move_changes(name, create=true)
    return
  }
  let names = lists.book.names.copy()
  names.push(name)
  if save_book({ names, paths: lists.book.paths, }, []) {
    close_dialog()
    render_tree()
    toast("已新建「\{name}」，右键文件或目录即可移入")
  }
}

///|
fn edit_list(name : String) -> Unit {
  guard lists.book.names.contains(name) else { return }
  lists.editing = name
  let out = StringBuilder()
  out.write_string("<div class='dp-stack'>")
  if name != hold_name {
    out.write_string(
      "<div class='dp-fields'><input id='cl-name' type='text' maxlength='50' autocomplete='off' value='\{h(name)}' aria-label='列表名称'>\{button("cl-rename","","重命名","",cls="outlined")}</div>",
    )
  }
  let paths = lists.book.paths
    .keys()
    .filter(p => lists.book.paths[p] == name)
    .to_array()
  paths.sort()
  out.write_string(
    "<div class='dp-sub'>记住了 \{paths.length()} 个路径，包含当前没有改动的文件。移出后回到默认变更。</div><div class='dp-list'>",
  )
  for path in paths {
    out.write_string(
      "<div class='dp-item dp-actions'>\{file_icon(path)}<span class='truncate' title='\{h(path)}'>\{h(path)}</span>\{button("cl-forget","minus","","移出列表",data=path)}</div>",
    )
  }
  out.write_string("</div></div>")
  let footer = button("cl-manage", "undo", "返回列表", "", cls="outlined") +
    button(
      "cl-delete",
      "minus",
      if name == hold_name {
        "全部移回默认"
      } else {
        "删除列表"
      },
      "",
      cls="danger-text",
      off=name == hold_name && paths.is_empty(),
    )
  modal("cl-edit", name, out.to_string(), footer~)
}

///|
/// 删除列表只撤销本机绑定；其他列表的文件和真实 Git 状态均不改变。
fn update_list(replacement : String, single~ : String = "") -> Unit {
  let name = lists.editing
  guard lists.book.names.contains(name) else { return }
  let paths = lists.book.paths.copy()
  let names = lists.book.names.copy()
  let affected = list_members(name).filter(file => {
    single == "" || file.path == single || file.old == single
  })
  if single != "" {
    if paths.get(single) != Some(name) {
      return
    }
    paths.remove(single)
  } else {
    for path, group in lists.book.paths {
      if group == name {
        if replacement == "" {
          paths.remove(path)
        } else {
          paths[path] = replacement
        }
      }
    }
    if name != hold_name {
      if replacement == "" {
        names.retain(n => n != name)
      } else {
        for i, n in names {
          if n == name {
            names[i] = replacement
          }
        }
      }
    }
  }
  let current = lists.current
  if !save_book(
      { names, paths, },
      if replacement == "" {
        affected
      } else {
        []
      },
    ) {
    return
  }
  let stay = single != "" || current != name
  change_list(if stay { current } else { replacement })
  if single != "" {
    edit_list(name)
  } else {
    list_dialog([])
  }
}

///|
fn list_menu(out : StringBuilder, path : String, folder : Bool) -> Unit {
  if is_past() ||
    browsing_artifacts() ||
    read_only() ||
    merging() ||
    !lists.valid {
    return
  }
  let key = if folder { "cl-folder" } else { "cl-file" }
  if !folder {
    let selection = if list_tree.picking {
      move_picks()
    } else if in_reader(path) {
      visible_files().filter(f => in_reader(f.path))
    } else {
      selected_files()
    }
    if selection.length() > 1 && selection.any(f => f.path == path) {
      let action = if list_tree.picking {
        "cl-apply"
      } else if in_reader(path) {
        "cl-readers"
      } else {
        "cl-selected"
      }
      let label = if action == "cl-selected" { "已勾选" } else { "选中" }
      out.write_string(
        button(
          action,
          "list",
          "移动\{label}的 \{selection.length()} 个文件…",
          "",
        ),
      )
    }
  }
  out.write_string(
    button(
      key,
      "list",
      "移至变更列表…",
      "只移动当前列表中可见的改动",
      data=path,
    ),
  )
  if lists.current != "" {
    out.write_string(
      button(
        if folder {
          "cl-return-dir"
        } else {
          "cl-return"
        },
        "undo",
        "移回默认变更",
        "",
        data=path,
      ),
    )
  } else if !folder && path.to_lower().has_suffix(".iml") && !is_index() {
    let total = iml_files().length()
    out.write_string(
      button(
        "cl-iml",
        "archive",
        "暂不提交全部 .iml（\{total}）",
        "核对默认列表的所有 .iml 文件",
        data=path,
      ),
    )
  }
}

///|
fn iml_files() -> Array[Change] {
  list_members("").filter(f => {
    !f.conflict() && f.path.to_lower().has_suffix(".iml")
  })
}

///|
fn list_event(key : String, data : String) -> Unit {
  if is_past() || merging() || read_only() {
    return
  }
  match key {
    "cl-manage" | "cl-new" => list_dialog([], focus=key == "cl-new")
    "cl-switch" =>
      if app.dialog == "" && data == lists.current && !browsing_artifacts() {
        let close = !list_tree.collapsed
        reset_list_tree()
        list_tree.collapsed = close
        render_tree()
        render_composer()
      } else {
        change_list(data)
      }
    "cl-drop" => drop_changes(data)
    "cl-batch" | "cl-cancel" => {
      reset_list_tree()
      list_tree.picking = key == "cl-batch"
      render_tree()
      render_composer()
    }
    "cl-pick" | "cl-pick-dir" => toggle_move_pick(data, key == "cl-pick-dir")
    "cl-apply" if list_tree.picking && !list_tree.picks.is_empty() =>
      list_dialog(move_picks())
    "cl-selected" => list_dialog(selected_files())
    "cl-readers" => list_dialog(visible_files().filter(f => in_reader(f.path)))
    "cl-file" | "cl-folder" | "cl-return" | "cl-return-dir" => {
      let files = if key == "cl-folder" || key == "cl-return-dir" {
        menu_folder(data)
      } else {
        visible_files().filter(f => f.path == data && !f.conflict())
      }
      if files.is_empty() {
        return
      }
      if key.has_prefix("cl-return") {
        lists.moving = files
        move_changes("")
      } else {
        list_dialog(files)
      }
    }
    "cl-iml" => {
      let files = iml_files()
      if lists.current != "" || !files.any(f => f.path == data) {
        return
      }
      confirm(
        "将 \{files.length()} 个 .iml 文件移至「暂不提交」？",
        "<p>包含默认变更中筛选外的 .iml 文件。只记住下列路径，不修改 Git 暂存区或 .gitignore。</p>" +
        shelf_paths(files),
        "移至暂不提交",
        fn() {
          lists.moving = files
          move_changes(hold_name)
        },
        danger=false,
      )
    }
    "cl-move" if app.dialog == "cl-move" => move_changes(data)
    "cl-create" if app.dialog == "cl-manage" || app.dialog == "cl-move" =>
      create_list()
    "cl-edit" => edit_list(data)
    "cl-forget" if app.dialog == "cl-edit" => update_list("", single=data)
    "cl-rename" if app.dialog == "cl-edit" =>
      if list_name_input() is Some(name) {
        update_list(name)
      }
    "cl-delete" if app.dialog == "cl-edit" => {
      let title = if lists.editing == hold_name {
        "全部移回默认变更？"
      } else {
        "删除「\{lists.editing}」？"
      }
      confirm(
        title,
        "<p>移除本机记住的路径。文件回到默认列表，取消勾选并保留现有 Git 状态。</p>",
        "确认",
        fn() { update_list("") },
      )
    }
    "cl-reset" if !lists.valid =>
      confirm(
        "重置本机变更列表？",
        "<p>无法解析已保存的分组。重置后请重新核对所有已暂存文件，不会修改 Git。</p>",
        "重置",
        fn() {
          if load(list_key(app.repo.root)) == lists.saved {
            save(list_key(app.repo.root), "")
            refresh()
          }
        },
      )
    _ => ()
  }
}
