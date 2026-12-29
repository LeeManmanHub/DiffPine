///|
/// 同一仓库的工作树共享对象和分支，磁盘目录、暂存区、审阅和草稿单独管理。@author liy
#derive(@json.FromJson)
struct TreeRoot {
  path : String
  branch : String
  head : String
  main : Bool
  locked : Bool
  prunable : Bool
  bare : Bool
}

///|
struct TreeManager {
  mut trees : Array[TreeRoot]
  mut available : Array[BranchInfo]
}

///|
let tree_manager : TreeManager = { trees: [], available: [], }

///|
fn show_trees() -> Unit {
  repo_wait("工作树", "正在读取各工作树及锁定状态…")
  request(
    "trees",
    {},
    fn(rows : Array[TreeRoot]) {
      busy(false)
      tree_manager.trees = rows
      let out = StringBuilder()
      out.write_string(
        "<div class='dp-stack'><p>不同工作树可以同时检出不同分支，切换目录不改动当前文件。</p>",
      )
      for i, row in rows {
        let current = same_root(row.path, app.repo.root)
        let branch = if row.bare {
          "裸仓库"
        } else if row.branch == "" {
          "分离的 HEAD"
        } else {
          row.branch
        }
        out.write_string(
          "<div class='dp-box dp-project'><div class='dp-actions'><b class='truncate'>\{h(branch)}</b><code>\{h(short_id(row.head))}</code>",
        )
        if row.main {
          out.write_string("<span class='dp-chip'>主工作树</span>")
        }
        if current {
          out.write_string("<span class='dp-chip'>当前</span>")
        }
        if row.locked {
          out.write_string("<span class='dp-chip'>已锁定</span>")
        }
        if row.prunable {
          out.write_string("<span class='dp-chip'>路径不可用</span>")
        }
        out.write_string(
          "</div><small class='dp-sub truncate' title='\{h(row.path)}'>\{h(row.path)}</small>",
        )
        if !row.bare && !row.prunable && !current {
          let data = i.to_string()
          out.write_string(
            "<div class='dp-actions'>" +
            button(
              "repository",
              "open",
              "打开",
              "打开这个工作树",
              data=row.path,
              cls="outlined",
            ),
          )
          if !row.main {
            out.write_string(
              button(
                if row.locked {
                  "tree-unlock"
                } else {
                  "tree-lock"
                },
                "",
                if row.locked {
                  "解锁"
                } else {
                  "锁定"
                },
                "",
                data~,
                cls="outlined",
                off=read_only(),
              ),
            )
            out.write_string(
              button(
                "tree-remove",
                "minus",
                "移除",
                "仅允许移除干净且未锁定的关联工作树",
                data~,
                cls="outlined end",
                off=row.locked || row.branch == "" || read_only(),
              ),
            )
          }
          out.write_string("</div>")
        }
        out.write_string("</div>")
      }
      out.write_string("</div>")
      modal(
        "trees",
        "工作树 · " + app.repo.name,
        out.to_string(),
        footer=button(
            "projects",
            "projects",
            "多仓库工作台",
            "",
            cls="outlined",
          ) +
          button(
            "tree-new",
            "plus",
            "创建工作树",
            "",
            cls="primary",
            off=app.repo.head == "" || read_only(),
          ),
      )
    },
    fail=repo_problem,
  )
}

///|
/// 提供空闲的本地分支，创建前由引擎重新确认分支指向和占用状态。
fn tree_form() -> Unit {
  repo_wait("创建工作树", "正在核对可用分支…")
  request(
    "branches",
    {},
    fn(data : BranchList) {
      busy(false)
      tree_manager.available = data.locals.filter(b => {
        !b.here &&
        !b.occupied &&
        !tree_manager.trees.any(t => t.branch == b.name)
      })
      let out = StringBuilder()
      out.write_string(
        "<div class='dp-stack'><label class='v5-field'>检出分支<select id='tree-source'><option value='-1'>从当前版本 \{h(short_id(app.repo.head))} 新建分支</option>",
      )
      for n, b in tree_manager.available {
        out.write_string(
          "<option value='\{n}'>使用已有分支 · \{h(b.name)}</option>",
        )
      }
      out.write_string("</select></label>")
      out.write_string(
        input_row(
          "tree-name", "新分支名（使用已有分支时留空）", "feature/orders",
        ),
      )
      out.write_string(
        "<div class='dp-fields'><input id='tree-parent' type='text' placeholder='仓库外已有的父目录'>" +
        button("tree-pick", "open", "", "选择父目录", cls="outlined") +
        "</div>",
      )
      out.write_string(
        input_row("tree-child", "新目录名", "例如 orders-fix"),
      )
      out.write_string(
        "<small class='dp-sub'>在所选父目录下新建独立文件夹，不会带入当前未提交的修改。</small></div>",
      )
      modal(
        "tree-form",
        "创建工作树",
        out.to_string(),
        footer=button("trees", "", "返回", "", cls="outlined") +
          button("tree-create", "plus", "确认创建", "", cls="primary"),
      )
    },
    fail=repo_problem,
  )
}

///|
fn tree_create() -> Unit {
  let parent = value("tree-parent")
    .trim()
    .to_owned()
    .trim_end(chars="/\\")
    .to_owned()
  let child = value("tree-child").trim().to_owned()
  if parent == "" ||
    child == "" ||
    child == "." ||
    child == ".." ||
    child.contains("/") ||
    child.contains("\\") ||
    child.contains(":") {
    report("请填写父目录和单独的新文件夹名。")
    return
  }
  let path = parent + "\\" + child
  let index = number(value("tree-source"))
  let existing = if index >= 0 {
    tree_manager.available.get(index)
  } else {
    None
  }
  let typed = value("tree-name").trim().to_owned()
  if existing is Some(_) && typed != "" {
    report("已选择本地分支，请清空新分支名。")
    return
  }
  let (name, oid) = match existing {
    Some(b) => (b.name, b.oid)
    None => (typed, app.repo.head)
  }
  if name == "" {
    report("请填写新分支名或选择已有分支。")
    return
  }
  repo_write(
    "treeEdit",
    {
      "kind": "create",
      "target": Json(name),
      "oid": Json(oid),
      "track": Json(index >= 0),
      "path": Json(path),
    },
    "创建工作树",
    "正在检出到新目录…",
  )
}

///|
fn tree_manage(kind : String, index : Int32) -> Unit {
  guard tree_manager.trees.get(index) is Some(row) else { return }
  let title = match kind {
    "lock" => "锁定工作树"
    "unlock" => "解锁工作树"
    _ => "移除工作树"
  }
  let act = fn() {
    repo_write(
      "treeEdit",
      {
        "kind": Json(kind),
        "target": Json(row.branch),
        "oid": Json(row.head),
        "path": Json(row.path),
      },
      title,
      "正在核对目录和分支…",
    )
  }
  if kind == "remove" {
    confirm(
      "移除工作树「" + row.branch + "」？",
      confirm_path(
        row.path,
        "将删除这个目录及工作副本，保留分支和提交记录。若存在未提交或被忽略的文件则停止。",
      ),
      "移除工作树",
      act,
    )
  } else {
    act()
  }
}

///|
fn tree_event(key : String, data : String) -> Unit {
  match key {
    "trees" => show_trees()
    "tree-new" => tree_form()
    "tree-pick" =>
      request("pick", {}, fn(result : Location) {
        if result.path != "" {
          set_input("tree-parent", result.path)
        }
      })
    "tree-create" => tree_create()
    "tree-lock" | "tree-unlock" | "tree-remove" =>
      tree_manage(key[5:].to_owned(), number(data))
    _ => inspect_event(key, data)
  }
}
