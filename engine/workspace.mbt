///|
/// 收纳与恢复只使用 Git stash 对象，列表顺序变化不会恢复另一份记录。@author liy
fn shelves() -> Array[(String, String)] raise {
  let result = []
  for row in lines(read(["stash", "list", "--format=%H%x09%gs"])) {
    if row.split_once("\t") is Some((id, subject)) {
      result.push((oid(id.to_owned()), subject.to_owned()))
    }
  }
  result
}

///|
fn list_shelves() -> String raise {
  let entries = shelves().map(item => {
    let value : Json = { "oid": Json(item.0), "label": Json(item.1) }
    value
  })
  ({ "items": Json(entries) } : Json).stringify()
}

///|
fn check_shelf(id : String) -> String raise {
  let key = oid(id)
  if !shelves().any(i => i.0 == key) {
    raise Rejected("临时保存记录已经变化，请重新打开列表。")
  }
  key
}

///|
fn shelf_files(id : String) -> String raise {
  let key = check_shelf(id)
  let files = read([
    "stash", "show", "--include-untracked", "--name-status", "-z", "--no-renames",
    key,
  ])
  // 仅查看工作树可能漏掉暂存后又在磁盘上改回原样的路径。
  let staged = read([
    "diff",
    "--name-status",
    "-z",
    "--no-renames",
    "--no-ext-diff",
    key + "^1",
    key + "^2",
    "--",
  ])
  ({ "raw": Json(files), "staged": Json(staged) } : Json).stringify()
}

///|
fn save_shelf(cmd : Command) -> String raise {
  if cmd.head == "" {
    raise Rejected("首次提交后才能临时保存。")
  }
  if cmd.kind == "selected" {
    return save_subset(cmd)
  }
  let files = parse_status(cmd.raw)
  if !files.any(f => cmd.track || f.y != "?") {
    raise Rejected("没有符合范围的改动。")
  }
  // stash 内部以路径表达式清理已保存的未跟踪文件。此命令只收说明，不传入任何路径参数。
  let args = ["--no-literal-pathspecs", "stash", "push"]
  if cmd.track {
    args.push("--include-untracked")
  }
  if cmd.message.trim() != "" {
    args.append(["-m", cmd.message])
  }
  let old = shelves()
  verify()
  write(args)
  let now = shelves()
  if now.is_empty() || (now.length() == old.length() && now[0].0 == old[0].0) {
    raise Rejected(
      "没有生成新记录，请检查子模块或忽略规则。",
    )
  }
  "已临时保存 · " + now[0].0[:8].to_owned()
}

///|
fn restore_shelf(cmd : Command) -> String raise {
  let key = check_shelf(cmd.oid)
  if cmd.raw != "" {
    return restore_subset(cmd, key)
  }
  let args = ["stash", "apply"]
  if cmd.track {
    args.push("--index")
  }
  args.push(key)
  verify()
  let result = attempt(args, write=true)
  if result.code != 0 {
    raise Rejected(
      "恢复未完全成功，记录已保留。请检查工作区与冲突，切勿重复应用。\n" +
      result.error,
    )
  }
  "已恢复到当前分支，原记录仍在临时保存列表中"
}

///|
/// 地址只作为独立 Git 参数。禁用外部传输助手和内嵌口令，保留本地路径及 SSH 用户名。
fn endpoint(input : String) -> String raise {
  let url = input.trim().to_owned()
  if url.is_empty() ||
    control_char(url) ||
    url.has_prefix("-") ||
    url.contains("::") ||
    url.contains("?") ||
    url.contains("#") {
    raise Rejected(
      "请输入有效的仓库地址，不含参数、片段或外部助手。",
    )
  }
  if url.split_once("://") is Some((scheme, rest)) {
    if !["https", "http", "ssh", "git", "file"].contains(scheme.to_owned()) ||
      rest.is_empty() {
      raise Rejected("仅支持 Git、HTTP(S)、SSH 或本地仓库地址。")
    }
    let authority = rest.split("/").to_array()[0]
    if authority.contains("@") &&
      (scheme != "ssh" || authority.before("@").unwrap_or("").contains(":")) {
      raise Rejected(
        "请勿在地址里填写凭据，请使用本机凭据管理器或 SSH。",
      )
    }
  }
  url
}

///|
fn clone_args(source : String, path : String) -> String raise {
  let args = ["clone", "--no-local", "--", endpoint(source), path]
  Json(args).stringify()
}

///|
/// 新建与重命名共享同一规则，确保修改后仍能管理。
fn check_remote_name(name : String) -> Unit raise {
  if name.is_empty() ||
    name.has_prefix("-") ||
    !name
    .iter()
    .all(c => {
      (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '-' ||
      c == '.' ||
      c == '_'
    }) ||
    attempt(["check-ref-format", "refs/remotes/" + name + "/probe"]).code != 0 {
    raise Rejected(
      "远端名请使用字母、数字、点、短横线或下划线。",
    )
  }
}

///|
/// 修改已有远端前复核地址版本。只修改本仓库，不删除服务器上的仓库或分支。
fn edit_remote(cmd : Command) -> String raise {
  let name = cmd.remote
  check_remote_name(name)
  if cmd.kind == "add" {
    if remote_names().contains(name) {
      raise Rejected("远端已存在。")
    }
    write(["remote", "add", "--", name, endpoint(cmd.source)])
    return "已添加远端 " + name
  }
  ignore(require_remote(name, cmd.version))
  match cmd.kind {
    "remove" => write(["remote", "remove", "--", name])
    "rename" => {
      let target = cmd.target
      check_remote_name(target)
      if remote_names().contains(target) {
        raise Rejected("新的远端名称无效或已存在。")
      }
      write(["remote", "rename", "--", name, target])
    }
    "fetch" | "push" => {
      let push = cmd.kind == "push"
      let key = "remote." + name + (if push { ".pushurl" } else { ".url" })
      if lines(attempt(["config", "--get-all", key]).require(allow=1)).length() >
        1 {
        raise Rejected(
          "存在多个地址，请在 Git 配置中单独处理。",
        )
      }
      let args = ["remote", "set-url"]
      if push {
        args.push("--push")
      }
      args.append(["--", name, endpoint(cmd.source)])
      write(args)
    }
    _ => raise Rejected("未知远端操作。")
  }
  "远端配置已更新"
}
