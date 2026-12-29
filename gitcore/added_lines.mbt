///|
/// 构造新文件的索引内容。原始补丁保留 CR、空行和末行无换行标记，选择只接受新增行。@author liy
#derive(ToJson)
pub(all) struct AddedContent {
  empty : Bool
  text : String
}

///|
pub fn added_content(
  raw : String,
  keys : Array[String],
  reverse : Bool,
) -> AddedContent? {
  let wanted : Map[String, Bool] = Map([])
  for key in keys {
    wanted[key] = true
  }
  guard !wanted.is_empty() &&
    wanted.length() == keys.length() &&
    raw.contains("\nnew file mode 100") &&
    !raw.contains("\ndiff --git ") &&
    raw.split_once("\n@@ -0,0 +") is Some((_, rest)) &&
    rest.split_once("\n") is Some((_, body)) else {
    return None
  }
  let keep = []
  let mut pos = 0
  let mut newline = true
  for row in body.split("\n") {
    if row.is_empty() {
      continue
    }
    if row.has_prefix("\\") {
      newline = false
      continue
    }
    if !row.has_prefix("+") || !newline {
      return None
    }
    pos += 1
    let key = "+\{pos}"
    if wanted.contains(key) != reverse {
      keep.push(row[1:].to_owned())
    }
    wanted.remove(key)
  }
  if !wanted.is_empty() {
    return None
  }
  if keep.is_empty() {
    return Some({ empty: true, text: "", })
  }
  let included_last = keys.contains("+\{pos}") != reverse
  let tail = if included_last && !newline { "" } else { "\n" }
  Some({ empty: false, text: keep.join("\n") + tail, })
}
