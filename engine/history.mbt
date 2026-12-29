///|
/// 历史工具仅使用本机已有的引用。先解析两个端点，后续文件预览绑定完整对象号。@author liy
fn resolve_revision(value : String) -> String raise {
  let rev = value.trim().to_owned()
  if rev == "" ||
    rev.has_prefix("-") ||
    rev.length() > 1024 ||
    control_char(rev) ||
    rev.contains(":") ||
    rev.contains("..") {
    raise Rejected("请输入有效的本地分支、标签或提交编号。")
  }
  let result = attempt([
    "rev-parse",
    "--verify",
    "--end-of-options",
    rev + "^{commit}",
  ])
  if result.code != 0 {
    raise Rejected("无法在本机解析此版本：" + rev)
  }
  oid(result.text.trim().to_owned())
}

///|
fn compare_revisions(cmd : Command) -> String raise {
  let left = resolve_revision(cmd.source)
  let right = resolve_revision(cmd.target)
  let base = if cmd.track {
    let found = attempt(["merge-base", left, right])
    if found.code != 0 {
      raise Rejected("没有找到共同祖先，请改用直接比较。")
    }
    oid(found.text.trim().to_owned())
  } else {
    left
  }
  let raw = read([
    "diff", "--name-status", "-z", "--find-renames", "--no-ext-diff", "--no-textconv",
    "--no-relative", base, right, "--",
  ])
  (
    {
      "raw": Json(raw),
      "source": Json(left),
      "target": Json(right),
      "base": Json(base),
    } : Json).stringify()
}

///|
/// 带注释的标签使用剥离后的提交。标签、分支均返回完整引用供选择，避免名称碰撞。
fn history_refs() -> String raise {
  read([
    "for-each-ref", "--format=%(objectname)%09%(*objectname)%09%(refname)", "refs/heads/",
    "refs/remotes/", "refs/tags/",
  ])
}

///|
fn history_graph(cmd : Command) -> String raise {
  let count = (cmd.skip.max(0).min(4500) + 120).to_string()
  let args = [
    "log",
    "-z",
    "--no-show-signature",
    "--no-notes",
    "--max-count=" + count,
  ]
  if cmd.kind == "reflog" {
    args.append([
      "-g", "--all", "--format=%H%x00%P%x00%gn%x00%at000%x00%gD · %gs",
    ])
  } else {
    args.append([log_format, "--topo-order"])
    if cmd.kind == "branch" {
      args.push(resolve_revision(cmd.target))
    } else {
      args.append(["--branches", "--remotes", "--tags"])
      if cmd.head != "" {
        args.push(oid(cmd.head))
      }
    }
  }
  args.push("--")
  let raw = read(args)
  ({ "raw": Json(raw), "names": Json(history_refs()) } : Json).stringify()
}

///|
fn revision_info(cmd : Command) -> String raise {
  let id = resolve_revision(oid(cmd.oid))
  let raw = read([
    "log", "-1", "-z", "--no-show-signature", "--no-notes", log_format, id, "--",
  ])
  let body = read([
    "show", "--no-patch", "--no-notes", "--no-show-signature", "--format=%B", id,
  ])
  let header = read(["cat-file", "commit", id])
    .split("\n\n")
    .next()
    .unwrap_or("")
  let signed = header.contains("\ngpgsig ") ||
    header.contains("\ngpgsig-sha256 ")
  (
    {
      "raw": Json(raw),
      "body": Json(body.trim_end(chars="\r\n").to_owned()),
      "signed": Json(signed),
    } : Json).stringify()
}
