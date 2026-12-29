///|
/// 同步预览内的提交审阅。独立处理文件选择，避免改变主窗口的标签页和未提交文件。@author liy
fn plan_folder(out : StringBuilder, dir : Folder) -> Unit {
  let children = dir.dirs.values().to_array()
  children.sort_by((a, b) => {
    a.path.to_lower().lexical_compare(b.path.to_lower())
  })
  for child in children {
    let mut group = child
    if app.compact {
      while group.files.is_empty() && group.dirs.length() == 1 {
        group = group.dirs.values().to_array()[0]
      }
    }
    let title = if dir.path == "" {
      group.path
    } else {
      group.path.replace(old=dir.path + "/", new="")
    }
    out.write_string(
      "<details open><summary title='\{h(group.path)}'>\{icon("right")}\{icon("folder")}<b>\{h(title)}</b><small>\{group.count}</small></summary><div>",
    )
    plan_folder(out, group)
    out.write_string("</div></details>")
  }
  dir.files.sort_by((a, b) => {
    a.path.to_lower().lexical_compare(b.path.to_lower())
  })
  for file in dir.files {
    let label = if file.old == "" {
      file.path
    } else {
      file.old + " → " + file.path
    }
    out.write_string(
      "<button class='plan-file' \{action("plan-file",file.path)} title='\{h(label)}'>\{file_icon(file.path)}<span class='truncate'>\{h(filename(file.path))}</span>\{badge(file.x)}</button>",
    )
  }
}

///|
/// 只按提交编号获取仓库对象中的差异，绝不调用暂存、回滚或工作区写入入口。
fn select_plan_file(path : String) -> Unit {
  if app.dialog != "plan-review" || refs.revision == "" {
    return
  }
  refs.serial += 1
  let serial = refs.serial
  let payload : Json = {
    "oid": Json(refs.revision),
    "source": Json(versions.base),
    "kind": "history",
    "path": Json(path),
    "context": Json(app.context),
  }
  effect("plan-file", path)
  put("plan-file-body", "<div class='loading'>正在读取差异…</div>")
  request(
    "diff",
    payload,
    fn(data : Preview) {
      if serial != refs.serial || app.dialog != "plan-review" {
        return
      }
      if data.paged && !picture_file(path) {
        let pair : FileVersions = {
          path,
          kind: "history",
          oid: refs.revision,
          source: versions.base,
          space: "",
          context: app.context,
        }
        start_inspection(pair, "embedded")
        return
      }
      let patch = parse_patch(data.text)
      let out = StringBuilder()
      out.write_string(
        "<div class='plan-path'>\{file_icon(path)}<b class='truncate' title='\{h(path)}'>\{h(path)}</b><span class='counts'><span>+\{patch.plus}</span><span>−\{patch.minus}</span></span></div>",
      )
      render_patch(out, preview=data, patch~, browsing=true)
      put("plan-file-body", out.to_string())
      if picture_file(path) && patch.hunks.is_empty() {
        let pair : FileVersions = {
          path,
          kind: "history",
          oid: refs.revision,
          source: versions.base,
          space: "",
          context: app.context,
        }
        read_pictures(pair, fn(html) {
          if serial == refs.serial && app.dialog == "plan-review" && html != "" {
            put("sync-diff-scroll", html)
          }
        })
      }
    },
    fail=fn(msg) {
      if serial == refs.serial && app.dialog == "plan-review" {
        put("plan-file-body", empty("alert", "无法读取差异", msg))
      }
    },
  )
}

///|
/// 预览票据继续由原生宿主保管，审阅后返回计划页才可以确认同步。
fn review_in_plan(id : String) -> Unit {
  guard refs.plan is Some(plan) else { return }
  let entries = parse_log(plan.raw).filter(item => item.id == id)
  if entries.is_empty() {
    return
  }
  let item = entries[0]
  app.confirm = None
  refs.serial += 1
  let serial = refs.serial
  versions.base = ""
  refs.revision = id
  let caption = if plan.direction == "push" {
    "推送"
  } else if plan.direction == "local" {
    "合并"
  } else {
    "拉取"
  }
  let label = "返回" + caption + "预览"
  let note = if item.parents.contains(" ") {
    "只读 · 相对第一父提交"
  } else {
    "只读 · 当前提交的改动"
  }
  let footer = "<small>\{note}</small>" +
    button("plan-back", "", label, "", cls="outlined")
  let body = "<div class='commit-caption'><strong class='truncate' title='\{h(item.title)}'>\{h(item.title)}</strong><small>\{h(item.author)} · \{h(local_date(item.date))}</small></div><div id='plan-review' class='plan-review'><div class='loading'>正在读取提交…</div></div>"
  modal("plan-review", "审阅提交 · " + short_id(id), body, footer~)
  request(
    "changed",
    { "oid": Json(id) },
    fn(data : HistoryFiles) {
      if serial != refs.serial || app.dialog != "plan-review" {
        return
      }
      let files = parse_changes(data.raw)
      if files.is_empty() {
        put(
          "plan-review",
          empty(
            "commit", "当前提交没有文件差异", "可返回继续检查其他提交。",
          ),
        )
        return
      }
      let root = make_tree(files, {})
      let out = StringBuilder()
      out.write_string("<div class='scroll plan-tree'>")
      plan_folder(out, root)
      out.write_string("</div><div id='plan-file-body'></div>")
      put("plan-review", out.to_string())
      select_plan_file(root.ordered()[0].path)
    },
    fail=fn(msg) {
      if serial == refs.serial && app.dialog == "plan-review" {
        put("plan-review", empty("alert", "无法读取提交", msg))
      }
    },
  )
}
