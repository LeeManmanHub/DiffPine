///|
/// DiffPine 的工作区、索引和历史文件模型。@author liy
pub let nul : String = String::make(1, (0).unsafe_to_char())

///|
#derive(ToJson)
pub(all) struct Change {
  path : String
  old : String
  x : String
  y : String
}

///|
/// Git 的双列状态中，左列代表暂存区，右列代表工作区。
pub fn Change::conflict(self : Change) -> Bool {
  let code = self.x + self.y
  code.contains("U") || code == "AA" || code == "DD"
}

///|
pub fn Change::staged(self : Change) -> Bool {
  self.x != " " && self.x != "?" && !self.conflict()
}

///|
pub fn Change::pending(self : Change) -> Bool {
  self.y != " " && !self.conflict()
}

///|
pub fn Change::partial(self : Change) -> Bool {
  self.staged() && self.pending()
}

///|
pub fn Change::kind(self : Change, index : Bool) -> String {
  if self.conflict() {
    "U"
  } else if index || !self.pending() {
    self.x
  } else if self.y == "?" {
    "?"
  } else {
    self.y
  }
}

///|
/// 按整条路径对比 HEAD。暂存删除后重建的同名文件仍属于已跟踪路径。@author liy
pub fn Change::rollback_kind(self : Change) -> String {
  if self.old != "" || self.conflict() {
    return ""
  }
  match self.x + self.y {
    "??" | " A" | "A " | "AM" | "AD" => "new"
    "D " | "D?" | " D" | "MD" => "deleted"
    " M" | "M " | "MM" => "modified"
    _ => ""
  }
}

///|
/// 使用 NUL 分隔记录。保留空格、中文、特殊符号以及重命名前的路径。
pub fn parse_status(raw : String) -> Array[Change] {
  let fields = raw.split(nul).to_array()
  let files : Array[Change] = []
  let deleted : Map[String, Int32] = Map([])
  let mut i = 0
  while i < fields.length() {
    let line = fields[i].to_owned()
    i += 1
    if line.length() < 4 {
      continue
    }
    let x = line[:1].to_owned()
    let y = line[1:2].to_owned()
    let path = line[3:].to_owned()
    let mut old = ""
    if (x == "R" || x == "C" || y == "R" || y == "C") && i < fields.length() {
      old = fields[i].to_owned()
      i += 1
    }
    if x == "D" {
      deleted[path] = files.length()
    }
    if x == "?" {
      if deleted.get(path) is Some(pos) {
        files[pos] = { path, old, x: "D", y: "?", }
        continue
      }
    }
    files.push({ path, old, x, y, })
  }
  files
}

///|
/// --name-status -z 在重命名时按原路径、新路径排列，与 porcelain 相反。
pub fn parse_changes(raw : String) -> Array[Change] {
  let fields = raw.split(nul).to_array()
  let files : Array[Change] = []
  let mut i = 0
  while i + 1 < fields.length() {
    let code = fields[i].to_owned()
    if code == "" {
      break
    }
    let x = code[:1].to_owned()
    let mut path = fields[i + 1].to_owned()
    i += 2
    let mut old = ""
    if (x == "R" || x == "C") && i < fields.length() {
      old = path
      path = fields[i].to_owned()
      i += 1
    }
    if path != "" {
      files.push({ path, old, x, y: " ", })
    }
  }
  files
}

///|
/// 历史记录保留父提交列表，以便明确合并提交的比较基准。
#derive(ToJson)
pub(all) struct Revision {
  id : String
  parents : String
  author : String
  date : String
  title : String
}

///|
pub fn parse_log(raw : String) -> Array[Revision] {
  let fields = raw.split(nul).to_array()
  let log : Array[Revision] = []
  let mut i = 0
  while i + 4 < fields.length() {
    log.push({
      id: fields[i].to_owned(),
      parents: fields[i + 1].to_owned(),
      author: fields[i + 2].to_owned(),
      date: fields[i + 3].to_owned(),
      title: fields[i + 4].to_owned(),
    })
    i += 5
  }
  log
}

///|
/// 文件夹不隐式包含名字有共同前缀的其他路径，例如 src 与 src2。
pub fn belongs(path : String, folder : String) -> Bool {
  folder == "" || path.has_prefix(folder + "/")
}

///|
pub fn filename(path : String) -> String {
  match path.rev_after("/") {
    Some(name) => name.to_owned()
    None => path
  }
}

///|
pub fn dirname(path : String) -> String {
  match path.rev_before("/") {
    Some(dir) => dir.to_owned()
    None => ""
  }
}
