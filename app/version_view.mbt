///|
/// 同一对文件版本可在图片视图、原始差异、行追溯和外部工具中查看。@author liy
#derive(@json.FromJson)
struct Pictures {
  left : String
  right : String
  before : Int32
  after : Int32
}

///|
#derive(@json.FromJson)
struct DiffPage {
  text : String
  version : String
  total : Int32
  next : Int32
}

///|
struct FileVersions {
  path : String
  kind : String
  oid : String
  source : String
  space : String
  context : Int32
}

///|
struct FileInspector {
  mut picture : String
  mut tool : String
  mut mode : String
  mut pair : FileVersions
  mut offset : Int32
  mut stamp : String
  mut serial : Int32
  back : Array[Int32]
}

///|
let inspector : FileInspector = {
  picture: "",
  tool: "",
  mode: "",
  pair: { path: "", kind: "", oid: "", source: "", space: "", context: 3, },
  serial: 0,
  offset: 0,
  stamp: "",
  back: [],
}

///|
fn file_versions(path : String, kind : String) -> FileVersions {
  {
    path,
    kind,
    oid: app.selected,
    source: "",
    space: nav.space,
    context: app.context,
  }
}

///|
fn FileVersions::payload(
  self : FileVersions,
  offset~ : Int32 = 0,
  stamp~ : String = "",
  tool~ : String = "",
) -> Json {
  {
    "path": Json(self.path),
    "kind": Json(self.kind),
    "oid": Json(self.oid),
    "source": Json(self.source),
    "space": Json(self.space),
    "context": Json(self.context),
    "skip": Json(offset),
    "version": Json(stamp),
    "target": Json(tool),
  }
}

///|
fn picture_file(path : String) -> Bool {
  let lower = path.to_lower()
  [".png", ".jpg", ".jpeg", ".gif", ".webp"].any(ext => lower.has_suffix(ext))
}

///|
fn picture_panel(data : Pictures, kind : String) -> String {
  let names = match kind {
    "work" => ("暂存区", "工作区")
    "index" => ("HEAD", "暂存区")
    _ => ("原版本", "目标版本")
  }
  let out = StringBuilder()
  out.write_string("<div class='dp-images'>")
  for
    (label, url, size) in [
      (names.0, data.left, data.before),
      (names.1, data.right, data.after),
    ] {
    let title = if size < 0 {
      "此侧不存在"
    } else if size < 1024 {
      "\{size} B"
    } else {
      "\{(size+1023)/1024} KB"
    }
    out.write_string(
      "<figure><figcaption>\{label}<span>\{title}</span></figcaption>",
    )
    if url != "" && url.has_prefix("data:image/") {
      out.write_string(
        "<div><label><input type='checkbox' aria-label='切换原始尺寸'><img src='\{h(url)}' alt='\{label}图片' draggable='false'></label></div>",
      )
    } else {
      let msg = if size < 0 {
        "无图像"
      } else {
        "当前版本不是可预览的图片，或仅有 LFS 指针"
      }
      out.write_string("<div><span class='dp-sub'>\{msg}</span></div>")
    }
    out.write_string("</figure>")
  }
  out.write_string(
    "</div><p class='dp-sub'>点击图像可切换原始尺寸和适应窗口。</p>",
  )
  out.to_string()
}

///|
/// 只为正在查阅的图片取原始字节，跨文件搜索和增量阅读不会批量解码。
fn read_pictures(pair : FileVersions, done : (String) -> Unit) -> Unit {
  request(
    "pictures",
    pair.payload(),
    fn(data : Pictures) {
      if data.left == "" && data.right == "" {
        done("")
      } else {
        done(picture_panel(data, pair.kind))
      }
    },
    fail=fn(msg) {
      done(
        "<div class='notice'>图片预览不可用 · \{h(msg)}（每侧上限 8 MB）</div>",
      )
    },
  )
}

///|
fn view_name(pair : FileVersions) -> String {
  match pair.kind {
    "work" => "暂存区 → 工作区"
    "index" => "HEAD → 暂存区"
    _ => "历史版本 · " + short_id(pair.oid)
  }
}

///|
fn start_inspection(pair : FileVersions, mode : String) -> Unit {
  inspector.pair = pair
  inspector.mode = mode
  inspector.back.clear()
  inspector.offset = 0
  inspector.stamp = ""
  inspector.serial += 1
  match mode {
    "page" | "embedded" => load_page(0)
    "hit" =>
      if search_code.hits.get(search_code.current) is Some(hit) {
        inspector.stamp = hit.version
        if hit.byte_at > 0 {
          inspector.back.push(0)
        }
        load_page(hit.byte_at)
      }
    "blame" => blame_page(0)
    _ => tool_dialog("toolInfo")
  }
}

///|
/// 以换行和 UTF-8 字节边界分页。回翻复用前一页偏移，避免重新按行估算位置。
fn load_page(offset : Int32) -> Unit {
  let pair = inspector.pair
  let payload = pair.payload(offset~, stamp=inspector.stamp)
  // 比较和计划共用内嵌阅读器，不替换弹窗，保留原来的同步或提交确认。
  let embedded = inspector.mode == "embedded"
  let serial = refs.serial
  let valid = fn() {
    !embedded || (serial == refs.serial && app.dialog == "plan-review")
  }
  if embedded {
    put(
      "plan-file-body", "<div class='loading'>正在读取差异片段…</div>",
    )
  } else {
    repo_wait("分段阅读", "正在核对差异并读取当前段…")
  }
  request(
    "pageDiff",
    payload,
    fn(page : DiffPage) {
      if !valid() {
        return
      }
      if !embedded {
        busy(false)
      }
      inspector.offset = offset
      inspector.stamp = page.version
      let out = StringBuilder()
      out.write_string(
        "<div class='dp-stack'><div class='dp-actions dp-sub'>\{view_name(pair)} · \{h(pair.path)}</div><div class='dp-raw scroll'>",
      )
      for i, line in page.text.split("\n") {
        let cls = if line.has_prefix("+") {
          "sum-add"
        } else if line.has_prefix("-") {
          "sum-delete"
        } else if line.has_prefix("@@") {
          "sum-modify"
        } else {
          ""
        }
        if i == 0 &&
          inspector.mode == "hit" &&
          search_code.hits.get(search_code.current) is Some(hit) &&
          offset == hit.byte_at &&
          hit.start + search_code.needle.length() <= line.length() {
          let end = hit.start + search_code.needle.length()
          out.write_string(
            "<div class='\{cls} dp-target'>\{h(line[:hit.start].to_owned())}<mark class='dp-token'>\{h(line[hit.start:end].to_owned())}</mark>\{h(line[end:].to_owned())}</div>",
          )
        } else {
          out.write_string("<div class='\{cls}'>\{h(line.to_owned())}</div>")
        }
      }
      out.write_string("</div></div>")
      let place = if inspector.mode == "hit" {
        "搜索定位"
      } else {
        "第 \{inspector.back.length()+1} 段"
      }
      let progress = "<small>\{place} · \{page.next} / \{page.total} 字节 · 只读</small>"
      let prev = if inspector.mode == "hit" && inspector.back.length() == 1 {
        "回到开头"
      } else {
        "上一段"
      }
      let tools = progress +
        button(
          "page-prev",
          "undo",
          prev,
          "",
          off=inspector.back.is_empty(),
          cls="outlined",
        ) +
        button(
          "page-next",
          "arrow",
          "下一段",
          "",
          data=page.next.to_string(),
          off=page.next >= page.total,
          cls="primary",
        )
      if embedded {
        put(
          "plan-file-body",
          "<div class='dp-actions dp-embedded'>" +
          tools +
          "</div>" +
          out.to_string(),
        )
      } else {
        modal(
          "page-diff",
          "分段阅读 · " + filename(pair.path),
          out.to_string(),
          footer=tools,
        )
      }
    },
    fail=fn(msg) {
      if !valid() {
        return
      }
      if embedded {
        put("plan-file-body", empty("alert", "无法分段读取", msg))
      } else {
        repo_problem(msg)
      }
    },
  )
}

///|
/// 用户主动选择的程序只接收两份只读副本。绝不执行由仓库配置提供的命令。
fn tool_dialog(action : String) -> Unit {
  let serial = inspector.serial
  request(action, {}, fn(data : Location) {
    if serial != inspector.serial {
      return
    }
    inspector.tool = data.path
    let pair = inspector.pair
    let compare = inspector.mode == "external"
    let caption = if compare {
      "<p>\{h(pair.path)}</p><small class='dp-sub'>\{h(view_name(pair))}</small>"
    } else {
      ""
    }
    let name = if data.path == "" {
      "尚未选择对比程序"
    } else {
      data.path
    }
    let content = "<div class='dp-stack'>" +
      caption +
      "<div class='dp-box'>\{h(name)}</div><p>请选择可信、支持两个文件路径参数的本机程序。将依次传入左、右两份只读临时副本，每侧最多 64 MB。缺失一侧用空文件表示。</p><small class='dp-sub'>外部程序可读取这两份内容。关闭 DiffPine 时会尝试清理副本。</small></div>"
    let controls = button(
        "tool-choose",
        "open",
        "选择程序",
        "",
        cls="outlined",
      ) +
      button(
        "tool-forget",
        "minus",
        "清除设置",
        "",
        off=data.path == "",
        cls="outlined",
      )
    let apply = if compare {
      button(
        "tool-run",
        "split",
        "打开对比",
        "",
        cls="primary",
        off=data.path == "",
      )
    } else {
      button("settings", "", "返回设置", "", cls="primary")
    }
    modal(
      "external-tool",
      "外部差异工具",
      content,
      footer=controls + apply,
    )
  })
}

///|
fn inspect_event(key : String, data : String) -> Unit {
  match key {
    "page-view" => start_inspection(file_versions(app.focus, app.kind), "page")
    "page-next" => {
      inspector.back.push(inspector.offset)
      load_page(number(data))
    }
    "page-prev" => if inspector.back.pop() is Some(pos) { load_page(pos) }
    "tool-settings" => {
      inspector.serial += 1
      inspector.mode = "settings"
      tool_dialog("toolInfo")
    }
    "tool-choose" => tool_dialog("chooseTool")
    "tool-forget" => tool_dialog("forgetTool")
    "tool-run" =>
      if inspector.mode == "external" && inspector.tool != "" {
        repo_wait("外部差异工具", "正在准备两份临时副本…")
        request(
          "externalDiff",
          inspector.pair.payload(tool=inspector.tool),
          fn(_ : Location) {
            busy(false)
            close_dialog()
            toast("已打开对比副本")
          },
          fail=repo_problem,
        )
      }
    "blame-prev" | "blame-next" => blame_page(number(data))
    "blame-return" => blame_page(inspector.offset)
    "blame-jump" => {
      let line = number(value("blame-line"))
      if line <= 0 {
        report("请输入有效行号")
      } else {
        blame_page(line - 1)
      }
    }
    "blame-revision" => revision_card(data, "blame")
    _ => ()
  }
}
