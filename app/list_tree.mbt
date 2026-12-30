///|
/// 文件树按固定顺序展开单个列表。批量移动使用独立选择，保留原提交勾选。@author liy
priv struct ListTree {
  mut collapsed : Bool
  mut picking : Bool
  picks : Map[String, Bool]
}

///|
let list_tree : ListTree = { collapsed: false, picking: false, picks: {}, }

///|
fn list_tree_enabled() -> Bool {
  app.tab == "work" && lists.valid && !read_only() && !merging()
}

///|
fn reset_list_tree() -> Unit {
  list_tree.picking = false
  list_tree.collapsed = false
  list_tree.picks.clear()
}

///|
fn drag_attribute() -> String {
  if list_tree_enabled() && !browsing_artifacts() {
    " data-cl-source"
  } else {
    ""
  }
}

///|
/// 当前位置前后的标题分别紧贴目录树，长目录内滚动时目标仍然可见。
fn list_heads(out : StringBuilder, before~ : Bool) -> Unit {
  if !list_tree_enabled() {
    return
  }
  let names = [""]
  names.append(lists.book.names[:])
  let mut above = true
  for name in names {
    let current = name == lists.current && !browsing_artifacts()
    if above == before {
      let label = h(list_label(name))
      let count = list_members(name).length()
      let expanded = current && !list_tree.collapsed
      let glyph = if name == hold_name {
        "archive"
      } else if expanded {
        "folder-open"
      } else {
        "folder"
      }
      let drop = if current || browsing_artifacts() {
        ""
      } else {
        " data-cl-target='\{h(name)}'"
      }
      let hint = if expanded { "收起" } else { "展开" }
      let cls = if current { " cl-picker" } else { "" }
      out.write_string(
        "<div class='cl-head\{active(expanded)}'\{drop}><button class='cl-toggle\{cls}' \{action("cl-switch",name)} aria-expanded='\{expanded}' aria-label='\{hint}「\{label}」 · \{count}' title='\{hint}「\{label}」'>\{icon(if expanded {"down"} else {"right"})}\{icon(glyph)}<b class='truncate'>\{label}</b> <span>\{count}</span></button>",
      )
      if current {
        if list_tree.picking {
          out.write_string(
            button(
              "cl-apply",
              "",
              "移入 \{list_tree.picks.length()}",
              "选择目标变更列表",
              cls="cl-apply",
              off=list_tree.picks.is_empty(),
            ),
          )
          out.write_string(
            button("cl-cancel", "close", "", "取消批量移动"),
          )
        } else {
          if expanded && count > 0 {
            out.write_string(
              button(
                "cl-batch", "", "批量移入", "批量选择要移动的文件",
              ),
            )
          }
          out.write_string(button("cl-new", "plus", "", "新建变更列表"))
          out.write_string(
            button("cl-manage", "settings", "", "管理变更列表"),
          )
        }
      }
      out.write_string("</div>")
    }
    if current {
      above = false
    }
  }
}

///|
fn move_picks() -> Array[Change] {
  list_members(lists.current).filter(f => {
    list_tree.picks.contains(f.path) && !f.conflict()
  })
}

///|
fn toggle_move_pick(path : String, folder : Bool) -> Unit {
  if !list_tree.picking {
    return
  }
  let files = if folder {
    menu_folder(path)
  } else {
    visible_files().filter(f => f.path == path)
  }
  let add = files.any(f => !list_tree.picks.contains(f.path))
  for file in files {
    if add {
      list_tree.picks[file.path] = true
    } else {
      list_tree.picks.remove(file.path)
    }
  }
  render_tree()
}

///|
/// 仅接受本窗口目录树中仍存在的路径。目录按筛选结果移动，Ctrl 多选或批量勾选可一起拖动。
fn drop_changes(raw : String) -> Unit {
  if !list_tree_enabled() ||
    app.dialog != "" ||
    browsing_artifacts() ||
    list_tree.collapsed {
    return
  }
  let parts = raw.split(@gitcore.nul).map(s => s.to_owned()).to_array()
  guard parts.length() == 3 else { return }
  let path = parts[1]
  let dest = parts[2]
  if path == "" ||
    dest == lists.current ||
    (dest != "" && !lists.book.names.contains(dest)) {
    return
  }
  let files = match parts[0] {
    "read-dir" => menu_folder(path)
    "select" => {
      let visible = visible_files()
      if !visible.any(f => f.path == path) {
        return
      }
      if list_tree.picking && list_tree.picks.contains(path) {
        move_picks()
      } else if !list_tree.picking && in_reader(path) {
        visible.filter(f => in_reader(f.path))
      } else {
        visible.filter(f => f.path == path)
      }
    }
    _ => return
  }
  if files.is_empty() || files.any(f => f.conflict()) {
    return
  }
  lists.moving = files
  move_changes(dest)
}
