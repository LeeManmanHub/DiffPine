///|
/// 一次走过所有路径，累计每层的文件数、可提交数和审阅进度。@author liy
pub struct Folder {
  path : String
  dirs : Map[String, Folder]
  files : Array[Change]
  mut count : Int32
  mut selected : Int32
  mut conflicts : Int32
  mut seen : Int32
  mut added : Int32
  mut deleted : Int32
  mut modified : Int32
  mut partial : Int32
  mut fresh : Int32
}

///|
fn Folder::new(path : String) -> Folder {
  {
    path,
    dirs: {},
    files: [],
    count: 0,
    selected: 0,
    conflicts: 0,
    seen: 0,
    added: 0,
    deleted: 0,
    modified: 0,
    partial: 0,
    fresh: 0,
  }
}

///|
fn Folder::accumulate(
  self : Folder,
  file : Change,
  reviewed : Bool,
  selected : Bool,
  index : Bool,
) -> Unit {
  self.count += 1
  self.selected += selected.to_int()
  self.conflicts += file.conflict().to_int()
  self.seen += reviewed.to_int()
  // 每个文件仅计一次，部分暂存独立计数，目录和该视图里的文件状态保持一致。
  self.partial += file.partial().to_int()
  match file.kind(index) {
    "A" => self.added += 1
    "D" => self.deleted += 1
    "?" => self.fresh += 1
    "U" => ()
    _ => self.modified += 1
  }
}

///|
/// 文件夹三态反映子文件的本次提交选择，部分暂存使用独立标记。
pub fn Folder::check(self : Folder) -> String {
  if self.count == self.conflicts {
    "locked"
  } else if self.selected == 0 {
    "off"
  } else if self.selected == self.count - self.conflicts {
    "on"
  } else {
    "mixed"
  }
}

///|
/// 对选中状态和显示版本各求值一次，整条祖先路径共享这次判断。
pub fn make_tree(
  files : Array[Change],
  seen : Map[String, Bool],
  selected~ : (Change) -> Bool = _ => false,
  index~ : (Change) -> Bool = _ => false,
) -> Folder {
  let root = Folder::new("")
  for file in files {
    let reviewed = seen.get_or_default(file.path, false)
    let chosen = !file.conflict() && selected(file)
    let staged = index(file)
    let mut node = root
    node.accumulate(file, reviewed, chosen, staged)
    let parts = file.path.split("/").to_array()
    for i = 0; i + 1 < parts.length(); i = i + 1 {
      let name = parts[i].to_owned()
      let prefix = if node.path == "" { name } else { node.path + "/" + name }
      node = node.dirs.get_or_init(name, () => Folder::new(prefix))
      node.accumulate(file, reviewed, chosen, staged)
    }
    node.files.push(file)
  }
  root
}

///|
/// 路径搜索支持旧文件名，多词按空格交集匹配。
pub fn matches(file : Change, query : String) -> Bool {
  if query == "" {
    return true
  }
  let text = (file.path + " " + file.old).to_lower()
  for word in query.to_lower().split(" ") {
    if !text.contains(word) {
      return false
    }
  }
  true
}

///|
/// 树与列表共用稳定的文件顺序，用于键盘导航和“下个未审”。
pub fn Folder::ordered(self : Folder) -> Array[Change] {
  let items : Array[Change] = []
  fn visit(dir : Folder) -> Unit {
    let dirs = dir.dirs.values().to_array()
    dirs.sort_by((a, b) => a.path.to_lower().lexical_compare(b.path.to_lower()))
    for child in dirs {
      visit(child)
    }
    dir.files.sort_by((a, b) => {
      a.path.to_lower().lexical_compare(b.path.to_lower())
    })
    for file in dir.files {
      items.push(file)
    }
  }
  visit(self)
  items
}
