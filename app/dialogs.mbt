///|
/// 模态窗口统一拦截写入前的确认、设置和恢复操作。@author liy
fn close_dialog() -> Unit {
  if app.dialog == "merge-editor" {
    destroy_merge_editor()
  }
  refs.plan = None
  refs.revision = ""
  app.dialog = ""
  app.confirm = None
  effect("dialog", "")
  put("dialog", "")
}

///|
fn modal(
  name : String,
  title : String,
  content : String,
  footer~ : String = "",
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
  put(
    "dialog",
    "<div class='modal-head'><h2>\{h(title)}</h2>\{button("dismiss","close","","关闭  Esc")}</div><div class='modal-body scroll'>\{content}</div>\{tail}",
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
  modal("confirm", title, detail, footer~)
}

///|
fn open_dialog() -> Unit {
  let content = "<div class='path-picker'>\{button("pick","open","选择项目文件夹","",cls="primary")}\{open_form()}</div><h3>最近打开</h3>\{recent_html()}"
  modal("open", "打开本地仓库", content)
}

///|
fn flag(
  name : String,
  label : String,
  description : String,
  on : Bool,
) -> String {
  "<button class='preference' \{action(name,"")}><span><b>\{label}</b><small>\{description}</small></span><span class='switch\{active(on)}'></span></button>"
}

///|
fn settings() -> Unit {
  let out = StringBuilder()
  out.write_string(
    flag(
      "theme",
      "深色外观",
      "调整窗口、文件树和代码对比的颜色",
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
      "compact",
      "压缩单子目录",
      "只有一个子文件夹时合并显示，如 web/src/views",
      app.compact,
    ),
  )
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
    "</div></div><h3>常用快捷键</h3><div class='shortcuts'>",
  )
  for
    pair in [
      ("打开仓库", "Ctrl O"),
      ("切换分支", "Ctrl B"),
      ("搜索文件", "Ctrl P"),
      ("刷新仓库", "F5"),
      ("上个 / 下个文件", "K / J"),
      ("标为已阅", "R"),
      ("下个未审", "N"),
      ("上个 / 下个区块", "[ / ]"),
      ("确认提交清单", "Ctrl ↵"),
      ("复制完整路径", "Ctrl Shift C"),
      ("定位文件", "Ctrl Shift E"),
      ("上个 / 下个合并块", "Shift F7 / F7"),
      ("合入本地 / 传入", "Alt ← / →"),
      ("确认区块手改", "Alt ↵"),
      ("保存合并草稿", "Ctrl S"),
    ] {
    out.write_string("<span>\{pair.0}<kbd>\{pair.1}</kbd></span>")
  }
  out.write_string(
    "</div><p class='subtle'>DiffPine 0.4.1　·　MoonBit / Windows x64<br>提交只写入本地。手动获取、拉取或推送时才连接远端。</p>",
  )
  modal("settings", "显示与快捷键", out.to_string())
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
