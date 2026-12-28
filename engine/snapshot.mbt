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
fn parse_input(input : Json) -> String raise {
  match input {
    { "parser": "status", "text": String(raw), .. } => snapshot(raw)
    { "parser": "changes", "text": String(raw), .. } =>
      Json(@gitcore.parse_changes(raw).map(entry)).stringify()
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
