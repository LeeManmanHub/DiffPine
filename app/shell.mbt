///|
/// 仓库入口与提交区。@author liy
fn recent_html() -> String {
  let out = StringBuilder()
  if app.recent.is_empty() {
    out.write_string(
      "<div class='subtle'>打开过的项目会显示在这里。</div>",
    )
  }
  for path in app.recent {
    let name = filename(path.replace_all(old="\\", new="/"))
    out.write_string(
      "<div class='recent'><button \{action("repository",path)} title='\{h(path)}'><span class='repo-folder'>\{icon("folder")}</span><span class='truncate'><b>\{h(name)}</b><small>\{h(path)}</small></span></button>",
    )
    out.write_string(
      button(
        "forget",
        "close",
        "",
        "从最近列表移除",
        data=path,
        cls="forget",
      ),
    )
    out.write_string("</div>")
  }
  out.to_string()
}

///|
fn open_form(welcome~ : Bool = false) -> String {
  let id = if welcome { "welcome-path" } else { "path" }
  "<div class='line path-input'><input type='text' id='\{id}' placeholder='粘贴本地项目路径' spellcheck='false' autocomplete='off'>\{button("by-path","arrow","打开","打开输入的本地路径",cls="outlined")}</div>"
}

///|
fn render_welcome() -> Unit {
  let out = StringBuilder()
  out.write_string(
    "<section class='welcome'><div class='intro'><div class='mark'><img width='64' height='64' alt='' src='./diffpine.svg'></div><h1>打开本地 Git 仓库</h1>",
  )
  out.write_string(
    "<p>按目录审阅改动，勾选要提交的文件。<br>未提交的改动和历史版本都可以在这里查看。</p>",
  )
  out.write_string(
    button(
      "pick",
      "open",
      "选择项目文件夹",
      "选择项目文件夹",
      cls="primary broad",
    ),
  )
  out.write_string(
    button("clone", "cloud", "克隆仓库", "", cls="outlined broad"),
  )
  out.write_string(
    button(
      "projects",
      "projects",
      "多仓库工作台",
      "",
      cls="outlined broad",
    ),
  )
  out.write_string(open_form(welcome=true))
  out.write_string(
    "</div><div class='recents'><h3>最近打开</h3><div class='scroll'>\{recent_html()}</div></div></section>",
  )
  put("welcome", out.to_string())
}

///|
fn render_composer() -> Unit {
  if is_past() {
    put("composer", "")
    return
  }
  if merging() {
    put("composer", merge_composer())
    return
  }
  if list_tree.picking {
    put("composer","<div class='cl-hold'>\{icon("folder")}<div><b>批量移动</b><p>勾选文件或目录，点「移入」选择列表，也可直接拖到列表标题。取消会保留原提交勾选。</p></div></div>")
    return
  }
  if in_hold() {
    put("composer","<div class='cl-hold'>\{icon("archive")}<div><b>暂不提交</b><p>这些文件不会被工作区全选或提交。右键移回默认变更后可重新勾选。</p></div></div>")
    return
  }
  let count = selected_files().length()
  let title = if count == 0 { "提交" } else { "提交 \{count} 个文件" }
  let hint = if app.repo.head == "" { "首次提交" } else { "本地提交" }
  let preview = if is_index() {
    "<span class='cl-selected'>已勾选 \{count} 个</span>"
  } else {
    button("tab","split","预览勾选 \{count}","只看本次提交的文件和差异",data="index",cls="cl-preview",off=count==0)
  }
  let out = StringBuilder()
  out.write_string(
    "<div class='composer-head'><b>\{hint}</b><div class='tools'>\{button("batches","box",if tasks.list.is_empty() {"计划"} else {"计划 \{tasks.list.length()}"},"多任务提交计划",cls="dp-plans")}\{button("template","doc","","用模板填写提交说明")}\{button("project-rules","settings","","提交规则与模板")}</div>\{preview}</div>",
  )
  out.write_string(
    "<div id='range-warning'>\{range_hint()}</div><textarea spellcheck='false' id='message' placeholder='填写提交说明…' maxlength='24000'>\{h(app.draft)}</textarea>",
  )
  out.write_string(
    "<div class='commit-pair'><button type='button' class='btn primary commit' data-action='commit'\{disabled(count == 0 || read_only())}>\{icon("commit")}<span>\{title}</span></button>\{button("commit-push","push","提交并推送","提交并推送",cls="outlined",off=count==0 || read_only())}</div>",
  )
  put("composer", out.to_string())
}

///|
/// 进度按当前标签页全部文件统计，搜索不会缩小实际提交范围。
fn render_footer() -> Unit {
  let total = scope_files().length()
  let seen = app.seen.length()
  let note = if merging() {
    merge_status()
  } else if app.repo.state != "" {
    app.repo.state + " · 仅查看"
  } else if read_only() {
    "请先处理冲突"
  } else {
    "本地仓库"
  }
  let head = if app.repo.head == "" {
    "尚未提交"
  } else {
    short_id(app.repo.head)
  }
  let out = StringBuilder()
  out.write_string(
    "<div class='statusline'><span class='led\{active(read_only())}'></span>\{h(note)}<span class='sep'></span><button data-action='copy-head' title='复制 HEAD 提交编号'>\{icon("commit")}\{head}</button><span class='track'>\{h(tracking_label(app.repo.tracking))}</span></div>",
  )
  // 进度与水面共用当前审阅范围，保留水面节点，避免切换文件时重启动画。
  let percent = if total > 0 { (seen * 100 / total).min(100) } else { 0 }
  effect("tide", percent.to_string())
  put("review-count", "\{seen} / \{total}")
  out.write_string(
    button(
      "next-unseen",
      "arrow",
      "下个未审",
      "下一个未审阅的文件  \{shortcut("next-unseen")}",
      off=seen >= total,
    ),
  )
  put("footer", out.to_string())
}
