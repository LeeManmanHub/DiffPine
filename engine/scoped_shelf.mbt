///|
/// 按文件临时保存。用临时索引构造标准的 Stash 父提交，避免把范围外已暂存文件写入记录。@author liy
fn shelf_tree() -> String raise {
  oid(isolated(["write-tree"]).trim().to_owned())
}

///|
fn shelf_commit(
  tree : String,
  parents : Array[String],
  label : String,
) -> String raise {
  let args = ["commit-tree", oid(tree)]
  for p in parents {
    args.append(["-p", oid(p)])
  }
  oid(isolated(args, input=label + "\n").trim().to_owned())
}

///|
fn selected_paths(paths : Array[String]) -> String {
  paths.join(nul) + nul
}

///|
fn add_for_shelf(paths : Array[String]) -> Unit raise {
  if !paths.is_empty() {
    ignore(
      isolated(
        ["add", "-A", "--pathspec-from-file=-", "--pathspec-file-nul"],
        input=selected_paths(paths),
      ),
    )
  }
}

///|
fn save_subset(cmd : Command) -> String raise {
  let base = oid(cmd.head)
  if cmd.paths.is_empty() {
    raise Rejected("请至少选择一个要临时保存的文件。")
  }
  let entries : Map[String, @gitcore.Change] = Map([])
  for f in parse_status(cmd.raw) {
    entries[f.path] = f
  }
  let tracked = []
  let staged = []
  let work = []
  let fresh = []
  for name in cmd.paths {
    guard entries.get(name) is Some(f) && !f.conflict() else {
      raise Rejected(stale)
    }
    entries.remove(name)
    ignore(host("workPath", name))
    if f.y == "?" {
      guard f.x == "?" && cmd.track else {
        raise Rejected(
          "同一路径包含删除与新文件，请分别处理。",
        )
      }
      fresh.push(name)
      continue
    }
    if f.x == "T" || f.y == "T" || f.y == "R" || f.x == "C" {
      raise Rejected("请先处理类型变更或未暂存的路径移动。")
    }
    tracked.push(name)
    if f.staged() {
      staged.push(name)
      if f.x == "R" {
        if entries.contains(f.old) || cmd.paths.contains(f.old) {
          raise Rejected("重命名原路径上另有改动，请先处理。")
        }
        ignore(host("workPath", f.old))
        tracked.push(f.old)
        staged.push(f.old)
      }
    }
    if f.pending() {
      work.push(name)
    }
  }
  let real = real_tree()
  ignore(isolated(["read-tree", base]))
  if !staged.is_empty() {
    ignore(isolated(selected_restore(real), input=selected_paths(staged)))
  }
  let index_id = shelf_commit(shelf_tree(), [base], "index on " + cmd.branch)
  add_for_shelf(work)
  let current = shelf_tree()
  let parents = [base, index_id]
  if !fresh.is_empty() {
    ignore(isolated(["read-tree", "--empty"]))
    add_for_shelf(fresh)
    let tree = shelf_tree()
    let stored = read(["ls-tree", "-r", "--name-only", "-z", tree])
    let names = stored
      .split(nul)
      .filter(v => !v.is_empty())
      .map(s => s.to_owned())
      .to_array()
    if names.length() != fresh.length() || !fresh.all(p => names.contains(p)) {
      raise Rejected(stale)
    }
    parents.push(shelf_commit(tree, [], "untracked files on " + cmd.branch))
  }
  let label = "On " +
    cmd.branch +
    ": " +
    (if cmd.message.trim().is_empty() {
      "DiffPine 选择性保存"
    } else {
      cmd.message
    })
  let id = shelf_commit(current, parents, label)
  verify()
  write(["stash", "store", "-m", label, id])
  // 确保 Stash 引用已落地，且用户预览的索引和工作区未改变，才收起这些路径。
  try {
    ignore(check_shelf(id))
    verify()
    if !tracked.is_empty() {
      write(
        [
          "restore",
          "--source=" + base,
          "--staged",
          "--worktree",
          "--pathspec-from-file=-",
          "--pathspec-file-nul",
        ],
        input=selected_paths(tracked),
      )
    }
    if !fresh.is_empty() {
      ignore(
        host(
          "shelveNew",
          ({ "paths": Json(fresh), "target": Json(id) } : Json).stringify(),
        ),
      )
    }
  } catch {
    _ =>
      return "已建立临时保存，但未完全收起，请检查工作区和临时保存记录，勿重复操作。"
  }
  "已临时保存 \{cmd.paths.length()} 个文件 · " + id[:8].to_owned()
}

///|
fn shelf_names(raw : String) -> Array[String] {
  @gitcore.parse_changes(raw).map(f => f.path)
}

///|
/// 其他任务仍在工作区时，只恢复起点一致、路径完全分离的一份记录，不替换无关索引。
fn restore_subset(cmd : Command, id : String) -> String raise {
  let parts = read(["rev-list", "--parents", "-1", id])
    .trim()
    .split(" ")
    .map(s => s.to_owned())
    .to_array()
  guard (parts.length() == 3 || parts.length() == 4) && parts[1] == cmd.head else {
    raise Rejected(
      "请先提交或临时保存当前改动，再跨提交恢复。",
    )
  }
  let files = shelf_names(operation_files(cmd.head, id))
  let index = shelf_names(operation_files(cmd.head, oid(parts[2])))
  let fresh = if parts.length() == 4 {
    read(["ls-tree", "-r", "--name-only", "-z", oid(parts[3])])
    .split(nul)
    .filter(s => !s.is_empty())
    .map(v => v.to_owned())
    .to_array()
  } else {
    []
  }
  let union = files.copy()
  union.append(index[:])
  union.append(fresh[:])
  let dirty = parse_status(cmd.raw).map(f => f.path)
  for f in parse_status(cmd.raw) {
    if f.old != "" {
      dirty.push(f.old)
    }
  }
  for
    line in read([
      "ls-files", "--others", "--ignored", "--exclude-standard", "-z",
    ]).split(nul) {
    if !line.is_empty() {
      dirty.push(line.to_owned())
    }
  }
  let names = dirty.map(s => s.to_upper())
  for path in union {
    ignore(host("workPath", path))
    let p = path.to_upper()
    if names.any(s => p == s || @gitcore.belongs(s, p) || @gitcore.belongs(p, s)) {
      raise Rejected(
        "请先提交或临时保存同一路径上的修改：" + path,
      )
    }
  }
  verify()
  try {
    if !files.is_empty() {
      write(
        [
          "restore",
          "--source=" + id,
          "--worktree",
          "--pathspec-from-file=-",
          "--pathspec-file-nul",
        ],
        input=selected_paths(files),
      )
    }
    if !fresh.is_empty() {
      write(
        [
          "restore",
          "--source=" + parts[3],
          "--worktree",
          "--pathspec-from-file=-",
          "--pathspec-file-nul",
        ],
        input=selected_paths(fresh),
      )
    }
    if cmd.track && !index.is_empty() {
      write(selected_restore(parts[2]), input=selected_paths(index))
    }
  } catch {
    _ =>
      raise Rejected(
        "恢复未完全成功，原记录已保留。请刷新并检查工作区和暂存区。",
      )
  }
  "已恢复指定文件，保留其他改动与临时保存记录"
}
