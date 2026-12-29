///|
/// 侧栏展开与收起共用同一套动作、数量和键盘入口。@author liy
fn dock_action(
  key : String,
  glyph : String,
  label : String,
  tip~ : String = "",
  value~ : String = "",
  cls~ : String = "",
  count~ : Int32 = -1,
  off~ : Bool = false,
) -> String {
  let suffix = if count < 0 { "" } else { "  \{count}" }
  let hint = h(if tip == "" { label + suffix } else { tip })
  let badge = if count < 0 { "" } else { "<em>\{count}</em>" }
  let current = if key == "tab" && value == app.tab {
    " aria-current='page'"
  } else {
    ""
  }
  "<button class='dock-item \{cls}' \{action(key,value)} data-tip='\{hint}' aria-label='\{hint}'\{current}\{disabled(off)}>\{icon(glyph)}<span>\{h(label)}</span>\{badge}</button>"
}

///|
/// 只展示本地最近一次获取的上游差异，同步前仍由预览核对。
fn sync_tool(key : String, label : String, direction : String) -> String {
  let n = tracking_count(app.repo.tracking, direction)
  let tip = if read_only() {
    label + " · 当前仓库只读"
  } else {
    label + " · " + tracking_label(app.repo.tracking) + "（本地记录）"
  }
  dock_action(
    key,
    key,
    label,
    tip~,
    cls="sync-button",
    count=if n > 0 { n } else { -1 },
    off=read_only(),
  )
}

///|
/// 环形图标后的名称可截断，紧凑模式保留完整路径提示。
fn dock_identity(
  key : String,
  glyph : String,
  label : String,
  name : String,
  tip : String,
) -> String {
  "<button class='dock-item identity \{glyph}' data-action='\{key}' data-tip='\{h(tip)}' aria-label='\{label}  \{h(name)}'><i>\{icon(glyph)}</i><div><span>\{h(name)}</span><small>\{label}</small></div>\{icon("down")}</button>"
}

///|
fn render_header() -> Unit {
  let out = StringBuilder()
  if app.repo.root == "" {
    out.write_string(logo())
    out.write_string("<div class='tools end'>")
    out.write_string(
      button("open", "open", "", "打开仓库  \{shortcut("open")}"),
    )
    out.write_string(
      button("settings", "settings", "", "显示设置与快捷键"),
    )
    out.write_string("</div>")
    put("header", out.to_string())
    return
  }
  out.write_string("<div class='dock-heading'><span>当前项目</span>")
  out.write_string(
    dock_action(
      "projects",
      "projects",
      "多仓库工作台",
      cls="dp-dock-project",
    ),
  )
  out.write_string(
    dock_action(
      "open",
      "plus",
      "打开仓库",
      tip="打开仓库  \{shortcut("open")}",
    ),
  )
  out.write_string("</div>")
  out.write_string(
    dock_identity(
      "open",
      "folder",
      "切换仓库",
      app.repo.name,
      app.repo.root,
    ),
  )
  out.write_string(
    dock_identity(
      "branches",
      "branch",
      "当前分支",
      app.repo.branch,
      "切换分支  \{shortcut("branches")}  ·  \{app.repo.branch}",
    ),
  )
  out.write_string("<hr><nav aria-label='审阅视图'>")
  for
    (name, glyph, label, n) in [
      ("work", "tree", "工作区", work.groups.changes.length()),
      ("index", "box", "提交预览", selected_files().length()),
      ("history", "history", "提交历史", -1),
    ] {
    out.write_string(
      dock_action(
        "tab",
        glyph,
        label,
        value=name,
        count=n,
        cls="tab" + active(app.tab == name),
      ),
    )
  }
  out.write_string("</nav><hr>")
  if merging() {
    out.write_string(
      dock_action("conflicts", "merge", merge_status(), cls="merge-link"),
    )
  } else {
    out.write_string(sync_tool("pull", "拉取", "behind"))
    out.write_string(sync_tool("push", "推送", "ahead"))
  }
  out.write_string(
    dock_action(
      "refresh",
      "refresh",
      "刷新仓库",
      tip="刷新仓库  \{shortcut("refresh")}",
    ),
  )
  out.write_string(
    dock_action(
      "shelves",
      "archive",
      "临时保存与恢复",
      tip="临时保存与恢复  Stash",
    ),
  )
  out.write_string(dock_action("records", "recover", "恢复记录"))
  out.write_string(
    dock_action(
      "settings",
      "settings",
      "设置",
      tip="显示设置与快捷键",
    ),
  )
  put("header", out.to_string())
}
