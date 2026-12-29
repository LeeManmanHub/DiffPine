///|
/// Git 的完整状态始终保留。仅在工作区按跟踪状态组织显示、导航和批量暂存范围。@author liy
pub(all) struct WorkGroups {
  changes : Array[Change]
  candidates : Array[Change]
  generated : Array[Change]
  reasons : Map[String, String]
}

///|
/// 识别 Vite 等工具生成的散列资源。单独出现 static、assets 或 index.html 不作为依据。
fn bundle_root(path : String) -> String? {
  let dir = dirname(path)
  if filename(dir) != "assets" {
    return None
  }
  let file = filename(path)
  let parts = file.split(".").to_array()
  if parts.length() < 2 {
    return None
  }
  let base = parts[0]
  if base.length() < 10 || base[base.length() - 9:base.length() - 8] != "-" {
    return None
  }
  let token = base[base.length() - 8:].to_owned()
  if !token
    .iter()
    .all(c => {
      (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-'
    }) {
    return None
  }
  Some(dirname(dir))
}

///|
/// 只在同一输出目录存在入口文件和多份带散列的资源时分组。保留独立手写静态页。
fn generated_roots(files : Array[Change]) -> Map[String, Bool] {
  let entries : Map[String, Bool] = Map([])
  let bundles : Map[String, Int32] = Map([])
  for f in files {
    let path = f.path.to_lower()
    if filename(path) == "index.html" {
      let dir = dirname(path)
      if filename(dir) == "static" {
        entries[dir] = true
      }
    } else if bundle_root(path) is Some(dir) {
      bundles[dir] = bundles.get_or_default(dir, 0) + 1
    }
  }
  let result : Map[String, Bool] = Map([])
  for root, _ in entries {
    if bundles.get_or_default(root, 0) >= 5 {
      result[root] = true
    }
  }
  result
}

///|
fn local_artifact(path : String, roots : Map[String, Bool]) -> String {
  let name = filename(path)
  if name.has_suffix(".iml") ||
    name.has_suffix(".iws") ||
    name == ".ds_store" ||
    name == "thumbs.db" {
    return "本机配置"
  }
  if name.has_suffix(".log") ||
    name.has_suffix(".log.gz") ||
    name.has_suffix(".class") ||
    name.has_suffix(".pyc") ||
    name.has_suffix(".tsbuildinfo") {
    return "日志或编译缓存"
  }
  let mut dir = dirname(path)
  while dir != "" {
    match filename(dir) {
      ".idea" | ".vscode" | ".vs" | ".settings" => return "编辑器配置"
      "target"
      | "dist"
      | "build"
      | "out"
      | ".gradle"
      | ".next"
      | ".nuxt"
      | ".vite"
      | "coverage"
      | "__pycache__"
      | ".pytest_cache"
      | ".cache" => return "构建输出或缓存"
      "node_modules" | ".venv" => return "依赖目录"
      "static" if roots.contains(dir) =>
        return "同目录存在入口页和多份打包资源"
      _ => ()
    }
    dir = dirname(dir)
  }
  ""
}

///|
pub fn fragments(raw : String) -> Array[String] {
  raw
  .replace_all(old="\\", new="/")
  .split("|")
  .map(s => s.trim().to_owned().to_lower())
  .filter(s => s != "")
  .to_array()
}

///|
/// 只有 Git 双列状态均为问号才是尚未加入索引的新文件。@author liy
pub fn is_untracked(file : Change) -> Bool {
  file.x == "?" && file.y == "?"
}

///|
pub fn group_work(
  files : Array[Change],
  include_rules : String,
  exclude : String,
) -> WorkGroups {
  let groups : WorkGroups = {
    changes: [],
    candidates: [],
    generated: [],
    reasons: {},
  }
  let unknown = []
  for f in files {
    // 暂存删除后同名文件又出现的 D? 状态也必须保留在主列表。
    if is_untracked(f) {
      unknown.push(f)
    } else {
      groups.changes.push(f)
    }
  }
  let roots = generated_roots(unknown)
  let keep = fragments(include_rules)
  let skip = fragments(exclude)
  for f in unknown {
    let path = f.path.to_lower()
    let reason = if keep.any(s => path.contains(s)) {
      ""
    } else if skip.any(s => path.contains(s)) {
      "项目自定义规则"
    } else {
      local_artifact(path, roots)
    }
    if reason == "" {
      groups.candidates.push(f)
      groups.changes.push(f)
    } else {
      groups.generated.push(f)
      groups.reasons[f.path] = reason
    }
  }
  groups
}
