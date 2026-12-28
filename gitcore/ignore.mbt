///|
/// 预览和原生写入共用同一条规则。锚定仓库根，防止同名文件或相邻目录被误忽略。@author liy
pub fn ignore_rule(path : String, folder : Bool) -> String? {
  if path == "" ||
    path.contains("\r") ||
    path.contains("\n") ||
    path.contains(nul) ||
    path.contains("\\") ||
    path.contains(":") ||
    path.to_lower() == ".gitignore" {
    return None
  }
  for part in path.split("/") {
    if part == "" ||
      part == "." ||
      part == ".." ||
      part.to_owned().to_lower() == ".git" {
      return None
    }
  }
  let literal = path
    .replace_all(old="[", new="\\[")
    .replace_all(old="]", new="\\]")
    .replace_all(old="*", new="\\*")
    .replace_all(old="?", new="\\?")
  Some("/" + literal + (if folder { "/" } else { "" }))
}

///|
/// 按完整 Git 状态计算目录影响范围，包括搜索结果和分页以外的新文件。
pub fn ignore_matches(file : Change, path : String, folder : Bool) -> Bool {
  file.x == "?" &&
  file.y == "?" &&
  (if folder { belongs(file.path, path) } else { file.path == path })
}
