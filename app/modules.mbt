///|
/// 虚拟模块只改变审阅顺序。选择、暂存和历史始终使用原始 Git 路径。@author liy
struct Rule {
  label : String
  words : Array[String]
}

///|
fn parse_rules(raw : String) -> Array[Rule] {
  let rules = []
  for line in raw.split("\n") {
    if line.split_once("=") is Some((a, b)) {
      let label = a.trim().to_owned()
      let words = b
        .split("|")
        .map(s => s.trim().to_owned().to_lower())
        .filter(s => s != "")
        .to_array()
      if label != "" && !words.is_empty() {
        rules.push({ label, words, })
      }
    }
  }
  rules
}

///|
fn module_name(path : String, rules : Array[Rule]) -> String {
  let lower = path.to_lower()
  for rule in rules {
    if rule.words.any(word => lower.contains(word)) {
      return rule.label
    }
  }
  "未分类文件"
}

///|
fn module_groups(files : Array[Change]) -> Map[String, Array[Change]] {
  let groups : Map[String, Array[Change]] = Map([])
  for rule in review.rules {
    groups[rule.label] = []
  }
  for file in files {
    let key = module_name(file.path, review.rules)
    groups.get_or_init(key, () => []).push(file)
  }
  groups
}

///|
fn render_modules(out : StringBuilder, files : Array[Change]) -> Unit {
  for label, items in module_groups(files) {
    if items.is_empty() {
      continue
    }
    let n = items.filter(f => app.seen.contains(f.path)).length()
    let folded = app.folded.contains(":" + label) && app.search == ""
    let glyph = if folded { "right" } else { "down" }
    out.write_string(
      "<div class='row directory module-title' style='--level:0'><button class='space' \{action("fold",":"+label)} aria-expanded='\{!folded}' aria-label='折叠模块 \{h(label)}'>\{icon(glyph)}</button><button class='file-name' \{action("module-read",label)}>\{icon("tree")}<span class='truncate'>\{h(label)}</span><small>\{n}/\{items.length()}</small></button></div>",
    )
    if !folded {
      for file in items {
        file_row(out, file, 0)
      }
    }
  }
}

///|
fn modules_dialog() -> Unit {
  let rules = load("rules:" + app.repo.root)
  let sample = "订单管理 = views/orders/ | OrderService | OrderMapper | /order.\n用户管理 = views/users/ | UserController\n数据库脚本 = .sql"
  let html = "<p>每行一个模块，等号右侧填写路径或文件名片段，用 | 分隔。不区分大小写，优先匹配靠前的规则。未命中项归入未分类文件。</p><textarea id='module-rules' spellcheck='false' maxlength='10000' placeholder='\{h(sample)}'>\{h(rules)}</textarea><p class='subtle'>仅保存在当前项目的本地偏好中。点击模块名可连续阅读，不会移动文件。</p>"
  modal(
    "modules",
    "业务模块视图",
    html,
    footer=button("module-tree", "tree", "真实目录", "", cls="outlined") +
      button("module-save", "", "保存并使用", "", cls="primary"),
  )
}

///|
fn use_modules(enabled : Bool) -> Unit {
  if enabled {
    let raw = value("module-rules")
    let list = parse_rules(raw)
    if list.is_empty() ||
      list.length() != raw.split("\n").filter(s => !s.trim().is_empty()).count() {
      report(
        "请按“模块名 = 路径片段 | 文件名”的格式填写每一行。",
      )
      return
    }
    review.rules = list
    save("rules:" + app.repo.root, raw)
  }
  review.modules = enabled
  remember_flag("modules:" + app.repo.root, enabled)
  app.flat = false
  app.folded.clear()
  close_dialog()
  choose_visible(app.focus, reveal=true)
}
