///|
/// 整文件回滚只处理普通文件。用完整路径确认没有命中同名前缀目录、链接或子模块。@author liy
fn check_rollback_entry(raw : String, path : String) -> Unit raise {
  if raw == "" {
    return
  }
  let entries = raw.split(nul).to_array()
  if entries.length() != 2 ||
    !entries[1].is_empty() ||
    !(raw.has_prefix("100644 ") || raw.has_prefix("100755 ")) ||
    !raw.has_suffix("\t" + path + nul) {
    raise Rejected(
      "仅支持回滚单个普通文件，请单独检查目录、链接或子模块。",
    )
  }
}

///|
/// 确认与执行使用同一份计算。实际写入时重新读取三侧版本，拒绝界面传入的过期选择。
fn rollback_file(cmd : Command) -> String raise {
  let path = cmd.path
  guard parse_status(cmd.raw).iter().find_first(f => f.path == path)
    is Some(file) else {
    raise Rejected(stale)
  }
  let kind = file.rollback_kind()
  if kind == "" || path == "" {
    raise Rejected("此变更无法按单个文件回滚。")
  }
  let fresh = kind == "new"
  let disk = host("rollbackHash", path)
  let missing = disk == "missing"
  let base = if cmd.head == "" {
    ""
  } else {
    read(["ls-tree", "-z", oid(cmd.head), "--", path])
  }
  let index = read(["ls-files", "--stage", "-z", "--", path])
  check_rollback_entry(base, path)
  check_rollback_entry(index, path)
  if fresh != (base == "") || (fresh && missing && index == "") {
    raise Rejected(stale)
  }
  let version = digest(
    [path, cmd.head, file.x + file.y, base, index, disk].join(nul),
  )
  if cmd.action == "rollbackPreview" {
    return ({ "version": Json(version), "missing": Json(missing) } : Json).stringify()
  }
  if version != cmd.version || (cmd.confirmDelete && (!fresh || missing)) {
    raise Rejected(stale)
  }
  // 新增路径没有 HEAD 版本，只移出索引。删除磁盘文件必须额外选择。
  let args : Array[String] = if !fresh {
    [
      "restore",
      "--source=" + oid(cmd.head),
      "--staged",
      "--worktree",
      "--",
      path,
    ]
  } else if index != "" {
    ["rm", "--cached", "-f", "--quiet", "--", path]
  } else {
    []
  }
  let mode = if !fresh {
    "restore"
  } else if cmd.confirmDelete {
    "delete"
  } else if missing {
    "recover-new"
  } else {
    "keep"
  }
  ignore(
    host(
      "applyRollback",
      ({ "args": Json(args), "target": Json(mode), "input": Json(disk) } : Json).stringify(),
    ),
  )
  match mode {
    "delete" =>
      "已回滚新增并删除本地文件，可从恢复记录找回"
    "recover-new" => "已将暂存内容恢复到本地，并取消暂存"
    "keep" => "已保留本地文件，未加入本次提交"
    _ => "已恢复到最近一次提交的版本"
  }
}
