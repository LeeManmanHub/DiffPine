///|
/// 可筛选的分支列表。远端引用来自本地缓存，只有点击获取时才访问远端。@author liy
fn branch_entry(item : BranchInfo, is_local : Bool) -> String {
  let label = if is_local { item.name } else { item.remote + "/" + item.name }
  let state = if item.here {
    "<span class='branch-here'>当前</span>"
  } else if item.occupied {
    "<small>其他工作树</small>"
  } else {
    icon("right")
  }
  let track = if is_local && item.remote != "" && item.target != "" {
    let upstream = item.remote + "/" + item.target
    let delta = tracking_label(upstream + " " + item.delta).trim().to_owned()
    let counts = if item.delta == "" {
      ""
    } else {
      "<small>" + h(delta.replace(old=upstream + " · ", new="")) + "</small>"
    }
    "<em class='branch-upstream' title='\{h(delta)}'><span>\{h(upstream)}</span>\{counts}</em>"
  } else {
    ""
  }
  let key = if is_local { "branch-local" } else { "branch-remote" }
  let off = item.here || item.occupied || read_only()
  let glyph = if is_local { "branch" } else { "cloud" }
  let row = "<button class='branch-entry\{active(item.here)}' \{action(key,item.name)} title='\{h(label)} · \{h(item.subject)}'\{disabled(off)}>\{icon(glyph)}<span class='truncate'><b>\{h(label)}</b><small><code>\{short_id(item.oid)}</code>　\{h(item.subject)}</small></span>\{track}\{state}</button>"
  if !is_local ||
    item.here ||
    read_only() ||
    app.repo.head == "" ||
    app.repo.branch == "分离 HEAD" {
    return row
  }
  let join = button(
    "local-preview",
    "merge",
    "合入",
    "预览将 " + label + " 合入当前分支",
    data=item.name,
    cls="outlined",
  )
  "<div class='branch-choice'>\{row}\{join}</div>"
}

///|
fn branch_items() -> String {
  let is_local = refs.pane == "local"
  let search = refs.query.trim().to_owned().to_lower()
  let rows = if is_local { refs.list.locals } else { refs.list.others }
  let out = StringBuilder()
  let mut n = 0
  for group in [true, false] {
    for item in rows {
      if item.here != group || (!is_local && item.remote != refs.remote) {
        continue
      }
      let text = (item.name +
      " " +
      item.remote +
      "/" +
      item.target +
      " " +
      item.oid).to_lower()
      if !text.contains(search) {
        continue
      }
      out.write_string(branch_entry(item, is_local))
      n += 1
    }
  }
  if n == 0 {
    let prompt = if search != "" {
      "换个分支名或提交编号试试。"
    } else if is_local {
      "创建首次提交后，本地分支会出现在这里。"
    } else {
      "点击“获取分支”更新远端列表。"
    }
    return empty("branch", "没有匹配的分支", prompt)
  }
  out.to_string()
}

///|
fn branch_dialog() -> Unit {
  let is_local = refs.pane == "local"
  let out = StringBuilder()
  out.write_string("<div class='ref-top'><div class='segments'>")
  out.write_string(
    button(
      "branch-pane",
      "branch",
      "本地分支",
      "",
      cls=active(is_local),
      data="local",
    ),
  )
  out.write_string(
    button(
      "branch-pane",
      "cloud",
      "远端分支",
      "",
      cls=active(!is_local),
      data="remote",
    ),
  )
  out.write_string("</div>")
  out.write_string(
    button(
      "branch-new",
      "plus",
      "新建分支",
      "从当前提交创建并切换",
      cls="outlined",
      off=read_only() || app.repo.head == "",
    ),
  )
  out.write_string("</div>")
  if !is_local && refs.list.remotes.is_empty() {
    out.write_string(
      empty(
        "cloud", "尚未配置远端", "这个项目目前只有本地分支。",
      ),
    )
  } else {
    if !is_local {
      out.write_string("<div class='remote-choice'>\{remote_options()}")
      if selected_remote() is Some(r) {
        out.write_string(
          "<small class='truncate' title='\{h(r.fetch)}'>\{h(r.fetch)}</small>",
        )
      }
      out.write_string(
        button(
          "branch-fetch",
          "refresh",
          "获取分支",
          "只更新所选远端的跟踪分支",
          cls="outlined",
          off=read_only(),
        ),
      )
      out.write_string("</div>")
    }
    out.write_string(
      "<div class='finder ref-finder'><label>\{icon("search")}<input id='branch-filter' type='search' placeholder='搜索分支名或提交编号' spellcheck='false' value='\{h(refs.query)}'></label></div>",
    )
    out.write_string(
      "<div class='scroll branch-list' id='branch-list'>\{branch_items()}</div>",
    )
  }
  let note = if read_only() {
    "当前仓库处于只读状态"
  } else if is_local {
    "切换前会检查本地改动"
  } else {
    "列表取自本地缓存，获取后更新"
  }
  modal(
    "branches",
    "切换分支",
    out.to_string(),
    footer="<small>\{note}</small>" +
      button("trees", "tree", "工作树", "", cls="outlined") +
      button("graph", "branch", "分支图", "", cls="outlined") +
      button("remotes", "cloud", "管理远端", "", cls="outlined") +
      button("folder", "folder-open", "", "打开项目目录", cls="outlined"),
  )
}

///|
fn branch_filter(query : String) -> Unit {
  refs.query = query
  put("branch-list", branch_items())
}

///|
fn remote_refresh() -> Unit {
  guard selected_remote() is Some(r) else { return }
  repo_write(
    "fetch",
    { "remote": Json(r.name), "version": Json(r.version) },
    "获取远端分支",
    "正在更新 " + r.name + " 的远端跟踪分支…",
  )
}

///|
fn ref_route(from : String, dest : String) -> String {
  "<div class='sync-route'><span title='\{h(from)}'>\{icon("branch")}<b>\{h(from)}</b></span>\{icon("arrow")}<span title='\{h(dest)}'>\{icon("branch")}<b>\{h(dest)}</b></span></div>"
}

///|
/// 选远端时允许另取本地名称，避免和已有分支撞名。
fn branch_form(kind : String, name : String) -> Unit {
  refs.chosen = None
  let is_local = kind == "local"
  let remote = kind == "remote"
  if is_local || remote {
    let rows = if is_local { refs.list.locals } else { refs.list.others }
    for item in rows {
      if item.name == name && (is_local || item.remote == refs.remote) {
        refs.chosen = Some(item)
        break
      }
    }
    if refs.chosen is None {
      return
    }
  }
  let title = if is_local {
    "切换本地分支"
  } else if remote {
    "检出远端分支"
  } else {
    "新建并切换分支"
  }
  let current = app.repo.branch
  let out = StringBuilder()
  if is_local {
    out.write_string(ref_route(current, name))
  } else {
    let base = if remote {
      refs.remote + "/" + name
    } else {
      current + " · " + short_id(app.repo.head)
    }
    out.write_string(
      "<div class='sync-target'><small>\{if remote { "跟踪远端" } else { "起点" }}</small><strong>\{h(base)}</strong></div>",
    )
    out.write_string(
      "<label class='ref-label'>本地分支名<input id='local-name' type='text' spellcheck='false' autocomplete='off' placeholder='feature/order-list' value='\{h(name)}'></label>",
    )
    if remote && refs.list.locals.any(b => b.name == name) {
      out.write_string(
        "<p class='subtle'>本地已有同名分支。请改用另一个本地名称，或返回本地分支列表直接切换。</p>",
      )
    }
  }
  if app.files.length() > 0 {
    out.write_string(
      "<div class='sync-warning'>\{icon("alert")}<p>当前有 \{app.files.length()} 个未提交文件，其中 \{staged_files().length()} 个有暂存内容。与目标分支互不影响的改动会保留。有覆盖风险时会停止切换。</p></div>",
    )
  } else {
    out.write_string(
      "<p class='subtle'>当前工作区干净。切换后将按目标分支刷新工作区和历史记录。</p>",
    )
  }
  let button_text = if is_local {
    "确认切换"
  } else if remote {
    "检出并跟踪"
  } else {
    "创建并切换"
  }
  let footer = button("branch-back", "", "返回", "", cls="outlined") +
    button(
      "switch-confirm",
      "branch",
      button_text,
      "",
      data=kind,
      cls="primary",
    )
  modal("branch-form", title, out.to_string(), footer~)
}

///|
fn switch_confirm(kind : String) -> Unit {
  let source = match refs.chosen {
    Some(b) => b.name
    None => ""
  }
  let oid = match refs.chosen {
    Some(b) => b.oid
    None => app.repo.head
  }
  let target = if kind == "local" {
    source
  } else {
    value("local-name").trim().to_owned()
  }
  if target == "" {
    report("请填写本地分支名。")
    return
  }
  if kind != "local" &&
    refs.list.locals.any(b => b.name.to_lower() == target.to_lower()) {
    report("同名分支已经存在，请换一个名称。")
    return
  }
  let args : Json = {
    "kind": Json(kind),
    "source": Json(source),
    "remote": Json(refs.remote),
    "target": Json(target),
    "oid": Json(oid),
  }
  repo_write(
    "switch",
    args,
    "切换分支",
    "正在切换到 " + target + "…",
  )
}
