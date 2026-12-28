///|
/// 右键只操作指针下的路径，不改变当前预览或勾选状态。@author liy
fn tree_menu(data : String) -> Unit {
  let parts = data.split(@gitcore.nul).to_array()
  guard app.tab == "work" && app.dialog == "" && parts.length() == 2 else {
    return
  }
  let path = parts[0].to_owned()
  let first = parts[1].to_owned()
  let folder = first != ""
  let disabled_reason = if read_only() {
    "当前仓库只读"
  } else if @gitcore.ignore_rule(path, folder) is None {
    "不能忽略此路径"
  } else if !app.files.any(f => @gitcore.ignore_matches(f, path, folder)) {
    if folder {
      "目录内没有未跟踪文件"
    } else {
      "Git 已跟踪此文件，忽略规则对它无效"
    }
  } else {
    ""
  }
  let out = StringBuilder()
  out.write_string(
    "<div class='menu-label' title='\{h(path)}'>\{h(path)}</div>",
  )
  out.write_string(
    button(
      if folder {
        "ignore-folder"
      } else {
        "ignore-file"
      },
      "minus",
      "添加到 .gitignore",
      "添加到 .gitignore",
      data=path,
      off=disabled_reason != "",
    ),
  )
  if disabled_reason != "" {
    out.write_string("<p>\{h(disabled_reason)}</p>")
  } else if folder {
    // 紧凑树将多级目录合成一行，允许精确选择该行中的上级目录。
    let mut parent = path
    while parent != first && belongs(parent, first) {
      parent = dirname(parent)
      out.write_string(
        button(
          "ignore-folder",
          "folder",
          "忽略 " + filename(parent) + "/",
          "忽略 " + parent + "/",
          data=parent,
        ),
      )
    }
  }
  out.write_string(
    "<hr>" + button("copy-path", "copy", "复制相对路径", "", data=path),
  )
  put("tree-menu", out.to_string())
}

///|
/// 确认范围来自整个快照，不受隐藏分组、筛选和分页限制。只有点击确认才会写入。
fn confirm_ignore(path : String, folder : Bool) -> Unit {
  guard app.tab == "work" && !read_only() else { return }
  guard @gitcore.ignore_rule(path, folder) is Some(rule) else { return }
  let count = app.files
    .filter(f => @gitcore.ignore_matches(f, path, folder))
    .length()
  if count == 0 {
    report("此路径没有可忽略的未跟踪文件。")
    return
  }
  let detail = if folder {
    "该目录下目前有 \{count} 个未跟踪文件，包括筛选或分页之外的文件。以后在此目录新建的文件也会被忽略。已跟踪文件仍会显示。"
  } else {
    "只忽略这个路径，其他目录下的同名文件不受影响。"
  }
  let kind = if folder { "folder" } else { "file" }
  confirm(
    "添加到 .gitignore？",
    "<p>将在仓库根目录的 .gitignore 中追加以下规则</p><pre class='target'>\{h(rule)}</pre><p>\{detail}</p><p class='subtle'>保留磁盘文件，不自动暂存。提交 .gitignore 后，规则会随仓库共享。</p>",
    "添加规则",
    () => write_git("ignorePath", { "path": Json(path), "kind": Json(kind) }),
    danger=false,
  )
}
