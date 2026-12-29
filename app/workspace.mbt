///|
/// 本地临时保存的预览、恢复和记录保留规则。@author liy
#derive(@json.FromJson)
struct ShelfItem {
  label : String
  oid : String
}

///|
#derive(@json.FromJson)
struct ShelfPreview {
  raw : String
  staged : String
}

///|
#derive(@json.FromJson)
struct ShelfList {
  items : Array[ShelfItem]
}

///|
extern "js" fn checked(id : String) -> Bool =
  #| id => !!document.getElementById(id)?.checked

///|
fn input_row(
  id : String,
  label : String,
  hint : String,
  initial~ : String = "",
) -> String {
  "<label class='v5-field'>\{h(label)}<input type='text' id='\{id}' autocomplete='off' spellcheck='false' placeholder='\{h(hint)}' value='\{h(initial)}'></label>"
}

///|
fn show_shelves() -> Unit {
  repo_wait("临时保存", "正在读取当前仓库的记录…")
  request(
    "shelves",
    {},
    fn(list : ShelfList) {
      busy(false)
      let rows = StringBuilder()
      let untracked = app.files.filter(f => f.y == "?").length()
      let tracked = app.files.length() - untracked
      rows.write_string(
        "<p class='subtle'>\{h(app.repo.branch)} · \{tracked} 个已跟踪改动，\{untracked} 个未跟踪文件。临时保存会收起所选改动，保留忽略文件。</p>",
      )
      if !app.files.is_empty() && app.repo.head != "" && !read_only() {
        rows.write_string(
          input_row(
            "shelf-message", "临时保存说明", "可选，例如切换分支前的工作",
          ),
        )
        rows.write_string(
          "<div class='dp-options'><label><input type='checkbox' id='shelf-selected'\{disabled(selected_files().is_empty())}>仅收起已勾选文件（\{selected_files().length()}）</label></div><div class='v5-row'><label><input type='checkbox' id='shelf-new'\{disabled(untracked==0)}> 同时收起未跟踪文件</label>\{button("shelf-save","box","临时保存","",cls="primary")}</div>",
        )
      } else if app.repo.head == "" {
        rows.write_string("<p>首次提交后可以临时保存。</p>")
      }
      rows.write_string("<h3>本仓库的记录 · \{list.items.length()}</h3>")
      if list.items.is_empty() {
        rows.write_string(
          "<p class='subtle'>暂无记录。保存后可在这里预览和恢复。</p>",
        )
      }
      for item in list.items {
        rows.write_string(
          "<button class='v5-item' \{action("shelf-inspect",item.oid)}><code>\{short_id(item.oid)}</code><span>\{h(item.label)}</span>\{icon("right")}</button>",
        )
      }
      modal(
        "shelves",
        "临时保存",
        rows.to_string(),
        footer=button("dismiss", "", "完成", "", cls="outlined"),
      )
    },
    fail=repo_problem,
  )
}

///|
fn shelf_paths(files : Array[Change]) -> String {
  let out = StringBuilder()
  for f in files {
    let status = if f.x == " " || f.x == "" { f.y } else { f.x }
    out.write_string("<div>\{badge(status)}<span>\{h(f.path)}</span></div>")
  }
  "<div class='commit-list'>\{out.to_string()}</div>"
}

///|
fn save_shelf() -> Unit {
  let include_new = checked("shelf-new")
  let scoped = checked("shelf-selected")
  let files = (if scoped { selected_files() } else { app.files }).filter(f => {
    include_new || f.y != "?"
  })
  if files.is_empty() {
    report("没有已跟踪改动，请勾选同时收起未跟踪文件。")
    return
  }
  let msg = value("shelf-message")
  confirm(
    "将 \{files.length()} 个改动临时保存？",
    "<p>包含暂存和未暂存的修改。收起后，以下路径将回到提交时的状态。</p>" +
    shelf_paths(files),
    "确认保存",
    fn() {
      repo_write(
        "shelfSave",
        {
          "track": Json(include_new),
          "message": Json(msg),
          "kind": Json(if scoped { "selected" } else { "all" }),
          "paths": Json(files.map(f => f.path)),
        },
        "临时保存",
        "正在保存并收起改动…",
      )
    },
    danger=false,
  )
}

///|
fn inspect_shelf(id : String) -> Unit {
  repo_wait("恢复记录", "正在核对文件范围…")
  request(
    "shelfFiles",
    { "oid": Json(id) },
    fn(result : ShelfPreview) {
      busy(false)
      let files = parse_changes(result.raw)
      let staged = parse_changes(result.staged)
      let blocked = read_only()
      let note = if blocked {
        "正在执行其他操作，请先完成当前操作。"
      } else if !app.files.is_empty() {
        "工作区另有修改，仅允许起始提交相同且路径互不重叠的恢复。保留原记录。"
      } else {
        "只应用到当前分支，保留原记录。若应用产生冲突，请先解决冲突。"
      }
      let body = "<p>恢复到 <b>\{h(app.repo.branch)}</b> · 工作区 \{files.length()} 个文件</p>\{shelf_paths(files)}<p class='subtle'>\{note}</p>" +
        (if staged.is_empty() {
          ""
        } else {
          "<label><input type='checkbox' id='restore-index'> 同时恢复原暂存状态 · \{staged.length()} 个文件</label>\{shelf_paths(staged)}"
        })
      modal(
        "shelf-detail",
        "临时保存 · " + short_id(id),
        body,
        footer=button("shelves", "", "返回列表", "", cls="outlined") +
          button(
            "shelf-apply",
            "recover",
            "恢复到当前分支",
            "",
            data=id,
            off=blocked,
            cls="primary",
          ),
      )
    },
    fail=repo_problem,
  )
}

///|
fn clone_form() -> Unit {
  let fields = input_row(
      "clone-url", "仓库地址", "HTTPS、SSH 或本地仓库绝对路径",
    ) +
    input_row("clone-parent", "保存到", "选择已有的父目录") +
    button("clone-pick", "open", "选择目录", "", cls="outlined") +
    input_row("clone-name", "新文件夹名称", "例如 my-project")
  modal(
    "clone",
    "克隆仓库",
    fields +
    "<p class='subtle'>使用本机凭据。请只克隆可信仓库，不要在地址里输入令牌或密码。</p>",
    footer=button("dismiss", "", "取消", "", cls="outlined") +
      button("clone-start", "cloud", "克隆并打开", "", cls="primary"),
  )
}

///|
extern "js" fn set_input(id : String, path : String) -> Unit =
  #| (id,path)=>{const input=document.getElementById(id);if(input){input.value=path;}}

///|
fn clone_start() -> Unit {
  let source = value("clone-url").trim().to_owned()
  let parent = value("clone-parent").trim().trim_end(chars="/\\").to_owned()
  let name = value("clone-name").trim().to_owned()
  if source == "" ||
    parent == "" ||
    name == "" ||
    name.contains("/") ||
    name.contains("\\") ||
    name.contains(":") ||
    name.has_suffix(".") {
    report(
      "请填写地址、父目录和不含路径符号的新文件夹名。",
    )
    return
  }
  let path = parent + "\\" + name
  busy(true)
  effect("toast", "正在克隆到 " + path)
  request(
    "clone",
    { "path": Json(path), "source": Json(source) },
    fn(result : Location) {
      busy(false)
      open_repo(result.path)
    },
    fail=fn(msg) {
      busy(false)
      report(msg)
    },
  )
}

///|
fn remote_panel() -> Unit {
  let out = StringBuilder()
  for item in refs.list.remotes {
    out.write_string(
      "<div class='v5-remote'><b>\{h(item.name)}</b><p>拉取　\{h(item.fetch)}<br>推送　\{h(item.push)}</p><div class='tools'>",
    )
    for
      pair in [
        ("fetch", "修改地址"),
        ("push", "单设推送地址"),
        ("rename", "重命名"),
        ("remove", "移除"),
      ] {
      out.write_string(
        button(
          "remote-" + pair.0,
          "",
          pair.1,
          "",
          data=item.name,
          cls=if pair.0 == "remove" { "danger-text" } else { "outlined" },
        ),
      )
    }
    out.write_string("</div></div>")
  }
  out.write_string("<h3>添加远端</h3>")
  out.write_string(
    input_row(
      "add-name",
      "远端名",
      "origin",
      initial=if refs.list.remotes.is_empty() { "origin" } else { "" },
    ),
  )
  out.write_string(
    input_row("add-url", "仓库地址", "HTTPS、SSH 或本地路径"),
  )
  modal(
    "remotes",
    "管理远端 · " + app.repo.name,
    out.to_string(),
    footer=button("branches", "", "返回分支", "", cls="outlined") +
      button("remote-add", "plus", "添加远端", "", cls="primary"),
  )
}

///|
fn remote_edit(kind : String, name : String) -> Unit {
  let mut version = ""
  let mut previous = ""
  if kind != "add" {
    guard refs.list.remotes.filter(r => r.name == name).get(0) is Some(item) else {
      return
    }
    version = item.version
    previous = if kind == "push" { item.push } else { item.fetch }
  }
  let title = match kind {
    "add" => "添加远端"
    "remove" => "移除远端"
    "rename" => "重命名远端"
    "push" => "设置独立推送地址"
    _ => "修改拉取地址"
  }
  let perform = fn(url : String, target : String) {
    repo_wait(title, "正在更新本地 Git 配置…")
    let args : Json = {
      "kind": Json(kind),
      "remote": Json(name),
      "source": Json(url),
      "target": Json(target),
      "version": Json(version),
    }
    request(
      "remoteEdit",
      args,
      fn(result : WriteResult) {
        busy(false)
        close_dialog()
        accept(result.snapshot, "remoteEdit")
        load_refs("remotes")
      },
      fail=repo_problem,
    )
  }
  if kind == "add" {
    let url = value("add-url").trim().to_owned()
    if url == "" || name == "" {
      report("请输入远端名称和地址。")
      return
    }
    perform(url, "")
    return
  }
  let intro = "<p><b>\{h(name)}</b></p><pre class='target'>\{h(previous)}</pre>"
  if kind == "remove" {
    confirm(
      title + " " + name + "？",
      intro +
      "<p>移除本地配置、上游关联与远端跟踪引用，不删除服务器上的分支或仓库。</p>",
      "确认移除",
      fn() { perform("", "") },
    )
    return
  }
  let label = if kind == "rename" { "新名称" } else { "新地址" }
  let note = if kind == "fetch" {
    "未单独配置推送地址时，推送也将改用这个地址。"
  } else {
    "仅更新当前仓库的配置。"
  }
  // 先读取提交时填写的值，再切换进度窗。
  modal(
    "remote-form",
    title,
    intro +
    input_row("new-remote", label, "请输入" + label) +
    "<p class='subtle'>\{note}</p>",
    footer=button("remotes", "", "返回", "", cls="outlined") +
      button("remote-apply", "", "确认修改", "", cls="primary"),
  )
  app.confirm = Some(fn() {
    let input = value("new-remote").trim().to_owned()
    if input == "" {
      report("请填写" + label)
      return
    }
    app.confirm = None
    if kind == "rename" {
      perform("", input)
    } else {
      perform(input, "")
    }
  })
}
