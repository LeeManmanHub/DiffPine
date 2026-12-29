///|
/// 暂存、提交、撤销与历史检索。所有路径通过 Git 字面路径模式传递。@author liy
fn select_files(cmd : Command) -> String raise {
  if cmd.paths.is_empty() {
    raise Rejected("请选择文件。")
  }
  let stage = cmd.action == "stage"
  let files : Map[String, @gitcore.Change] = Map([])
  for file in parse_status(cmd.raw) {
    files[file.path] = file
  }
  let paths : Map[String, Bool] = Map([])
  for name in cmd.paths {
    guard files.get(name) is Some(file) && !file.conflict() else {
      raise Rejected(stale)
    }
    if (stage && !file.pending()) || (!stage && !file.staged()) {
      continue
    }
    paths[name] = true
    if file.old != "" &&
      (file.x == "R" || file.y == "R") &&
      !(stage && file.x == "R") {
      paths[file.old] = true
    }
  }
  if paths.is_empty() {
    raise Rejected("没有适用于此操作的文件。")
  }
  let args = if stage {
    ["add", "-A"]
  } else if cmd.head == "" {
    ["rm", "--cached", "--quiet", "-f"]
  } else {
    ["restore", "--staged", "--source=HEAD"]
  }
  args.append(["--pathspec-from-file=-", "--pathspec-file-nul"])
  let data : Json = {
    "args": Json(args),
    "paths": Json(paths.keys().to_array()),
  }
  ignore(host("index", data.stringify()))
  if stage {
    "已暂存所选文件"
  } else {
    "已取消暂存，工作区文件保留"
  }
}

///|
/// 确认清单要覆盖所有已暂存文件，避免遗漏其他工具写入的条目。
fn verify_staged(cmd : Command, merge : Bool) -> Unit raise {
  let selected : Map[String, Bool] = Map([])
  for path in cmd.paths {
    selected[path] = true
  }
  let staged = parse_status(cmd.raw).filter(file => file.staged())
  if selected.length() != staged.length() ||
    (!merge && selected.is_empty()) ||
    staged.any(file => !selected.contains(file.path)) {
    raise Rejected(
      if merge {
        "本次提交的暂存清单已变化，请重新确认。"
      } else {
        "暂存清单已变化。请重新确认即将提交的全部文件。"
      },
    )
  }
}

///|
fn commit(cmd : Command, merge : Bool) -> String raise {
  if cmd.message.trim().is_empty() || cmd.message.contains(nul) {
    raise Rejected(
      if merge {
        "请填写合并提交说明。"
      } else {
        "请填写提交说明。"
      },
    )
  }
  if !merge {
    verify_staged(cmd, false)
  }
  let tree = attempt(["write-tree"], write=true).require().trim().to_owned()
  verify(merge~)
  write(
    ["commit", "--file=-", "--cleanup=whitespace"],
    input=cmd.message.trim().to_owned() + "\n",
  )
  let id = oid(head())[:8].to_owned()
  let changed = read(["rev-parse", "HEAD^{tree}"]).trim() != tree[:]
  if merge {
    let result = "已创建合并提交 " + id + "，尚未推送"
    return after_merge(
      cmd,
      if changed {
        result + "。Git 钩子修改了内容，请检查历史"
      } else {
        result
      },
    )
  }
  let result = "已提交 " + id + "，仅保存在本地"
  if changed {
    result +
    "。提交钩子或其他进程修改了内容，请检查提交历史。"
  } else {
    result
  }
}

///|
fn finish_merge(cmd : Command) -> String raise {
  if parse_status(cmd.raw).any(f => f.conflict()) || has_unmerged() {
    raise Rejected(
      "仍有未解决的文件，请逐个处理并应用结果。",
    )
  }
  verify_staged(cmd, true)
  match cmd.operation {
    "merge" => commit(cmd, true)
    "cherry-pick" | "revert" | "rebase" | "am" => {
      verify(merge=true)
      let run = attempt(
        ["-c", "core.editor=true", cmd.operation, "--continue"],
        write=true,
      )
      if run.code != 0 {
        if has_unmerged() {
          return "后续提交仍有冲突，请继续处理"
        }
        ignore(run.require())
      }
      "已继续执行 Git 操作，请检查工作区和提交历史"
    }
    _ => raise Rejected("当前没有可以继续的合并操作。")
  }
}

///|
fn single_parent(id : String, message : String) -> String raise {
  let parts = read(["rev-list", "--parents", "-n", "1", id])
    .trim()
    .split(" ")
    .to_array()
  if parts.length() != 2 {
    raise Rejected(message)
  }
  oid(parts[1].to_owned())
}

///|
/// 撤销只移动 HEAD，以旧对象为比较条件，保留暂存区和工作区。
fn undo(cmd : Command) -> String raise {
  let id = oid(cmd.oid)
  if cmd.head != id || cmd.branch == "分离 HEAD" {
    raise Rejected("只能撤销当前分支的最新提交。")
  }
  let parent = single_parent(
    id, "初始提交和合并提交不能直接撤销。",
  )
  if parse_status(cmd.raw).any(file => file.staged()) {
    raise Rejected(
      "已有其他暂存内容，请先单独处理，避免与撤销的改动混合。",
    )
  }
  let shared = read([
    "for-each-ref",
    "--contains=" + id,
    "--format=%(refname)",
    "refs/remotes",
    "refs/tags",
  ])
  if !shared.trim().is_empty() {
    raise Rejected(
      "这个提交已被远端跟踪分支或标签引用。请使用“反向提交”保留历史。",
    )
  }
  if current_branch() == "" {
    raise Rejected("不能在分离 HEAD 上撤销。")
  }
  verify()
  write([
    "update-ref", "-m", "diffpine: undo last local commit (keep index)", "HEAD",
    parent, id,
  ])
  "已撤销最近提交，代码保留在暂存区"
}

///|
fn revert(cmd : Command) -> String raise {
  let id = oid(cmd.oid)
  if cmd.head == "" || cmd.raw != "" || cmd.branch == "分离 HEAD" {
    raise Rejected(
      "反向提交需要干净的分支工作区，请先处理现有改动。",
    )
  }
  let parent = single_parent(
    id, "暂不支持对初始提交或合并提交创建反向提交。",
  )
  if attempt(["merge-base", "--is-ancestor", id, cmd.head]).code != 0 {
    raise Rejected("所选提交不在当前分支历史中。")
  }
  let trial = attempt([
    "merge-tree",
    "--write-tree",
    "--merge-base=" + id,
    cmd.head,
    parent,
  ])
  if trial.code == 1 {
    raise Rejected(
      "预演发现冲突，未修改工作区。可单独还原需要的文件。",
    )
  }
  if trial.require().trim() == read(["rev-parse", "HEAD^{tree}"]).trim() {
    raise Rejected("当前分支没有需要反向应用的改动。")
  }
  verify()
  write(["revert", "--no-edit", id])
  "已创建本地反向提交 " + oid(head())[:8].to_owned()
}

///|
/// 固定分页锚点。按短哈希定位时验证提交属于当前分支，其他检索按字面量搜索。
fn history(cmd : Command) -> String raise {
  if cmd.head == "" {
    return ""
  }
  let args = [
    "log",
    "-z",
    "--max-count=80",
    "--skip=" + cmd.skip.max(0).to_string(),
    log_format,
    "--no-show-signature",
    "--no-notes",
  ]
  let query = cmd.query.trim().to_owned()
  let mut at = cmd.head
  if query.has_prefix("代码:") || query.has_prefix("diff:") {
    let word = if query.has_prefix("代码:") {
      query[3:].to_owned()
    } else {
      query[5:].to_owned()
    }
    if word.is_empty() || control_char(word) {
      raise Rejected("请在前缀后输入要查找的代码。")
    }
    // -G 使用正则，按字面搜索时先转义元字符，避免误将用户输入解释为表达式。
    let escaped = StringBuilder()
    for ch in word {
      let c = ch.to_string()
      if "\\.^$[](){}|*+?".contains(c) {
        escaped.write_string("\\")
      }
      escaped.write_string(c)
    }
    args.append(["--no-ext-diff", "--no-textconv", "-G" + escaped.to_string()])
  } else if query.length() >= 7 && query.length() <= 64 && hex(query.to_lower()) {
    let rev = attempt(["rev-parse", "--verify", "--quiet", query + "^{commit}"])
    if rev.code != 0 {
      return ""
    }
    let found = oid(rev.text.trim().to_owned())
    if attempt(["merge-base", "--is-ancestor", found, at]).code != 0 {
      return ""
    }
    at = found
  } else if query != "" {
    args.append(["--fixed-strings", "--regexp-ignore-case"])
    args.push(
      if query.has_prefix("@") {
        "--author=" + query[1:].to_owned()
      } else {
        "--grep=" + query
      },
    )
  }
  if cmd.path != "" {
    ignore(host("path", cmd.path))
    if cmd.kind != "folder" {
      args.push("--follow")
    }
  }
  args.append([at, "--"])
  if cmd.path != "" {
    args.push(cmd.path)
  }
  read(args)
}
