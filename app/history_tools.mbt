///|
/// 版本比较、提交详情和写操作确认共用同一个选中版本，全程显示当前检出分支。@author liy
#derive(@json.FromJson)
struct CompareResult {
  raw : String
  source : String
  base : String
  target : String
}

///|
#derive(@json.FromJson)
struct RevisionInfo {
  raw : String
  body : String
  signed : Bool
}

///|
#derive(@json.FromJson)
struct HistoryPlan {
  target : String
  base : String
  version : String
  raw : String
  list : String
  detail : String
}

///|
struct VersionTools {
  mut from : String
  mut to : String
  mut base : String
  mut common : Bool
  mut note : String
  mut chosen : String
  mut origin : String
}

///|
let versions : VersionTools = {
  from: "",
  to: "",
  base: "",
  common: false,
  note: "",
  chosen: "",
  origin: "",
}

///|
fn compare_form(left : String, right : String, common~ : Bool = false) -> Unit {
  repo_wait("比较版本", "正在读取分支和标签…")
  request(
    "historyRefs",
    {},
    fn(data : RawLog) {
      busy(false)
      let form = "<div class='dp-stack'>\{reference_list(data.raw)}<p>输入分支、标签或提交编号。只使用本机已有版本，当前检出 <b>\{h(app.repo.branch)}</b>。</p>" +
        "<label class='v5-field'>起点<input list='local-revisions' id='range-from' value='\{h(left)}' placeholder='例如 main 或提交号'></label>" +
        "<label class='v5-field'>终点<input list='local-revisions' id='range-to' value='\{h(right)}' placeholder='例如 HEAD'></label>" +
        "<div class='dp-options'><label><input type='checkbox' id='range-common'\{if common {" checked"} else {""}}>从共同祖先比较，只看终点一侧的变化</label></div></div>"
      modal(
        "range-form",
        "比较版本",
        form,
        footer=button(
            "range-swap",
            "reverse",
            "交换方向",
            "",
            cls="outlined",
          ) +
          button("range-start", "split", "开始比较", "", cls="primary"),
      )
    },
    fail=repo_problem,
  )
}

///|
fn compare_versions(left : String, right : String, common : Bool) -> Unit {
  let a = left.trim().to_owned()
  let b = right.trim().to_owned()
  if a == "" || b == "" {
    report("请填写起点和终点")
    return
  }
  versions.from = a
  versions.to = b
  versions.common = common
  repo_wait("比较版本", "只读比较两个版本…")
  request(
    "compare",
    { "source": Json(a), "target": Json(b), "track": Json(common) },
    fn(data : CompareResult) {
      busy(false)
      let files = parse_changes(data.raw)
      let label = if common {
        "共同祖先 " + short_id(data.base) + " → " + short_id(data.target)
      } else {
        short_id(data.source) + " → " + short_id(data.target)
      }
      let title = "\{a} → \{b}"
      let caption = "<div class='commit-caption'><strong class='truncate' title='\{h(title)}'>\{h(title)}</strong><small>\{label} · \{files.length()} 个文件</small></div>"
      let footer = "<small>只读 · \{if common {"从共同祖先比较"} else {"直接比较"}}</small>" +
        button("range-reverse", "reverse", "交换方向", "", cls="outlined") +
        button("range-edit", "settings", "修改范围", "", cls="outlined")
      review_versions(data.base, data.target, files, caption, footer)
    },
    fail=repo_problem,
  )
}

///|
/// 与同步审阅共用目录树。只为当前会话保存已解析的端点，后续不再通过会移动的分支名读差异。
fn review_versions(
  base : String,
  target : String,
  files : Array[Change],
  caption : String,
  footer : String,
) -> Unit {
  versions.base = base
  refs.revision = target
  refs.serial += 1
  let out = StringBuilder()
  out.write_string(caption + "<div id='plan-review' class='plan-review'>")
  let root = make_tree(files, {})
  if files.is_empty() {
    out.write_string(
      empty("check", "两个版本内容相同", "没有文件差异。"),
    )
  } else {
    out.write_string("<div class='scroll plan-tree'>")
    plan_folder(out, root)
    out.write_string("</div><div id='plan-file-body'></div>")
  }
  out.write_string("</div>")
  modal("plan-review", "版本差异", out.to_string(), footer~)
  if !files.is_empty() {
    select_plan_file(root.ordered()[0].path)
  }
}

///|
fn revision_card(id : String, origin : String) -> Unit {
  versions.chosen = id
  versions.origin = origin
  repo_wait("提交详情", "正在读取本地版本…")
  request(
    "revisionInfo",
    { "oid": Json(id) },
    fn(info : RevisionInfo) {
      busy(false)
      guard parse_log(info.raw).get(0) is Some(item) else {
        repo_problem("此提交不存在")
        return
      }
      versions.note = info.body
      let parents = item.parents
        .split(" ")
        .filter(v => !v.is_empty())
        .map(v => v.to_owned())
        .to_array()
      let label = if info.signed {
        "带签名 · 未校验"
      } else {
        "无提交签名"
      }
      let out = StringBuilder()
      out.write_string(
        "<div class='dp-stack'><div><b>\{h(item.author)}</b>　\{h(local_date(item.date))}　<span class='dp-chip'>\{label}</span></div><div class='dp-actions'>\{button("copy-path","copy",id,"复制提交编号",data=id,cls="hash")}</div><pre class='target'>\{h(info.body)}</pre>",
      )
      out.write_string(
        "<div class='dp-box dp-stack'><b>查看此提交的差异</b><div class='dp-actions'>",
      )
      if parents.is_empty() {
        out.write_string(
          button(
            "revision-root",
            "doc",
            "查看初始版本",
            "",
            data=id,
            cls="outlined",
          ),
        )
      }
      for i, p in parents {
        let title = if parents.length() > 1 {
          "对比父提交 \{i+1} · \{short_id(p)}"
        } else {
          "查看改动 · \{short_id(p)}"
        }
        out.write_string(
          button("revision-parent", "split", title, "", data=p, cls="outlined"),
        )
      }
      out.write_string(
        button(
          "revision-to",
          "reverse",
          "与其他版本比较",
          "",
          data=id,
          cls="outlined",
        ) +
        "</div></div>",
      )
      let detached = app.repo.branch == "分离 HEAD"
      out.write_string(
        "<div class='dp-box dp-stack'><b>本地操作 · 当前检出 \{h(app.repo.branch)}</b><div class='dp-actions'>",
      )
      if id == app.repo.head {
        out.write_string(
          button(
            "amend",
            "doc",
            "修订最近提交",
            "Amend",
            data=id,
            off=read_only() || parents.length() != 1 || detached,
            cls="outlined",
          ),
        )
      } else {
        out.write_string(
          button(
            "history-pick",
            "plus",
            "拣选到当前分支",
            "Cherry-pick",
            data=id,
            off=read_only() || parents.length() != 1 || detached,
            cls="outlined",
          ),
        )
        out.write_string(
          button(
            "history-rebase",
            "branch",
            "变基到此处",
            "Rebase",
            data=id,
            off=read_only() || detached,
            cls="outlined",
          ),
        )
      }
      out.write_string(
        button(
          "history-branch",
          "branch",
          "从此处新建分支",
          "找回旧版本，不切换当前工作区",
          data=id,
          off=read_only(),
          cls="outlined",
        ) +
        "</div></div></div>",
      )
      let back = if origin == "graph" {
        button("graph-back", "undo", "返回分支图", "", cls="outlined")
      } else if origin == "blame" {
        button("blame-return", "undo", "返回逐行追溯", "", cls="outlined")
      } else {
        ""
      }
      modal(
        "revision-card",
        "提交 · " + short_id(id),
        out.to_string(),
        footer=back + button("dismiss", "", "关闭", "", cls="primary"),
      )
    },
    fail=repo_problem,
  )
}

///|
fn revision_diff(parent : String) -> Unit {
  let id = versions.chosen
  let label = if parent == "" {
    "初始提交"
  } else {
    short_id(parent) + " → " + short_id(id)
  }
  let caption = "<div class='commit-caption'><strong class='truncate'>\{h(versions.note)}</strong><small>\{label}</small></div>"
  let foot = button(
    "revision-return",
    "undo",
    "返回提交详情",
    "",
    cls="outlined",
  )
  repo_wait("提交差异", "正在读取本地版本…")
  if parent == "" {
    request(
      "changed",
      { "oid": Json(id) },
      fn(data : HistoryFiles) {
        busy(false)
        review_versions("", id, parse_changes(data.raw), caption, foot)
      },
      fail=repo_problem,
    )
  } else {
    request(
      "compare",
      { "source": Json(parent), "target": Json(id) },
      fn(data : CompareResult) {
        busy(false)
        review_versions(data.base, id, parse_changes(data.raw), caption, foot)
      },
      fail=repo_problem,
    )
  }
}

///|
fn edit_revision(id : String) -> Unit {
  let staged = staged_files()
  let note = "<p>默认只修改说明。原提交编号将改变，请先确认没有分享此提交。</p><textarea id='amend-message' maxlength='24000' spellcheck='false'>\{h(versions.note)}</textarea>"
  let outside = staged.any(f => !list_allows(f.path))
  let index = "<div class='dp-options'><label><input id='amend-index' type='checkbox'\{disabled(staged.is_empty() || outside)}>同时纳入完整暂存区（\{staged.length()} 个文件，含未勾选项）</label></div>" +
    (if outside { "<p class='dp-warning'>暂存区含其他变更列表中的文件，本次只能修订说明。</p>" } else { "" })
  modal(
    "amend",
    "修订最近提交 · " + short_id(id),
    note + index + shelf_paths(staged),
    footer=button("revision-return", "undo", "返回", "", cls="outlined") +
      button("amend-preview", "doc", "预览修订", "", data=id, cls="primary"),
  )
}

///|
fn history_preview(
  kind : String,
  target : String,
  message~ : String = "",
  staged~ : Bool = false,
) -> Unit {
  if staged && !check_list_scope(staged_files().map(f => f.path)) { return }
  let title = match kind {
    "pick" => "拣选提交"
    "amend" => "修订提交"
    "branch" => "新建分支"
    _ => "变基"
  }
  let payload = fn(stamp : String) -> Json {
    {
      "kind": Json(kind),
      "target": Json(target),
      "message": Json(message),
      "track": Json(staged),
      "version": Json(stamp),
    }
  }
  repo_wait(title, "正在核对当前分支和操作范围…")
  request(
    "historyPreview",
    payload(""),
    fn(plan : HistoryPlan) {
      busy(false)
      let out = StringBuilder()
      out.write_string(
        "<p>当前分支 <b>\{h(app.repo.branch)}</b> · \{short_id(app.repo.head)}　目标 <b>\{short_id(plan.target)}</b></p><p>\{h(plan.detail)}</p>",
      )
      if plan.base != "" {
        out.write_string("<p class='dp-sub'>基线 \{short_id(plan.base)}</p>")
      }
      if kind == "amend" || kind == "rebase" {
        out.write_string(
          "<p class='dp-warning'>将改写本地提交编号。共享判断只依据本机的远端跟踪记录和标签，请确认尚未共享。</p>",
        )
      }
      if message != "" {
        out.write_string("<pre class='target'>\{h(message)}</pre>")
      }
      for row in parse_log(plan.list) {
        out.write_string(
          "<div class='dp-actions'><code>\{short_id(row.id)}</code> \{h(row.title)}</div>",
        )
      }
      if plan.raw != "" {
        out.write_string(shelf_paths(parse_changes(plan.raw)))
      }
      confirm(
        "确认" + title + "？",
        out.to_string(),
        "确认" + title,
        fn() {
          if staged && !check_list_scope(staged_files().map(f => f.path)) { return }
          repo_write(
            "historyApply",
            payload(plan.version),
            title,
            "正在执行本地 Git 操作…",
          )
        },
        danger=kind != "branch",
      )
    },
    fail=repo_problem,
  )
}

///|
fn history_event(key : String, data : String) -> Unit {
  match key {
    "graph" => {
      graph.selected = app.repo.head
      load_graph("all")
    }
    "graph-page" => load_graph(data, target="HEAD")
    "graph-ref" => load_graph("branch", target=value("graph-branch"))
    "graph-more" => load_graph(graph.mode, more=true)
    "graph-search" => filter_graph(data)
    "graph-select" => {
      graph.selected = data
      revision_card(data, "graph")
    }
    "graph-back" => graph_view()
    "compare-form" => {
      let left = if app.selected != "" && app.selected != app.repo.head {
        app.selected
      } else if revision() is Some(item) && item.parents == "" {
        ""
      } else {
        "HEAD~1"
      }
      compare_form(left, "HEAD")
    }
    "range-edit" =>
      compare_form(versions.from, versions.to, common=versions.common)
    "range-reverse" =>
      compare_versions(versions.to, versions.from, versions.common)
    "range-swap" => {
      let before = value("range-from")
      set_input("range-from", value("range-to"))
      set_input("range-to", before)
    }
    "range-start" =>
      compare_versions(
        value("range-from"),
        value("range-to"),
        checked("range-common"),
      )
    "revision-tools" => revision_card(data, "history")
    "revision-to" => compare_form(data, "HEAD")
    "revision-parent" => revision_diff(data)
    "revision-root" => revision_diff("")
    "revision-return" => revision_card(versions.chosen, versions.origin)
    "amend" => edit_revision(data)
    "amend-preview" =>
      history_preview(
        "amend",
        data,
        message=value("amend-message"),
        staged=checked("amend-index"),
      )
    "history-pick" => history_preview("pick", data)
    "history-rebase" => history_preview("rebase", data)
    "history-branch" =>
      modal(
        "branch-at",
        "从提交新建分支",
        input_row("branch-at", "新分支名", "例如 restore/demo") +
        "<p class='dp-sub'>起点 \{short_id(data)}。只创建本地分支，不切换。</p>",
        footer=button(
          "branch-at-preview",
          "plus",
          "预览",
          "",
          data~,
          cls="primary",
        ),
      )
    "branch-at-preview" =>
      history_preview(
        "branch",
        data,
        message=value("branch-at").trim().to_owned(),
      )
    _ => batch_event(key, data)
  }
}
