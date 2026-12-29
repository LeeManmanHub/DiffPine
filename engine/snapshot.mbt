///|
/// 本机和界面使用 gitcore 的同一份文件判断。传回宿主的标志只用于备份和文件访问。@author liy
fn entry(file : @gitcore.Change) -> Json {
  {
    "Path": Json(file.path),
    "Old": Json(file.old),
    "X": Json(file.x),
    "Y": Json(file.y),
    "Conflict": Json(file.conflict()),
    "Staged": Json(file.staged()),
    "Pending": Json(file.pending()),
  }
}

///|
fn snapshot(text : String) -> String raise {
  guard @gitcore.status(text) is Some(s) else {
    raise Rejected("无法解析 Git 工作区状态。")
  }
  let result : Json = {
    "branch": Json(s.branch),
    "tracking": Json(s.tracking),
    "files": Json(s.files.map(entry)),
  }
  result.stringify()
}

///|
fn pick_lines(raw : String, keys : Json, reverse : Bool) -> String raise {
  guard @gitcore.selected_patch(raw, @json.from_json(keys), reverse)
    is Some(result) else {
    raise Rejected(
      "选中行已变化或无法分离，请重新选择。文件末尾无换行时请同时选择替换的两行。",
    )
  }
  result
}

///|
fn parse_input(input : Json) -> String raise {
  match input {
    {
      "parser": "addedLines",
      "text": String(raw),
      "keys": keys,
      "reverse": direction,
      ..
    } => {
      guard @gitcore.added_content(
          raw,
          @json.from_json(keys),
          @json.from_json(direction),
        )
        is Some(content) else {
        raise Rejected("新增文件的选中行已变化，请重新预览。")
      }
      Json(content).stringify()
    }
    {
      "parser": "pointBlock",
      "patch": String(patch),
      "saved": String(saved),
      "live": String(live),
      "index": n,
      ..
    } => {
      guard @gitcore.restore_block(patch, saved, live, @json.from_json(n))
        is Some(result) else {
        raise Rejected("检查点差异块已变化，请重新比较。")
      }
      result
    }
    { "parser": "clone", "source": String(source), "path": String(path), .. } =>
      clone_args(source, path)
    { "parser": "status", "text": String(raw), .. } => snapshot(raw)
    { "parser": "changes", "text": String(raw), .. } =>
      Json(@gitcore.parse_changes(raw).map(entry)).stringify()
    {
      "parser": "lines",
      "text": String(raw),
      "keys": keys,
      "reverse": True,
      ..
    } => pick_lines(raw, keys, true)
    { "parser": "lines", "text": String(raw), "keys": keys, .. } =>
      pick_lines(raw, keys, false)
    { "parser": "hunk", "text": String(raw), "index": index, .. } => {
      let n : Int32 = @json.from_json(index)
      guard @gitcore.extract_hunk(raw, n) is Some(selected) else {
        raise Rejected("差异块已变化。")
      }
      selected
    }
    { "parser": "ranges", "before": String(a), "after": String(b), .. } =>
      object_ranges(a, b)
    { "parser": "conflict", .. } => parse_conflict(input)
    _ => {
      let request : Command = @json.from_json(input)
      request.execute()
    }
  }
}
