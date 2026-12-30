///|
/// 提交提醒仅依据本机规则和实际 Git 变更，不自动勾选、不执行脚本。@author liy
struct PairRule {
  when : Array[String]
  related : Array[String]
  exclude : Bool
  label : String
}

///|
fn parse_pair_rules(raw : String) -> Array[PairRule]? {
  let rules = []
  for line in raw.split("\n") {
    let text = line.trim().to_owned()
    if text == "" || text.has_prefix("#") {
      continue
    }
    guard text.split_once("=>") is Some((a, b)) && !b.contains("=>") else {
      return None
    }
    let src = fragments(a.to_owned())
    let right = b.trim().to_owned()
    let exclude = right.has_prefix("!")
    let dst = fragments(if exclude { right[1:].to_owned() } else { right })
    if src.is_empty() || dst.is_empty() {
      return None
    }
    rules.push({ when: src, related: dst, exclude, label: text, })
  }
  Some(rules)
}

///|
/// 去掉常见的职责后缀，避免将只有 Service 等通用名称的文件关联到一起。
fn java_family(path : String) -> String {
  let name = filename(path).to_lower()
  for
    suffix in [
      "serviceimpl.java", "service.java", "controller.java", "mapper.xml", "mapper.java",
      "repository.java", "dao.java", "dao.xml",
    ] {
    if name.has_suffix(suffix) && name.length() > suffix.length() {
      return name[:name.length() - suffix.length()].to_owned()
    }
  }
  ""
}

///|
fn paired_files(
  files : Array[Change],
  chosen : Array[String],
  rules : Array[PairRule],
  family : Bool,
) -> Array[(String, String)] {
  let selected : Map[String, Bool] = Map([])
  let families : Map[String, Bool] = Map([])
  let names = chosen.map(s => s.to_lower())
  for path in chosen {
    selected[path] = true
    let group = java_family(path)
    if group != "" {
      families[group] = true
    }
  }
  let active_rules = rules.filter(rule => {
    rule.when.any(word => names.any(p => p.contains(word)))
  })
  let hits : Array[(String, String)] = []
  for f in files {
    let included = selected.contains(f.path)
    let name = f.path.to_lower()
    let mut reason = ""
    if !included && family && families.contains(java_family(f.path)) {
      reason = "同名 Java 或 Mapper 改动未包含"
    }
    for rule in active_rules {
      if included == rule.exclude &&
        rule.related.any(word => name.contains(word)) {
        reason = (if included {
            "请核对夹带"
          } else {
            "关联改动未包含"
          }) +
          " · " +
          rule.label
        break
      }
    }
    if reason != "" {
      hits.push((f.path, reason))
    }
  }
  hits
}

///|
fn commit_notes(paths : Array[String]) -> String {
  let id = if app.repo.author == "" {
    "未读取到 Git 身份，请检查 user.name 和 user.email"
  } else {
    app.repo.author
  }
  let out = StringBuilder()
  out.write_string(
    "<div class='dp-box dp-author'><b>\{h(app.repo.name)} · \{h(app.repo.branch)}</b><small>\{h(app.repo.root)}</small><small>作者　\{h(id)}</small></div>",
  )
  let rules = parse_pair_rules(load("pairs:" + app.repo.root)).unwrap_or([])
  let auto = load("pair-java:" + app.repo.root) != "0"
  let items = paired_files(list_members(lists.current), paths, rules, auto)
  if !items.is_empty() {
    out.write_string(
      "<div class='dp-warning'><b>提交范围提醒 · \{items.length()}</b><p>仅供核对，未改变选择。</p><div class='dp-list'>",
    )
    for item in items {
      out.write_string(
        "<div><code>\{h(item.0)}</code><small>\{h(item.1)}</small></div>",
      )
    }
    out.write_string("</div></div>")
  }
  out.to_string()
}

///|
fn project_rules() -> Unit {
  let root = app.repo.root
  let sample = "views/orders/ => OrderService | OrderMapper\nviews/ => !docs/sql/"
  let content = "<div class='dp-stack'><div class='dp-options'><label><input type='checkbox' id='pair-java'\{if load("pair-java:"+root)!="0" {" checked"} else {""}}>提醒同名 Controller、Service、Mapper 和 DAO 的遗漏</label></div>" +
    "<label>关联路径规则<textarea id='pair-lines' maxlength='10000' spellcheck='false' placeholder='\{h(sample)}'>\{h(load("pairs:"+root))}</textarea></label>" +
    "<div class='dp-sub'>每行写「触发路径 =&gt; 关联路径」。可用 | 分隔多个路径片段，不区分大小写。前面加 ! 提醒误选。例如 <code>views/ =&gt; !docs/sql/</code>。仅检查有改动的文件，不读取其他仓库。</div>" +
    "<label>提交说明模板<textarea id='message-pattern' maxlength='12000' spellcheck='false' placeholder='feat({模块}): {任务}'>\{h(load("template:"+root))}</textarea></label>" +
    "<p class='dp-sub'>可用 {分支}、{模块}、{任务}、{数量}、{文件}、{路径}。按实际选择填入并可继续编辑，留空使用简短的默认说明。所有设置只保存在本机当前仓库。</p></div>"
  modal(
    "project-rules",
    "提交规则与模板",
    content,
    footer=button("dismiss", "", "取消", "", cls="outlined") +
      button("rules-save", "check", "保存设置", "", cls="primary"),
  )
}

///|
fn save_project_rules() -> Unit {
  let rules = value("pair-lines")
  if parse_pair_rules(rules) is None {
    report(
      "请检查规则，每行需填写有效的触发路径 => 关联路径",
    )
    return
  }
  let root = app.repo.root
  save("pairs:" + root, rules)
  remember_flag("pair-java:" + root, checked("pair-java"))
  save("template:" + root, value("message-pattern"))
  close_dialog()
  toast("已保存当前项目的提交规则与模板")
}

///|
fn format_template(
  template : String,
  paths : Array[String],
  branch : String,
  task : String,
  rules : Array[Rule],
) -> String {
  let modules : Array[String] = []
  for path in paths {
    let group = module_name(path, rules)
    let name = if group == "未分类文件" {
      if path.contains("/") {
        path.split("/").to_array()[0].to_owned()
      } else {
        "项目"
      }
    } else {
      group
    }
    if !modules.contains(name) {
      modules.push(name)
    }
  }
  let label = if task != "" {
    task
  } else if paths.length() == 1 {
    "更新 " + filename(paths[0])
  } else {
    "更新 \{paths.length()} 个文件"
  }
  let pattern = if template.trim().is_empty() { "{任务}" } else { template }
  // 只解析模板自身的占位符，避免把文件名里的大括号再次展开。
  let out = StringBuilder()
  for i, segment in pattern.split("{").to_array() {
    if i == 0 {
      out.write_string(segment.to_owned())
      continue
    }
    guard segment.split_once("}") is Some((key, tail)) else {
      out.write_string("{" + segment.to_owned())
      continue
    }
    let v = match key {
      "分支" => branch
      "任务" => label
      "模块" => modules.join("、")
      "数量" => paths.length().to_string()
      "文件" => paths.map(filename).join("、")
      "路径" => paths.join("\n")
      _ => "{" + key.to_owned() + "}"
    }
    out.write_string(v + tail.to_owned())
  }
  out.to_string()
}

///|
fn make_message(paths : Array[String], name : String) -> String {
  format_template(
    load("template:" + app.repo.root),
    paths,
    app.repo.branch,
    name,
    review.rules,
  )
}

///|
fn template_message() -> Unit {
  let paths = selected_files().map(f => f.path)
  if paths.is_empty() {
    report("先勾选本次要提交的文件")
    return
  }
  let message = make_message(paths, "")
  if message.length() > 24000 {
    report("生成的说明过长，请精简模板或缩小提交范围。")
    return
  }
  let insert = fn() {
    app.draft = message
    save(branch_key("draft", app.repo), message)
    render_composer()
    effect("focus", "message")
  }
  if app.draft != "" && app.draft != message {
    confirm(
      "使用模板替换当前说明？",
      "<pre>\{h(message)}</pre>",
      "替换说明",
      insert,
      danger=false,
    )
  } else {
    insert()
  }
}
