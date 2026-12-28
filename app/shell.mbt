///|
/// 主导航、仓库入口以及提交区。@author liy
fn tab_button(
  name : String,
  glyph : String,
  title : String,
  count : Int32,
) -> String {
  let amount = if count < 0 { "" } else { "<span class='qty'>\{count}</span>" }
  "<button class='tab\{active(app.tab == name)}' \{action("tab",name)}>\{icon(glyph)}\{title}\{amount}</button>"
}

///|
/// 显示最近一次获取的上游差异。真正的同步范围由预览重新核对。
fn sync_tool(key : String, label : String, direction : String) -> String {
  let n = tracking_count(app.repo.tracking, direction)
  let count = if n > 0 { "<em>\{n}</em>" } else { "" }
  let tip = if read_only() {
    "当前仓库处于只读状态"
  } else {
    label + " · " + tracking_label(app.repo.tracking) + "（本地记录）"
  }
  "<button class='btn sync-button' data-action='\{key}' title='\{h(tip)}'\{disabled(read_only())}>\{icon(key)}<span>\{label}</span>\{count}</button>"
}

///|
fn render_header() -> Unit {
  let out = StringBuilder()
  out.write_string(logo())
  if app.repo.root != "" {
    out.write_string(
      "<div class='repo-tools'><button class='repo' data-action='open' title='\{h(app.repo.root)}'>\{icon("folder")}<b>\{h(app.repo.name)}</b>\{icon("down")}</button>",
    )
    out.write_string(
      "<button class='branch' data-action='branches' title='切换分支  \{shortcut("branches")}  ·  \{h(app.repo.branch)}'>\{icon("branch")}<span>\{h(app.repo.branch)}</span>\{icon("down")}</button></div><nav>",
    )
    out.write_string(
      tab_button("work", "tree", "工作区", work.groups.changes.length()),
    )
    out.write_string(
      tab_button("index", "box", "提交预览", selected_files().length()),
    )
    out.write_string(tab_button("history", "history", "提交历史", -1))
    out.write_string("</nav>")
  }
  out.write_string("<div class='tools end'>")
  if app.repo.root != "" {
    out.write_string("<div class='sync-tools'>")
    if merging() {
      out.write_string(
        button(
          "conflicts",
          "merge",
          merge_status(),
          "查看冲突文件和完成进度",
          cls="active",
        ),
      )
    } else {
      out.write_string(sync_tool("pull", "拉取", "behind"))
      out.write_string(sync_tool("push", "推送", "ahead"))
    }
    out.write_string("</div>")
  }
  out.write_string(
    button("open", "open", "", "打开仓库  \{shortcut("open")}"),
  )
  if app.repo.root != "" {
    out.write_string(
      button("refresh", "refresh", "", "刷新仓库  \{shortcut("refresh")}"),
    )
    out.write_string(
      button("shelves", "box", "", "临时保存与恢复  Stash"),
    )
    out.write_string(button("records", "recover", "", "恢复记录"))
  }
  out.write_string(
    button("settings", "settings", "", "显示设置与快捷键"),
  )
  out.write_string("</div>")
  put("header", out.to_string())
}

///|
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
  let count = selected_files().length()
  let title = if count == 0 { "提交" } else { "提交 \{count} 个文件" }
  let hint = if app.repo.head == "" { "首次提交" } else { "本地提交" }
  let out = StringBuilder()
  out.write_string(
    "<div class='composer-head'><b>\{hint}</b><button class='link' \{action("tab","index")}>已勾选 \{count} 个\{icon("right")}</button></div>",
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
  out.write_string(
    "<div class='review-progress'><span>已审阅 \{seen} / \{total}</span><progress value='\{seen}' max='\{if total == 0 { 1 } else { total }}'></progress>",
  )
  out.write_string(
    button(
      "next-unseen",
      "arrow",
      "下个未审",
      "下一个未审阅的文件  \{shortcut("next-unseen")}",
      off=seen >= total,
    ),
  )
  out.write_string("</div>")
  put("footer", out.to_string())
}
