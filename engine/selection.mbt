///|
/// 临时索引从 HEAD 开始，仅复制选中的暂存版本或尚未暂存的工作区文件。@author liy
fn isolated(args : Array[String], input~ : String = "") -> String raise {
  host(
    "temporaryIndex",
    ({ "args": Json(args), "input": Json(input) } : Json).stringify(),
  )
}

///|
fn selected_restore(tree : String) -> Array[String] {
  [
    "restore",
    "--staged",
    "--source=" + tree,
    "--pathspec-from-file=-",
    "--pathspec-file-nul",
  ]
}

///|
fn real_tree() -> String raise {
  oid(attempt(["write-tree"], write=true).require().trim().to_owned())
}

///|
/// 同一路径若有部分暂存，永远选择索引版本。只在提交成功后同步从工作区提交的路径。
fn commit_selection(cmd : Command) -> String raise {
  guard !cmd.paths.is_empty() &&
    !cmd.message.trim().is_empty() &&
    !cmd.message.contains(nul) else {
    raise Rejected("请勾选文件并填写提交说明。")
  }
  let files : Map[String, @gitcore.Change] = Map([])
  for f in parse_status(cmd.raw) {
    files[f.path] = f
  }
  let cached = []
  let working = []
  let expected : Map[String, Bool] = Map([])
  for path in cmd.paths {
    guard files.get(path) is Some(f) &&
      !f.conflict() &&
      !expected.contains(path) else {
      raise Rejected(stale)
    }
    let list = if f.staged() { cached } else { working }
    if !f.staged() {
      ignore(host("workPath", path))
    }
    list.push(path)
    expected[path] = true
    if f.old != "" && (f.x == "R" || (!f.staged() && f.y == "R")) {
      if expected.contains(f.old) {
        raise Rejected(stale)
      }
      list.push(f.old)
      expected[f.old] = true
    }
  }
  let before = real_tree()
  ignore(
    isolated([
      "read-tree",
      if cmd.head == "" {
        "--empty"
      } else {
        oid(cmd.head)
      },
    ]),
  )
  if !cached.is_empty() {
    ignore(isolated(selected_restore(before), input=cached.join(nul) + nul))
  }
  if !working.is_empty() {
    ignore(
      isolated(
        ["add", "-A", "--pathspec-from-file=-", "--pathspec-file-nul"],
        input=working.join(nul) + nul,
      ),
    )
  }
  // 逐个验证实际路径，禁止隐式带上同名目录、旧路径或其他暂存内容。
  let paths = isolated([
    "diff", "--cached", "--no-renames", "--name-only", "--no-ext-diff", "-z",
  ])
  for item in paths.split(nul) {
    if item == "" {
      continue
    }
    let path = item.to_owned()
    if !expected.contains(path) {
      raise Rejected(stale)
    }
    expected.remove(path)
  }
  if !expected.is_empty() {
    raise Rejected(
      "部分勾选项没有独立的可提交改动，请刷新并检查文件。",
    )
  }
  let tree = oid(isolated(["write-tree"]).trim().to_owned())
  verify()
  ignore(
    isolated(
      ["commit", "--quiet", "--file=-", "--cleanup=whitespace"],
      input=cmd.message.trim().to_owned() + "\n",
    ),
  )
  let result = "已提交所选文件"
  try {
    let id = oid(head())
    let note = result + " " + id[:8].to_owned() + "，仅保存在本地"
    if read(["rev-parse", "HEAD^{tree}"]).trim() != tree[:] ||
      real_tree() != before {
      return note +
        "。钩子或其他进程修改了提交或暂存区，请检查提交历史和暂存区。"
    }
    if !working.is_empty() {
      write(selected_restore(id), input=working.join(nul) + nul)
    }
    note
  } catch {
    _ =>
      result +
      "，但未能同步暂存状态，请检查提交历史和暂存区，勿重复提交。"
  }
}
