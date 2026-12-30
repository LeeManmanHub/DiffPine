///|
/// 按仓库与分支保存个人提交计划。计划不占用真实暂存区，只有最后确认才创建本地提交。@author liy
#derive(ToJson, @json.FromJson)
struct Batch {
  name : String
  items : Array[@gitcore.PlanItem]
  mut draft : String
}

///|
#derive(@json.FromJson)
struct BatchPreview {
  base : String
  target : String
  version : String
  raw : String
}

///|
struct Batches {
  mut list : Array[Batch]
  mut proposal : Array[@gitcore.PlanItem]
  mut selected : Int32
  mut preview : BatchPreview?
}

///|
let tasks : Batches = { list: [], proposal: [], selected: -1, preview: None, }

///|
fn init_batches() -> Unit {
  tasks.list = read_saved(branch_key("batches", app.repo), [])
  tasks.proposal = []
  tasks.selected = -1
  tasks.preview = None
}

///|
fn save_batches() -> Unit {
  save(branch_key("batches", app.repo), Json(tasks.list).stringify())
}

///|
fn batch_names(path : String) -> String {
  tasks.list
  .filter(p => p.items.any(i => i.path == path))
  .map(p => p.name)
  .join("、")
}

///|
fn selected_batch() -> Batch? {
  tasks.list.get(tasks.selected)
}

///|
fn add_to_batch(name : String) -> Unit {
  let label = name.trim().to_owned()
  if label == "" || label.length() > 80 {
    report("请输入 1 至 80 个字符的计划名称")
    return
  }
  let mut dest = -1
  for i, plan in tasks.list {
    if plan.name == label {
      dest = i
    }
    for entry in plan.items {
      for next in tasks.proposal {
        if entry.path != next.path {
          continue
        }
        if (entry.kind != next.kind && plan.name == label) ||
          entry.parts.is_empty() ||
          next.parts.is_empty() ||
          entry.context != next.context ||
          entry.parts.any(k => next.parts.contains(k)) {
          report(
            "与计划「\{plan.name}」中的文件或区块重叠。请先从原计划移除，分块时使用相同的上下文行数。",
          )
          return
        }
      }
    }
  }
  if dest == -1 {
    tasks.list.push({ name: label, items: [], draft: "", })
    dest = tasks.list.length() - 1
  }
  let group = tasks.list[dest]
  for next in tasks.proposal {
    if group.items.filter(f => f.path == next.path).get(0) is Some(found) {
      found.parts.append(next.parts[:])
    } else {
      group.items.push(next)
    }
  }
  tasks.proposal = []
  save_batches()
  close_dialog()
  render_tree()
  render_composer()
  toast("已放入计划「\{label}」，暂存区保持不变")
}

///|
fn plan_assignment(files : Array[Change], block~ : Int32 = -1) -> Unit {
  if read_only() || is_past() || files.is_empty() {
    return
  }
  if !check_list_scope(files.map(f => f.path)) { return }
  let list = []
  for f in files {
    let kind = if block >= 0 { app.kind } else { preview_kind(f) }
    let parts = []
    if block >= 0 {
      guard app.focus == f.path &&
        (kind == "index" || kind == "work") &&
        !(kind == "work" && f.staged() && f.x != "M") &&
        nav.space == "" &&
        app.preview.canHunk &&
        app.preview.blockKeys.get(block) is Some(id) else {
        report(
          "此文件另有暂存内容。请先处理已暂存版本，再分配工作区区块。",
        )
        return
      }
      if app.preview.blockKeys.filter(v => v == id).length() != 1 {
        report(
          "有多个内容相同的区块，请调整上下文或改为按文件分配。",
        )
        return
      }
      parts.push(id)
    }
    let item : @gitcore.PlanItem = {
      path: f.path,
      kind,
      parts,
      context: app.context,
      stamp: version_stamp(f.path, kind),
    }
    list.push(item)
  }
  tasks.proposal = list
  let out = StringBuilder()
  let side = if app.kind == "index" { "暂存区" } else { "工作区" }
  let desc = if block < 0 {
    "共 \{list.length()} 个文件，部分暂存的文件使用暂存版本。"
  } else {
    "仅分配\{side}的第 \{block+1} 个区块。重叠的改动会在预览时拦截。"
  }
  out.write_string(
    "<p>\{desc} 此操作不会暂存或提交文件。</p>\{shelf_paths(files)}<div class='dp-list'>",
  )
  for plan in tasks.list {
    out.write_string(
      button(
        "batch-assign",
        "box",
        plan.name,
        "加入此计划",
        data=plan.name,
        cls="outlined",
      ),
    )
  }
  out.write_string(
    "</div>" +
    input_row(
      "batch-name", "或新建提交计划", "例如 审批流程优化",
    ),
  )
  modal(
    "assign",
    "加入提交计划",
    out.to_string(),
    footer=button("batches", "list", "管理计划", "", cls="outlined") +
      button("batch-add", "plus", "新建并加入", "", cls="primary"),
  )
}

///|
fn batch_dialog() -> Unit {
  tasks.proposal = []
  tasks.preview = None
  let out = StringBuilder()
  out.write_string(
    "<div class='dp-stack'><p>在文件、目录或差异块上右键分配任务。每个计划单独预览和提交，保留其他任务的暂存与工作区内容。</p><div class='dp-list'>",
  )
  for i, plan in tasks.list {
    let n = plan.items.fold(init=0, fn(sum, item) { sum + item.parts.length() })
    let id = i.to_string()
    out.write_string(
      "<button class='dp-item' \{action("batch-open",id)}>\{icon("box")}<span class='truncate'><b>\{h(plan.name)}</b><small>\{plan.items.length()} 个文件 · \{n} 个单独区块</small></span>\{icon("right")}</button>",
    )
  }
  out.write_string(
    "</div>" +
    input_row("batch-name", "新建计划", "例如 接口调整") +
    "</div>",
  )
  modal(
    "batches",
    "提交计划 · " + app.repo.branch,
    out.to_string(),
    footer=button(
        "batch-selected",
        "check",
        "分配已勾选文件",
        "",
        cls="outlined",
        off=selected_files().is_empty() || read_only(),
      ) +
      button("batch-add", "plus", "新建计划", "", cls="primary"),
  )
}

///|
fn batch_detail(i : Int32) -> Unit {
  guard tasks.list.get(i) is Some(group) else { return }
  tasks.selected = i
  let out = StringBuilder()
  out.write_string("<div class='dp-stack'><div class='dp-list'>")
  for entry in group.items {
    let side = if entry.kind == "index" { "暂存" } else { "工作区" }
    let range = if entry.parts.is_empty() {
      "整份"
    } else {
      "\{entry.parts.length()} 个区块"
    }
    let changed = entry.stamp != version_stamp(entry.path, entry.kind)
    let title = if !list_allows(entry.path) {
      " · 属于「" + h(list_label(assigned_list(entry.path))) + "」，不在当前列表"
    } else if changed { " · 内容有变化，需复核" } else { "" }
    out.write_string(
      "<div class='dp-item dp-actions'>\{file_icon(entry.path)}<span class='truncate' title='\{h(entry.path)}'><b>\{h(entry.path)}</b><small>\{side} · \{range}\{title}</small></span>\{button("batch-remove","minus","","移出计划",data=entry.path)}</div>",
    )
  }
  if group.items.is_empty() {
    out.write_string(
      "<p class='dp-sub'>计划为空。回到工作区，右键文件或区块加入此计划。</p>",
    )
  }
  out.write_string(
    "</div><div class='dp-actions'><b>提交说明</b><span class='end'></span>\{button("batch-template","doc","用模板填写","",cls="outlined",off=group.items.is_empty())}</div><textarea id='batch-message' maxlength='24000' placeholder='填写本计划的提交说明'>\{h(group.draft)}</textarea></div>",
  )
  modal(
    "batch-detail",
    group.name,
    out.to_string(),
    footer=button("batches", "undo", "返回计划", "", cls="outlined") +
      button(
        "batch-delete",
        "minus",
        "删除计划",
        "仅移除本机计划",
        cls="outlined",
      ) +
      button(
        "batch-preview",
        "split",
        "核对实际差异",
        "",
        cls="primary",
        off=group.items.is_empty() || read_only(),
      ),
  )
}

///|
fn batch_payload(group : Batch, version : String) -> Json {
  {
    "kind": "plan",
    "paths": Json(group.items.map(f => f.path)),
    "message": Json(group.draft),
    "query": Json(Json(group.items).stringify()),
    "version": Json(version),
  }
}

///|
fn preview_batch() -> Unit {
  guard selected_batch() is Some(group) else { return }
  group.draft = value("batch-message")
  save_batches()
  if !check_list_scope(group.items.map(i => i.path)) { return }
  repo_wait("提交计划", "正在用独立索引重算本次实际差异…")
  request(
    "planPreview",
    batch_payload(group, ""),
    fn(data : BatchPreview) {
      busy(false)
      tasks.preview = Some(data)
      let files = parse_changes(data.raw)
      let caption = "<div class='commit-caption'><strong class='truncate'>\{h(group.name)}</strong><small>实际提交内容 · \{files.length()} 条路径</small></div>"
      let footer = button(
          "batch-back",
          "undo",
          "返回编辑",
          "",
          cls="outlined",
        ) +
        button("batch-confirm", "commit", "提交清单", "", cls="primary")
      review_versions(data.base, data.target, files, caption, footer)
    },
    fail=repo_problem,
  )
}

///|
fn confirm_batch() -> Unit {
  guard selected_batch() is Some(group) && tasks.preview is Some(p) else {
    return
  }
  if group.draft.trim().is_empty() {
    batch_detail(tasks.selected)
    report("请填写本计划的提交说明")
    return
  }
  let names = group.items.map(i => i.path)
  if !check_list_scope(names) { return }
  let files = parse_changes(p.raw)
  let pending = staged_files().filter(f => !names.contains(f.path))
  let body = commit_notes(names) +
    "<pre class='target'>\{h(group.draft)}</pre><p>只提交计划预览中的内容，另有 \{pending.length()} 个范围外的暂存文件保持不变。提交成功后移除此计划。</p>" +
    shelf_paths(files)
  confirm(
    "提交计划「\{group.name}」？",
    body,
    "提交到本地",
    fn() {
      if !check_list_scope(names) { return }
      busy(true)
      request(
        "commit",
        batch_payload(group, p.version),
        fn(data : WriteResult) {
          busy(false)
          tasks.list.retain(item => item.name != group.name)
          save_batches()
          tasks.preview = None
          accept(data.snapshot, "batch-commit")
          toast(data.notice)
        },
        fail=repo_problem,
      )
    },
    danger=false,
  )
}

///|
fn batch_event(key : String, data : String) -> Unit {
  match key {
    "project-rules" => project_rules()
    "rules-save" => save_project_rules()
    "template" => template_message()
    "batches" => batch_dialog()
    "batch-folder" => plan_assignment(menu_folder(data))
    "batch-file" =>
      plan_assignment(app.files.filter(f => f.path == data && !f.conflict()))
    "batch-block" =>
      if active_file() is Some(f) {
        plan_assignment([f], block=number(data))
      }
    "batch-selected" => plan_assignment(selected_files())
    "batch-assign" => add_to_batch(data)
    "batch-add" => add_to_batch(value("batch-name"))
    "batch-open" => batch_detail(number(data))
    "batch-back" => batch_detail(tasks.selected)
    "batch-message" =>
      if selected_batch() is Some(group) {
        group.draft = data
        save_batches()
      }
    "batch-template" =>
      if selected_batch() is Some(group) {
        let text = make_message(group.items.map(f => f.path), group.name)
        if text.length() > 24000 {
          report("模板生成的内容过长")
          return
        }
        let insert = fn() {
          group.draft = text
          save_batches()
          batch_detail(tasks.selected)
        }
        if group.draft != "" && group.draft != text {
          confirm(
            "使用模板替换计划说明？",
            "<pre>" + h(text) + "</pre>",
            "替换",
            insert,
            danger=false,
          )
        } else {
          insert()
        }
      }
    "batch-remove" =>
      if selected_batch() is Some(group) {
        group.items.retain(f => f.path != data)
        save_batches()
        batch_detail(tasks.selected)
        render_tree()
      }
    "batch-delete" =>
      if selected_batch() is Some(group) {
        confirm(
          "删除计划「\{group.name}」？",
          "<p>仅移除本机计划和其中的草稿，Git 与磁盘内容不变。</p>",
          "删除计划",
          fn() {
            tasks.list.retain(item => item.name != group.name)
            save_batches()
            render_tree()
            render_composer()
            batch_dialog()
          },
        )
      }
    "batch-preview" => preview_batch()
    "batch-confirm" => confirm_batch()
    _ => project_event(key, data)
  }
}
