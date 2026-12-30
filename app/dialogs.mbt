///|
/// 模态窗口统一拦截写入前的确认、设置和恢复操作。@author liy
fn close_dialog() -> Unit {
  inspector.serial += 1
  if app.dialog == "code-search" {
    search_code.serial += 1
  }
  if app.dialog == "merge-editor" {
    destroy_merge_editor()
  }
  refs.plan = None
  refs.revision = ""
  app.dialog = ""
  retry_watch()
  app.confirm = None
  effect("dialog", "")
  put("dialog", "")
}

///|
/// 共享窗口图标，确认窗口按实际操作区分普通提交和危险操作。
fn modal_glyph(name : String, danger : Bool) -> String {
  match name {
    "projects" | "project-edit" => "projects"
    "trees" | "tree-form" => "branch"
    "open" => "folder-open"
    "clone" | "sync" | "remotes" | "remote-form" => "cloud"
    "branches" | "branch-form" | "plan" => "branch"
    "settings" | "file-rules" => "settings"
    "shortcuts" | "shortcut-capture" => "panel"
    "records" => "recover"
    "shelves" | "shelf-detail" => "archive"
    "points" | "point-other" | "point-same" => "history"
    "plan-review" | "point-files" | "choose-side" => "split"
    "modules" => "tree"
    "review-hub" | "audit" => "check-circle"
    "conflicts"
    | "binary-conflict"
    | "merge-final"
    | "merge-editor"
    | "prepare-info"
    | "prepare-queue" => "merge"
    "graph" | "branch-at" => "branch"
    "code-search" => "search"
    "amend" | "revision-card" => "commit"
    "range-form" | "backup-diff" => "split"
    "project-rules" => "settings"
    "batches" | "batch-detail" | "assign" => "box"
    "blame" | "cl-manage" | "cl-move" | "cl-edit" => "list"
    "page-diff" | "external-tool" => "split"
    "progress" => "refresh"
    "rollback" => "undo"
    "confirm" => if danger { "alert" } else { "check" }
    "problem" => "alert"
    _ => "doc"
  }
}

///|
fn modal(
  name : String,
  title : String,
  content : String,
  footer~ : String = "",
  danger~ : Bool = false,
) -> Unit {
  if app.dialog == "merge-editor" {
    destroy_merge_editor()
  }
  app.dialog = name
  let tail = if footer == "" {
    ""
  } else {
    "<div class='modal-foot'>\{footer}</div>"
  }
  let glyph = modal_glyph(name, danger)
  let keep = if name == "settings" {
    "id='settings-body' data-keep"
  } else {
    ""
  }
  put(
    "dialog",
    "<div class='modal-head'><svg class='coast' aria-hidden='true'><use href='#i-coast'/></svg><span class='modal-symbol \{glyph}'>\{icon(glyph)}</span><h2 id='modal-title'>\{h(title)}</h2>\{button("dismiss","close","","关闭  Esc")}</div><div class='modal-body scroll' \{keep}>\{content}</div>\{tail}",
  )
  effect("dialog", name)
}

///|
fn confirm(
  title : String,
  detail : String,
  label : String,
  yes : () -> Unit,
  danger~ : Bool = true,
) -> Unit {
  app.confirm = Some(yes)
  let style = if danger { "danger" } else { "primary" }
  let footer = button("dismiss", "", "取消", "", cls="outlined") +
    button("confirm", "", label, "", cls=style)
  modal("confirm", title, detail, footer~, danger~)
}

///|
fn open_dialog() -> Unit {
  let content = "<div class='path-picker'>\{button("pick","open","选择项目文件夹","",cls="primary")}\{open_form()}</div><h3>最近打开</h3>\{recent_html()}"
  modal(
    "open",
    "打开本地仓库",
    content,
    footer=button(
        "projects",
        "projects",
        "多仓库工作台",
        "",
        cls="outlined",
      ) +
      button("clone", "cloud", "克隆仓库", "", cls="outlined"),
  )
}

///|
fn flag(
  name : String,
  label : String,
  description : String,
  on : Bool,
) -> String {
  "<button class='preference' role='switch' aria-checked='\{on}' id='pref-\{name}' \{action(name,"")}><span><b>\{label}</b><small>\{description}</small></span><span class='switch\{active(on)}'></span></button>"
}

///|
/// 目录和代码偏好并排展示，快捷键保留在同一窗口。
fn settings() -> Unit {
  let out = StringBuilder()
  out.write_string(
    "<div class='pref-grid'><section><h3>\{icon("tree")}外观与目录</h3>",
  )
  out.write_string(
    flag(
      "theme",
      "深色外观",
      "同时调整窗口和代码对比的颜色",
      app.dark,
    ),
  )
  for
    row in [
      (
        "accent",
        "强调色",
        [("blue", "蓝色"), ("teal", "青绿"), ("violet", "紫色")],
      ),
      (
        "density",
        "目录行距",
        [("normal", "标准"), ("dense", "紧凑"), ("wide", "宽松")],
      ),
    ] {
    let saved = load(row.0)
    out.write_string(
      "<div class='preference'><b>\{row.1}</b><div class='segments'>",
    )
    for i, item in row.2 {
      out.write_string(
        button(
          row.0,
          "",
          item.1,
          "",
          data=item.0,
          cls=active(saved == item.0 || (i == 0 && saved == "")),
        ),
      )
    }
    out.write_string("</div></div>")
  }
  out.write_string(
    flag(
      "auto-watch",
      "自动刷新",
      "保存文件或切换分支后，自动读取磁盘变化",
      nav.watching,
    ),
  )
  out.write_string(
    flag(
      "compact",
      "压缩单子目录",
      "合并显示单一路径，如 web/src/views",
      app.compact,
    ),
  )
  out.write_string("</section><section><h3>\{icon("code")}代码对比</h3>")
  out.write_string(
    flag(
      "wrap",
      "代码自动换行",
      "避免长代码行需要横向滚动",
      app.wrap,
    ),
  )
  out.write_string(
    "<div class='preference'><b>差异上下文</b><div class='segments'>",
  )
  for n in [3, 8, 20] {
    out.write_string(
      button(
        "context",
        "",
        "\{n} 行",
        "",
        data=n.to_string(),
        cls=active(app.context == n),
      ),
    )
  }
  out.write_string(
    "</div></div><div class='preference'><b>代码字号</b><div class='segments'>",
  )
  for n in [12, 13, 14, 16, 18] {
    let current = load("font")
    out.write_string(
      button(
        "font",
        "",
        "\{n}",
        "",
        data=n.to_string(),
        cls=active(current == n.to_string() || (current == "" && n == 13)),
      ),
    )
  }
  out.write_string(
    "</div></div><div class='preference'><b>外部差异工具</b>\{button("tool-settings","split","配置程序","",cls="outlined")}</div><div class='preference'><b>工作区快捷键</b>\{button("shortcuts","","自定义快捷键","",cls="outlined")}</div></section></div><section class='pref-keys'><h3>\{icon("merge")}合并编辑器快捷键</h3><div class='shortcuts'>",
  )
  for
    pair in [
      ("上个 / 下个合并块", "Shift F7 / F7"),
      ("合入本地 / 传入", "Alt ← / →"),
      ("确认区块手改", "Alt ↵"),
      ("保存合并草稿", "Ctrl S"),
    ] {
    out.write_string("<span>\{pair.0}<kbd>\{pair.1}</kbd></span>")
  }
  out.write_string(
    "</div></section><p class='subtle'>普通提交只写入本地。克隆、获取、拉取和推送由你主动发起。</p>",
  )
  modal(
    "settings",
    "显示与快捷键",
    out.to_string(),
    footer="<small>DiffPine 1.2.2　·　MoonBit / Windows x64</small>\{button("dismiss","","完成","",cls="primary")}",
  )
}

///|
fn records() -> Unit {
  request("records", {}, fn(data : Records) {
    let out = StringBuilder()
    out.write_string(
      "<p class='subtle'>覆盖文件或部分暂存内容前会保留备份。恢复前会检查是否有新的修改。最近 100 条记录显示在这里，磁盘备份不会自动删除。</p>",
    )
    if data.items.is_empty() {
      out.write_string(
        empty(
          "recover", "暂无回滚记录", "丢弃改动或还原历史文件后，可以在这里找回。",
        ),
      )
    }
    for item in data.items {
      let title = if item.restored {
        "已恢复"
      } else if item.after == "" {
        "未完成"
      } else {
        "恢复"
      }
      let effect = if item.index {
        "恢复暂存版本"
      } else if item.before == "missing" {
        "恢复为不存在"
      } else {
        "恢复原文件"
      }
      out.write_string(
        "<div class='record'><div class='truncate'><b title='\{h(item.path)}'>\{h(item.path)}</b><small>\{h(local_date(item.date))} · \{h(item.label)}</small></div>",
      )
      out.write_string(
        button(
          "backup-diff",
          "split",
          "对比",
          "比较当前内容与备份",
          data=item.ticket,
          cls="outlined",
        ) +
        button(
          "recover",
          "recover",
          title,
          effect,
          data=item.ticket +
            "|" +
            (if item.index { "index" } else { item.before }) +
            "|" +
            item.path,
          cls="outlined",
          off=item.restored || item.after == "" || read_only(),
        ),
      )
      out.write_string("</div>")
    }
    let footer = button(
      "backup-folder",
      "open",
      "打开备份目录",
      data.folder,
      cls="outlined",
    )
    modal("records", "恢复记录", out.to_string(), footer~)
  })
}

///|
fn details() -> Unit {
  guard revision() is Some(item) else { return }
  modal(
    "details",
    "提交说明",
    "<p class='mono'>\{item.id}</p><h3>\{h(item.title)}</h3><pre>\{h(app.body)}</pre>",
  )
}

///|
fn confirm_path(path : String, detail : String) -> String {
  "<p class='target'>\{h(path)}</p><p>\{h(detail)}</p>"
}
