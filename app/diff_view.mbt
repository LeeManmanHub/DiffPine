///|
/// 工作区、索引和历史共用差异视图。只渲染当前文件，以免大仓库阻塞。@author liy
fn lineno(n : Int32) -> String {
  if n == 0 {
    ""
  } else {
    n.to_string()
  }
}

///|
fn diff_row(
  row : PatchLine,
  peer : PatchLine?,
  side : String,
  allow_lines : Bool,
  pretty : Bool,
) -> String {
  let style = match row.sign {
    "-" => "deleted"
    "+" => "added"
    "\\" => "comment"
    _ => "normal"
  }
  let before = if side == "right" {
    ""
  } else {
    "<span class='num'>\{lineno(row.before)}</span>"
  }
  let after = if side == "left" {
    ""
  } else {
    "<span class='num'>\{lineno(row.after)}</span>"
  }
  let code = if !pretty {
    h(row.text)
  } else if row.sign == " " {
    syntax(row.text)
  } else if peer is Some(other) {
    changed_text(row.text, other.text)
  } else {
    syntax(row.text)
  }
  let key = row.sign +
    (if row.sign == "+" { row.after } else { row.before }).to_string()
  let select = allow_lines && (row.sign == "-" || row.sign == "+")
  let on = select && chosen_lines.contains(key)
  let sign = if select {
    let note = if on { "取消选择行 " } else { "选择行 " }
    "<button class='sign line-pick\{active(on)}' \{action("pick-line",key)} aria-pressed='\{on}' aria-label='\{note}\{key}' title='\{note}\{key}'>\{if on {"✓"} else {row.sign}}</button>"
  } else {
    "<span class='sign'>\{h(row.sign)}</span>"
  }
  "<div class='code-line \{style}\{if on {" picked"} else {""}}'>\{before}\{after}\{sign}<code><span class='fragment'>\{code}</span></code></div>"
}

///|
/// 单栏保持 Git 原始顺序，双栏使用配对行。在两种模式下都保留旧、新行号。
fn render_lines(
  out : StringBuilder,
  lines : Array[PatchLine],
  pretty : Bool,
  split : Bool,
  allow_lines : Bool,
) -> Unit {
  let pairs = pair_lines(lines)
  if split {
    for pair in pairs {
      out.write_string("<div class='pair'>")
      match pair.0 {
        Some(row) =>
          out.write_string(diff_row(row, pair.1, "left", allow_lines, pretty))
        None => out.write_string("<div class='code-line pad'></div>")
      }
      match pair.1 {
        Some(row) =>
          out.write_string(diff_row(row, pair.0, "right", allow_lines, pretty))
        None => out.write_string("<div class='code-line pad'></div>")
      }
      out.write_string("</div>")
    }
  } else {
    let old : Map[Int32, PatchLine] = Map([])
    let next : Map[Int32, PatchLine] = Map([])
    for pair in pairs {
      if pair is (Some(a), Some(b)) && a.sign == "-" && b.sign == "+" {
        old[a.before] = b
        next[b.after] = a
      }
    }
    for row in lines {
      let peer = if row.sign == "-" {
        old.get(row.before)
      } else if row.sign == "+" {
        next.get(row.after)
      } else {
        None
      }
      out.write_string(diff_row(row, peer, "", allow_lines, pretty))
    }
  }
}

///|
/// 同步审阅复用行号与高亮，但不提供区块操作，也不占用工作区的滚动容器。
fn render_patch(
  out : StringBuilder,
  preview~ : Preview = app.preview,
  patch~ : Patch = app.patch,
  browsing~ : Bool = false,
  region~ : String = "",
) -> Unit {
  let pretty = preview.text.length() <= 280000 &&
    patch.plus + patch.minus < 5000
  // 审阅整份新增或删除文件时利用全部可用宽度，工作区仍遵循手动选择的布局。
  let one_side = browsing &&
    (
      preview.text.contains("\nnew file mode ") ||
      preview.text.contains("\ndeleted file mode ")
    )
  let split = app.split && !one_side
  let style = (if split { " split" } else { " united" }) +
    (if app.wrap || browsing { " wrap" } else { "" })
  let region = if region != "" {
    region
  } else if browsing {
    "sync-diff-scroll"
  } else {
    "diff-scroll"
  }
  out.write_string(
    "<div class='scroll diff-scroll\{style}' id='\{region}' data-keep>",
  )
  if preview.notice != "" {
    out.write_string(
      "<div class='notice'>\{icon("alert")}<span>\{h(preview.notice)}</span></div>",
    )
  }
  if patch.binary {
    out.write_string(
      empty(
        "file",
        "二进制文件",
        if browsing {
          "Git 未提供文本差异。"
        } else {
          "Git 未提供文本差异，可以按整个文件暂存。"
        },
      ),
    )
  } else if patch.hunks.is_empty() {
    let desc = if patch.meta.is_empty() {
      "此版本没有可显示的文本差异。"
    } else {
      patch.meta.join("\n")
    }
    out.write_string(empty("check", "没有文本差异", desc))
  } else {
    out.write_string("<div class='patch'>")
    let marks = if browsing { {} } else { known_blocks() }
    let mut shown = 0
    for i, part in patch.hunks {
      let seen = !browsing &&
        review.ids.get(i) is Some(key) &&
        marks.contains(key)
      if !browsing && review.pending && seen {
        continue
      }
      shown += 1
      out.write_string(
        "<div class='hunk' data-block='\{i}'><span class='hunk-number'>\{i+1}/\{patch.hunks.length()}</span><code>\{h(part.heading)}</code>",
      )
      if region == "point-diff" && preview.canHunk && !read_only() {
        out.write_string(
          button(
            "point-block",
            "undo",
            "恢复此块",
            "",
            data=i.to_string(),
            cls="stage-link",
          ),
        )
      }
      if !browsing {
        out.write_string(
          button(
            "block-seen",
            if seen {
              "check-circle"
            } else {
              "circle"
            },
            if seen {
              "已阅"
            } else {
              "标为已阅"
            },
            "切换区块审阅 " + (i + 1).to_string(),
            data=i.to_string(),
            cls="block-mark" + active(seen),
          ),
        )
      }
      if !browsing && preview.canHunk && !read_only() {
        let idx = i.to_string()
        let staged = app.kind == "index"
        out.write_string("<div class='tools end'>")
        if !staged {
          out.write_string(
            button(
              "drop-hunk",
              "undo",
              "丢弃此块",
              "备份后仅丢弃此区块",
              data=idx,
              cls="danger-text",
            ),
          )
        }
        out.write_string(
          button(
            "hunk",
            if staged {
              "minus"
            } else {
              "plus"
            },
            if staged {
              "取消暂存此块"
            } else {
              "暂存此块"
            },
            "",
            data=idx,
            cls="stage-link",
          ),
        )
        out.write_string("</div>")
      }
      out.write_string("</div>")
      render_lines(
        out,
        part.lines,
        pretty,
        split,
        !browsing && preview.canHunk && !read_only(),
      )
    }
    if shown == 0 {
      out.write_string(
        "<p class='notice'>本文件所有区块已阅，点击“全部区块”重新查看。</p>",
      )
    }
    out.write_string("</div>")
  }
  out.write_string("</div>")
  if !browsing && split && !app.wrap && !patch.hunks.is_empty() {
    out.write_string(
      "<div id='split-scroll' data-keep hidden><div></div></div>",
    )
  }
}

///|
fn revision_banner(out : StringBuilder) -> Unit {
  if !is_past() {
    return
  }
  guard revision() is Some(item) else { return }
  let merge = item.parents.contains(" ")
  let old = item.parents == ""
  let reference = if merge {
    " · 对比第一父提交"
  } else if old {
    " · 初始提交"
  } else {
    ""
  }
  out.write_string(
    "<div class='revision-info'><div class='revision-text'><b title='\{h(item.title)}'>\{h(item.title)}</b><span>\{h(item.author)} · \{h(local_date(item.date))}\{reference}</span></div>",
  )
  out.write_string(
    button(
      "copy-rev",
      "copy",
      short_id(item.id),
      "复制完整提交编号",
      cls="hash",
    ),
  )
  if app.body != "" {
    out.write_string(button("details", "doc", "", "查看完整提交说明"))
  }
  if !old && !merge {
    if app.repo.head == item.id {
      out.write_string(
        button(
          "undo",
          "undo",
          "撤销提交",
          "仅限未共享的最新本地提交，保留代码",
          cls="outlined",
          off=read_only(),
        ),
      )
    }
    out.write_string(
      button(
        "revert",
        "reverse",
        "反向提交",
        "保留原历史并新建一条反向提交，需要干净工作区",
        cls="outlined",
        off=read_only(),
      ),
    )
  }
  out.write_string("</div>")
}

///|
fn file_toolbar(out : StringBuilder, file : Change) -> Unit {
  let seen = side_reviewed(file.path, app.kind)
  let parent = dirname(file.path)
  let dir = if parent == "" {
    ""
  } else {
    "<span class='path-prefix'>\{h(parent)} / </span>"
  }
  out.write_string(
    "<div class='file-toolbar'>\{file_icon(file.path)}<div class='breadcrumb' title='\{h(file.path)}'>\{dir}<b>\{h(filename(file.path))}</b></div>",
  )
  out.write_string(
    button(
      "copy-file",
      "copy",
      "",
      "复制相对路径 · \{shortcut("copy-full")} 复制完整路径",
    ),
  )
  out.write_string(
    button(
      "reveal",
      "folder-open",
      "",
      "在资源管理器中定位  \{shortcut("reveal")}",
    ),
  )
  if !is_past() {
    out.write_string(
      button("file-history", "history", "", "只看这个文件的提交历史"),
    )
  }
  out.write_string("<div class='tools end'>")
  if app.preview.canRestore && !read_only() {
    let title = if is_past() {
      if file.x == "D" {
        "恢复删除前版本"
      } else {
        "还原此版本"
      }
    } else {
      "丢弃改动"
    }
    out.write_string(
      button(
        "restore",
        "undo",
        title,
        "先备份当前文件，只更改工作区",
        cls="danger-text",
      ),
    )
  }
  if !is_past() && !read_only() {
    let index = app.kind == "index"
    out.write_string(
      button(
        "stage-one",
        if index {
          "minus"
        } else {
          "plus"
        },
        if index {
          "取消暂存"
        } else if is_untracked(file) {
          "添加到 Git"
        } else {
          "暂存文件"
        },
        "",
        cls="outlined",
      ),
    )
  }
  out.write_string(
    button(
      "seen",
      if seen {
        "check-circle"
      } else {
        "circle"
      },
      if seen {
        "已审阅"
      } else {
        "标为已阅"
      },
      "切换审阅状态  \{shortcut("seen")}",
      cls="outlined mark-seen" + active(seen),
      off=app.loading,
    ),
  )
  out.write_string("</div></div>")
  if file.old != "" {
    out.write_string(
      "<div class='rename'>\{icon("arrow")} 原路径　\{h(file.old)}</div>",
    )
  }
}

///|
fn diff_controls(out : StringBuilder, file : Change) -> Unit {
  out.write_string("<div class='diff-controls'>")
  let index = app.kind == "index"
  if file.partial() && app.tab == "work" {
    out.write_string("<div class='segments'>")
    out.write_string(
      button(
        "kind",
        "",
        "未暂存",
        "索引与工作区比较",
        data="work",
        cls=active(!index),
      ),
    )
    out.write_string(
      button(
        "kind",
        "",
        "已暂存",
        "HEAD 与索引比较",
        data="index",
        cls=active(index),
      ),
    )
    out.write_string("</div>")
  } else {
    let title = if is_past() {
      "提交差异"
    } else if index {
      "已暂存"
    } else if file.y == "?" {
      "未跟踪"
    } else {
      "未暂存"
    }
    out.write_string("<span class='diff-kind'>\{title}</span>")
  }
  if !app.loading {
    out.write_string(
      "<span class='counts'><span>+\{app.patch.plus}</span><span>−\{app.patch.minus}</span></span>",
    )
    if app.preview.canHunk && chosen_lines.is_empty() && !read_only() {
      out.write_string(
        "<span class='diff-kind'>点击行首 + / − 选行</span>",
      )
    }
  }
  out.write_string("<div class='tools end'>")
  if !app.loading && !review.ids.is_empty() {
    let marks = known_blocks()
    let done = review.ids.filter(k => marks.contains(k)).length()
    out.write_string(
      button(
        "pending-blocks",
        "",
        if review.pending {
          "全部区块"
        } else {
          "只看待审 \{review.ids.length()-done}/\{review.ids.length()}"
        },
        "切换待审区块",
        cls="outlined" + active(review.pending),
      ),
    )
  }
  if app.patch.hunks.length() > 1 {
    out.write_string(
      button(
        "prev-block",
        "up",
        "",
        "上个差异块  \{shortcut("prev-block")}",
      ),
    )
    out.write_string(
      button(
        "next-block",
        "down",
        "",
        "下个差异块  \{shortcut("next-block")}",
      ),
    )
  }
  out.write_string(
    button("wrap", "wrap", "", "自动换行", cls=active(app.wrap)),
  )
  out.write_string("<div class='segments'>")
  out.write_string(
    button(
      "layout",
      "united",
      "单栏",
      "单栏差异",
      data="united",
      cls=active(!app.split),
    ),
  )
  out.write_string(
    button(
      "layout",
      "split",
      "双栏",
      "左右对照",
      data="split",
      cls=active(app.split),
    ),
  )
  out.write_string("</div></div></div>")
}

///|
fn render_review() -> Unit {
  if !reader.files.is_empty() {
    reader_page(reader.offset)
    return
  }
  let out = StringBuilder()
  revision_banner(out)
  match active_file() {
    Some(file) => {
      file_toolbar(out, file)
      if file.conflict() && !is_past() {
        out.write_string(conflict_landing(file))
        put("review", out.to_string())
        return
      }
      diff_controls(out, file)
      if app.loading {
        out.write_string("<div class='loading'>正在读取差异…</div>")
      } else {
        if !chosen_lines.is_empty() {
          let label = if app.kind == "index" {
            "取消暂存"
          } else {
            "暂存"
          }
          out.write_string(
            "<div class='line-tools'>已选择 \{chosen_lines.length()} 行 · 替换时请同时选择删除行和新增行<div class='tools end'>\{button("clear-lines","","清空","")}\{button("apply-lines","",label+"选中行","",cls="primary")}</div></div>",
          )
        }
        render_patch(out)
      }
    }
    None =>
      if app.history_loading || app.log_loading {
        out.write_string("<div class='loading'>正在读取提交…</div>")
      } else if !scope_files().is_empty() {
        out.write_string(
          empty(
            "search", "没有符合条件的文件", "清除左侧筛选条件后继续审阅。",
          ),
        )
      } else if is_past() {
        out.write_string(
          empty(
            "history", "暂无文件差异", "在左侧选择一条提交，查看它改动了哪些文件。",
          ),
        )
      } else if is_index() {
        out.write_string(
          empty(
            "box", "暂存区为空", "在工作区勾选文件或暂存差异块，再回来检查提交内容。",
          ),
        )
        out.write_string(
          button(
            "tab",
            "tree",
            "返回工作区",
            "",
            data="work",
            cls="outlined center",
          ),
        )
      } else if !work.groups.generated.is_empty() {
        out.write_string(
          empty(
            "folder",
            "只有疑似产物",
            "另有 " +
            work.groups.generated.length().to_string() +
            " 个未跟踪文件被归为疑似产物，可逐个检查或调整分类。",
          ),
        )
        out.write_string(
          button(
            "browse-new",
            "folder-open",
            "浏览疑似产物",
            "",
            cls="outlined center",
          ),
        )
      } else {
        out.write_string(
          empty(
            "clean", "工作区干净", "没有待提交的改动。你可以浏览这条分支的提交记录。",
          ),
        )
        out.write_string(
          button(
            "tab",
            "history",
            "查看提交历史",
            "",
            data="history",
            cls="outlined center",
          ),
        )
      }
  }
  put("review", out.to_string())
  remember_position()
}
