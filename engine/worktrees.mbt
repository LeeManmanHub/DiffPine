///|
/// 管理本地工作树。只接受 Git 已登记的精确路径，主工作树和当前打开的工作树均不能移除。@author liy
#derive(ToJson)
priv struct TreeRoot {
  path : String
  branch : String
  head : String
  main : Bool
  locked : Bool
  prunable : Bool
  bare : Bool
}

///|
fn worktrees() -> Array[TreeRoot] raise {
  let raw = read(["worktree", "list", "--porcelain", "-z"])
  let list = []
  for row in raw.split(nul + nul) {
    if row.is_empty() {
      continue
    }
    let fields = row.split(nul).to_array()
    guard fields.length() > 0 && fields[0].has_prefix("worktree ") else {
      raise Rejected("无法识别工作树记录。")
    }
    let path = fields[0][9:].to_owned()
    let mut branch = ""
    let mut head = ""
    let mut locked = false
    let mut prunable = false
    let mut bare = false
    for field in fields {
      if field.has_prefix("branch ") {
        branch = local_name(field[7:].to_owned())
      }
      if field.has_prefix("HEAD ") {
        head = field[5:].to_owned()
      }
      if field.has_prefix("locked") {
        locked = true
      }
      if field.has_prefix("prunable") {
        prunable = true
      }
      if field == "bare" {
        bare = true
      }
    }
    list.push({
      path,
      branch,
      head,
      locked,
      prunable,
      bare,
      main: list.is_empty(),
    })
  }
  list
}

///|
fn manage_tree(cmd : Command) -> String raise {
  let list = worktrees()
  if cmd.kind == "create" {
    let target = host(
      "newTree",
      (
        { "paths": Json(list.map(row => row.path)), "target": Json(cmd.path) } :
        Json).stringify(),
    )
    let name = check_branch(cmd.target)
    let args = ["-c", "submodule.recurse=false", "worktree", "add"]
    if cmd.track {
      let id = resolve_revision("refs/heads/" + name)
      if id != cmd.oid || list.any(item => item.branch == name) {
        raise Rejected("该分支已改变或正被其他工作树使用。")
      }
      args.append(["--", target, name])
    } else {
      if cmd.oid != cmd.head {
        raise Rejected(stale)
      }
      args.append(["--no-track", "-b", name, "--", target, oid(cmd.head)])
    }
    verify()
    write(args)
    return "已创建工作树 · " + name
  }
  guard list.filter(row => row.path == cmd.path).get(0) is Some(row) &&
    !row.main &&
    !row.prunable &&
    !row.bare &&
    row.head == cmd.oid &&
    row.branch == cmd.target else {
    raise Rejected(stale)
  }
  let action = cmd.kind
  if action != "remove" && action != "lock" && action != "unlock" {
    raise Rejected("工作树操作无效。")
  }
  if (action == "unlock") != row.locked {
    raise Rejected("请先核对工作树锁定状态。")
  }
  if action == "remove" {
    ignore(host("inspectTree", row.path))
    // Git 默认可能清除忽略文件，也会信任 assume-unchanged 位。此入口额外保留这些情况。
    let state = read([
      "-C",
      row.path,
      "status",
      "--porcelain=v1",
      "-z",
      "--ignored",
      "--untracked-files=all",
      "--ignore-submodules=none",
    ])
    let files = read(["-C", row.path, "ls-files", "-v", "-z"])
    if state != "" ||
      files.split(nul).any(s => !s.is_empty() && !s.has_prefix("H ")) {
      raise Rejected(
        "工作树中还有修改、新文件、忽略文件或跳过检查的文件，已保留整个目录。",
      )
    }
    if row.branch == "" {
      raise Rejected("分离工作树需先将提交保存到本地分支。")
    }
  }
  verify()
  write(["worktree", action, "--", row.path])
  match action {
    "lock" => "已锁定工作树"
    "unlock" => "已解除工作树锁定"
    _ => "已移除干净的关联工作树，保留本地分支"
  }
}
