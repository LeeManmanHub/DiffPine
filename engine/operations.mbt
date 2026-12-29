///|
/// 改写历史或重放提交必须先查看计划。预览和执行均重新读取分支、提交和目标。@author liy
fn private_history(id : String) -> Unit raise {
  let known = read([
    "for-each-ref",
    "--count=1",
    "--contains=" + id,
    "--format=%(refname)",
    "refs/remotes",
    "refs/tags",
  ])
  if !known.trim().is_empty() {
    raise Rejected(
      "将要改写的提交已被远端跟踪分支或标签引用，请保留原历史。",
    )
  }
}

///|
/// 允许不相交的新文件存在。忽略文件也不能被变基或拣选过程中检出的路径覆盖。
fn protect_local_files(cmd : Command, paths : String) -> Unit raise {
  let changes = parse_status(cmd.raw)
  if changes.any(f => f.x != "?" || f.y != "?") {
    raise Rejected(
      "请先提交或临时保存已跟踪改动，再执行此操作。",
    )
  }
  let untracked = changes.map(f => f.path)
  for
    line in read([
      "ls-files", "--others", "--ignored", "--exclude-standard", "-z",
    ]).split(nul) {
    if !line.is_empty() {
      untracked.push(line.to_owned())
    }
  }
  let files : Map[String, Bool] = Map([])
  let dirs : Map[String, Bool] = Map([])
  for name in paths.split(nul) {
    if name.is_empty() {
      continue
    }
    let mut dir = name.trim_start(chars="\r\n").to_owned().to_upper()
    files[dir] = true
    while dir.contains("/") {
      dir = @gitcore.dirname(dir)
      dirs[dir] = true
    }
  }
  for name in untracked {
    let mut path = name.to_upper().trim_end(chars="/").to_owned()
    if dirs.contains(path) {
      raise Rejected("有同名路径需要先处理：" + name)
    }
    while path != "" {
      if files.contains(path) {
        raise Rejected("可能覆盖未跟踪或忽略文件：" + name)
      }
      path = @gitcore.dirname(path)
    }
  }
}

///|
fn operation_files(a : String, b : String) -> String raise {
  read([
    "diff", "--no-ext-diff", "--no-textconv", "--name-status", "-z", "--no-renames",
    a, b, "--",
  ])
}

///|
fn changed_names(raw : String) -> String {
  @gitcore.parse_changes(raw).map(f => f.path).join(nul)
}

///|
/// 只处理单个普通提交的拣选、未共享的线性历史变基和最近一次普通提交的修订。
fn history_operation(cmd : Command) -> String raise {
  let action = cmd.kind
  let apply = cmd.action == "historyApply"
  let target = resolve_revision(cmd.target)
  let current = oid(cmd.head)
  let branch = current_branch()
  if action != "branch" && (branch == "" || branch != cmd.branch) {
    raise Rejected("请先检出本地分支。")
  }
  let mut raw = ""
  let mut list = ""
  let mut detail = ""
  let mut expected = ""
  let mut base = ""
  let mut note = ""
  let args = [
    "-c", "core.editor=true", "-c", "submodule.recurse=false", "-c", "rerere.autoupdate=false",
  ]
  match action {
    "branch" => {
      let name = check_branch(cmd.message)
      if attempt(["show-ref", "--verify", "--quiet", "refs/heads/" + name]).code ==
        0 {
        raise Rejected("本地已有同名分支，请换一个名称。")
      }
      args.append(["branch", "--no-track", name, target])
      detail = "将在所选提交新建分支 " +
        name +
        "，当前工作区保持不变。"
      note = "已创建分支 " + name
    }
    "amend" => {
      if current != target {
        raise Rejected(stale)
      }
      base = single_parent(
        current, "请对普通的最近一次本地提交使用修订。",
      )
      private_history(current)
      if cmd.message.trim().is_empty() || cmd.message.contains(nul) {
        raise Rejected("请填写提交说明。")
      }
      expected = if cmd.track {
        real_tree()
      } else {
        oid(read(["rev-parse", current + "^{tree}"]).trim().to_owned())
      }
      raw = operation_files(base, expected)
      if raw == "" {
        raise Rejected("修订后提交将为空，已停止。")
      }
      detail = if cmd.track {
        "将修订说明并纳入完整暂存区。未暂存的部分保留在磁盘。下方为修订后的全部文件。"
      } else {
        "仅修改提交说明，全部暂存与未暂存内容保持原样。下方为原提交清单。"
      }
      args.append([
        "commit", "--amend", "--quiet", "--file=-", "--cleanup=whitespace",
      ])
      if !cmd.track {
        args.push("--only")
      }
      note = "已修订本地提交"
    }
    "pick" => {
      base = single_parent(
        target, "请选择一个普通提交进行拣选，不支持初始或合并提交。",
      )
      if attempt(["merge-base", "--is-ancestor", target, current]).code == 0 {
        raise Rejected("当前分支已经包含该提交。")
      }
      let same = read(["cherry", current, target, base])
      if same.has_prefix("-") {
        raise Rejected(
          "当前分支已有相同的补丁，无需重复拣选。",
        )
      }
      raw = operation_files(base, target)
      if raw == "" {
        raise Rejected("此提交没有可拣选的文件改动。")
      }
      protect_local_files(cmd, changed_names(raw))
      list = read(["log", "-1", "-z", "--no-notes", log_format, target, "--"])
      args.append(["cherry-pick", "--no-edit", target])
      detail = "只将该提交的修改应用到当前分支，成功后创建一条本地提交。若有冲突，可逐块处理或中止。"
      note = "已拣选到当前分支"
    }
    "rebase" => {
      let common = attempt(["merge-base", current, target])
      if common.code != 0 {
        raise Rejected("没有找到共同祖先，无法变基。")
      }
      base = oid(common.text.trim().to_owned())
      if base == target {
        raise Rejected("当前分支已包含目标版本。")
      }
      let range = target + ".." + current
      let ids = lines(read(["rev-list", "--reverse", range]))
      if !ids.is_empty() {
        if !read(["rev-list", "--merges", "--max-count=1", range])
          .trim()
          .is_empty() {
          raise Rejected(
            "待重放历史包含合并提交。为保留分支关系，请改用合并。",
          )
        }
        private_history(oid(ids[0]))
        list = read([
          "log", "--reverse", "-z", "--no-notes", log_format, range, "--",
        ])
      }
      raw = operation_files(current, target)
      // 中间提交也可能短暂检出一个随后被删除的文件，保护每个经过的路径。
      let replay = read([
        "log", "--format=", "--name-only", "-z", "--no-renames", "--no-ext-diff",
        "--no-textconv", range, "--",
      ])
      protect_local_files(cmd, changed_names(raw) + nul + replay)
      detail = "先检出目标，再按原顺序重放 \{ids.length()} 条本地提交。已在目标中的等效修改可能被跳过。文件清单显示当前与目标的差异，最终内容取决于重放和冲突处理。"
      args.append([
        "rebase", "--no-fork-point", "--no-autostash", "--no-update-refs", "--no-rebase-merges",
        target,
      ])
      note = "已完成本地变基"
    }
    _ => raise Rejected("未知历史操作。")
  }
  let stamp = digest(
    [
      cmd.kind,
      branch,
      current,
      target,
      base,
      cmd.message,
      cmd.track.to_string(),
      raw,
      list,
      expected,
    ].join(nul),
  )
  if !apply {
    let plan : Json = {
      "version": Json(stamp),
      "target": Json(target),
      "base": Json(base),
      "raw": Json(raw),
      "list": Json(list),
      "detail": Json(detail),
    }
    return plan.stringify()
  }
  if stamp != cmd.version {
    raise Rejected("历史操作预览已变化，请重新核对。")
  }
  verify()
  if action == "amend" {
    write(args, input=cmd.message.trim().to_owned() + "\n")
    if read(["rev-parse", "HEAD^{tree}"]).trim() != expected[:] {
      return "已修订提交，钩子或其他进程改变了最终内容，请检查提交历史和暂存区。"
    }
  } else {
    let result = attempt(args, write=true)
    if result.code != 0 {
      if has_unmerged() || host("operation", "") != "" {
        return "操作已暂停，请检查冲突后继续或中止。"
      }
      ignore(result.require())
    }
  }
  note + " · 未推送"
}
