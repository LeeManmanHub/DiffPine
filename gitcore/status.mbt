///|
/// 除去 porcelain v1 的分支头，原样保留文件记录供快照和目录树共用。@author liy
pub(all) struct Status {
  branch : String
  tracking : String
  raw : String
  files : Array[Change]
}

///|
pub fn status(text : String) -> Status? {
  guard text.split_once(nul) is Some((first, rest)) && first.has_prefix("## ") else {
    return None
  }
  let label = first[3:]
  let name = if label.has_prefix("No commits yet on ") {
    label["No commits yet on ".length():]
  } else if label.has_prefix("Initial commit on ") {
    label["Initial commit on ".length():]
  } else {
    label
  }
  let (branch, tracking) = if name.has_prefix("HEAD (") {
    ("分离 HEAD", "")
  } else if name.split_once("...") is Some((branch, target)) {
    (branch.to_owned(), target.to_owned())
  } else {
    (name.to_owned(), "")
  }
  let raw = rest.to_owned()
  Some({ branch, tracking, raw, files: parse_status(raw), })
}

///|
/// 合并的索引记录由元数据、制表符和原始路径组成。路径自身允许制表符。
#derive(ToJson)
pub(all) struct StageEntry {
  stage : Int32
  mode : String
  id : String
  path : String
}

///|
pub fn parse_stages(text : String) -> Array[StageEntry]? {
  let rows = []
  for row in text.split(nul) {
    if row.is_empty() {
      continue
    }
    guard row.split_once("\t") is Some((meta, path)) && !path.is_empty() else {
      return None
    }
    let fields = meta.split(" ").to_array()
    if fields.length() != 3 {
      return None
    }
    let stage = match fields[2] {
      "1" => 1
      "2" => 2
      "3" => 3
      _ => return None
    }
    rows.push({
      stage,
      mode: fields[0].to_owned(),
      id: fields[1].to_owned(),
      path: path.to_owned(),
    })
  }
  Some(rows)
}
