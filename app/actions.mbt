///|
/// 暂存和提交只传递明确的相对路径列表；回滚还会提交当前差异的版本标识。@author liy
fn write_git(operation : String, payload : Json, rollback_path~ : String = "") -> Unit {
  if app.busy || read_only() {
    return
  }
  busy(true)
  request(
    operation,
    payload,
    fn(result : WriteResult) {
      busy(false)
      if rollback_path != "" {
        choice.pending.remove(rollback_path)
      }
      accept(result.snapshot, operation)
      toast(result.notice)
    },
    fail=fn(msg) {
      busy(false)
      report(msg)
      refresh(automatic=true)
    },
  )
}

///|
fn stage(files : Array[Change], adding : Bool, bulk~ : Bool = false) -> Unit {
  let selected = files.filter(f => if adding { f.pending() } else { f.staged() })
  if selected.is_empty() {
    return
  }
  let paths = selected.map(f => f.path)
  let op = if adding { "stage" } else { "unstage" }
  let start = () => write_git(op, { "paths": Json(paths) })
  // 右键暂存目录即使只命中一个新文件，也要核对明确的路径列表。@author liy
  let fresh = selected.filter(is_untracked).length()
  if adding && fresh > 0 && (browsing_artifacts() || bulk) {
    let mut note = if browsing_artifacts() {
      "可能包含构建输出、日志或本机配置。请确认这些文件确实需要加入版本控制。"
    } else {
      "其中有 \{fresh} 个未跟踪文件，确认后会一起添加到 Git。"
    }
    if selected.any(f => f.partial()) {
      note += "部分暂存的文件将先备份原暂存版本，再暂存全部内容。"
    }
    confirm(
      "暂存 \{paths.length()} 个文件？",
      confirm_path(paths.join("\n"), note),
      "确认暂存",
      start,
      danger=browsing_artifacts(),
    )
  } else if selected.any(f => f.partial()) {
    let what = if adding {
      "暂存这些文件的全部内容"
    } else {
      "取消这些文件的全部暂存"
    }
    let note = "清单里有部分暂存的文件。将先备份原暂存版本，再替换这些文件的暂存内容，工作区不变。也可以返回，逐块选择需要的改动。"
    confirm(
      what + "？",
      confirm_path(paths.join("\n"), note),
      "继续",
      start,
      danger=false,
    )
  } else {
    start()
  }
}

///|
/// 筛选不更改本次提交选择。按路径计算差集，避免统计文件夹的折叠状态。
fn filtered_out() -> Map[String, Bool] {
  let hidden : Map[String, Bool] = Map([])
  for f in selected_files() {
    hidden[f.path] = true
  }
  for f in visible_files() {
    hidden.remove(f.path)
  }
  hidden
}

///|
fn range_hint() -> String {
  let count = filtered_out().length()
  if count == 0 {
    return ""
  }
  "<button class='v5-warning' data-action='all-staged'>\{icon("alert")}\{if browsing_artifacts() {"列表外已有"} else {"筛选外还有"}} \{count} 个文件将提交　查看全部</button>"
}

///|
/// 先创建本地提交，再进入有完整目标和待发历史的标准推送流程。失败不能重放提交。
fn commit_then_push(payload : Json) -> Unit {
  repo_wait("提交并推送", "正在创建本地提交…")
  request(
    "commit",
    payload,
    fn(result : WriteResult) {
      busy(false)
      close_dialog()
      accept(result.snapshot, "commit")
      if result.notice.contains("请检查") {
        modal(
          "problem",
          "提交已完成，推送已暂停",
          "<p>\{h(result.notice)}</p>",
        )
        return
      }
      refs.committed = short_id(result.snapshot.head)
      load_refs("push")
    },
    fail=repo_problem,
  )
}

///|
fn submit(push~ : Bool = false) -> Unit {
  if list_tree.picking { return }
  let files = selected_files()
  if files.is_empty() {
    report("请先在目录树中勾选要提交的文件。")
    return
  }
  if app.draft.trim().is_empty() {
    effect("focus", "message")
    report("请填写提交说明")
    return
  }
  let hidden = filtered_out()
  let message = app.draft
  let paths = files.map(f => f.path)
  if !check_list_scope(paths) { return }
  let out = StringBuilder()
  out.write_string(
    "<p>只将勾选内容提交到本地分支 <b>\{h(app.repo.branch)}</b>。\{if push {"提交成功后预览推送，确认后才会发送到远端。"} else {"不会自动推送。"}}</p><pre class='target'>\{h(message)}</pre>",
  )
  out.write_string(commit_notes(paths))
  // 分开提示已排除的暂存文件和未勾选的普通新文件，避免遗漏。
  let left = staged_files().filter(f => !included(f))
  if !left.is_empty() {
    out.write_string(
      "<p class='subtle'>另有 \{left.length()} 个已暂存文件未勾选，将保留在暂存区。</p>",
    )
  }
  let fresh = work.groups.candidates.filter(f => list_allows(f.path) && !included(f))
  if !fresh.is_empty() {
    let names = fresh[:fresh.length().min(3)]
      .map(f => filename(f.path))
      .join("、")
    let suffix = if fresh.length() > 3 { " 等" } else { "" }
    out.write_string(
      "<p class='v5-warning'>还有 \{fresh.length()} 个未跟踪文件不会提交（\{h(names)}\{suffix}）。如需提交，请返回工作区勾选。</p>",
    )
  }
  if !hidden.is_empty() {
    out.write_string(
      "<p class='v5-warning'>含筛选范围外的 \{hidden.length()} 个文件，请核对下方标记。</p>",
    )
  }
  out.write_string(
    "<h3>本次提交 · \{files.length()}</h3><div class='commit-list'>",
  )
  for file in files {
    let extra = (if hidden.contains(file.path) {
        "<em>筛选外</em>"
      } else {
        ""
      }) +
      (if file.partial() {
        "<em>仅已暂存部分</em>"
      } else if is_untracked(file) {
        "<em>提交时添加</em>"
      } else if !file.staged() {
        "<em>工作区</em>"
      } else {
        ""
      })
    out.write_string(
      "<div>\{badge(if is_untracked(file) { "A" } else { file.kind(file.staged()) })}<span>\{h(file.path)}</span>\{extra}</div>",
    )
  }
  out.write_string("</div>")
  confirm(
    "确认本次提交",
    out.to_string(),
    if push {
      "提交并预览推送"
    } else {
      "提交到本地"
    },
    () => {
      if !check_list_scope(paths) { return }
      let all_staged = left.is_empty() && files.all(f => f.staged())
      let payload : Json = {
        "paths": Json(paths),
        "message": Json(message),
        "kind": Json(if all_staged { "index" } else { "selected" }),
      }
      if push {
        commit_then_push(payload)
      } else {
        write_git("commit", payload)
      }
    },
    danger=false,
  )
}

///|
fn restore_file(file : Change, kind : String) -> Unit {
  if read_only() {
    return
  }
  if app.focus == file.path && app.kind == kind && reader.files.is_empty() {
    if app.preview.canRestore {
      confirm_restore(file, current_payload())
    }
    return
  }
  // 非当前行的还原必须取该路径自己的版本标识，不能用正在预览的文件。@author liy
  let token = app.repo.token
  let payload : Json = {
    "path": Json(file.path),
    "kind": Json(kind),
    "oid": Json(app.selected),
    "context": Json(app.context),
  }
  busy(true)
  request(
    "diff",
    payload,
    fn(view : Preview) {
      busy(false)
      if token != app.repo.token || !view.canRestore {
        report("此文件当前无法还原，请重新预览。")
        return
      }
      confirm_restore(file, {
        "path": Json(file.path),
        "kind": Json(kind),
        "oid": Json(app.selected),
        "context": Json(app.context),
        "version": Json(view.version),
      })
    },
    fail=fn(msg) {
      busy(false)
      report(msg)
    },
  )
}

///|
fn confirm_restore(file : Change, payload : Json) -> Unit {
  let (title, note) = if is_past() {
    let version = if file.x == "D" {
      "被删除前的版本"
    } else {
      short_id(app.selected) + " 中的版本"
    }
    (
      "还原历史文件？",
      "将工作区文件替换为" +
      version +
      "。保留暂存区和提交历史。原文件会先备份到恢复记录。",
    )
  } else {
    (
      "丢弃未暂存改动？", "使用暂存区的版本还原这个文件。已暂存部分保留，回滚前的文件可以从恢复记录找回。",
    )
  }
  confirm(title, confirm_path(file.path, note), "确认还原", () => {
    write_git("restore", payload)
  })
}

///|
fn discard_hunk(i : Int32) -> Unit {
  let payload = current_payload(idx=i)
  let msg = "只丢弃第 \{i+1} 个差异块，其他区块和已暂存内容不变。回滚前会备份整个文件。"
  confirm("丢弃此区块？", confirm_path(app.focus, msg), "丢弃区块", () => {
    write_git("dropHunk", payload)
  })
}

///|
fn undo_or_revert(undo : Bool) -> Unit {
  guard revision() is Some(item) else { return }
  let operation = if undo { "undo" } else { "revert" }
  let (title, note, label) = if undo {
    (
      "撤销最近一次提交？", "当前分支将回到上一次提交，原代码保留在暂存区。DiffPine 不会联网检查远端，请确认这条提交从未推送或分享。",
      "确认未共享，撤销",
    )
  } else {
    (
      "创建反向提交？", "将在本地创建一条新提交，抵消这次变更并保留历史。需要干净的工作区，预演发现冲突时会停止。",
      "创建反向提交",
    )
  }
  let description = confirm_path(short_id(item.id) + "  " + item.title, note)
  confirm(title, description, label, () => {
    write_git(operation, { "oid": Json(item.id) })
  })
}

///|
fn recover_file(value : String) -> Unit {
  let parts = value.split("|").to_array()
  if parts.length() != 3 {
    return
  }
  let note = if parts[1] == "index" {
    "只恢复这份暂存版本，保留工作区文件。如果暂存内容或当前提交已变化，将自动停止。"
  } else if parts[1] == "missing" {
    "回滚前此文件不存在。恢复时会备份并移除由 DiffPine 还原的文件。如果已有新改动，将自动停止。"
  } else {
    "将文件恢复到这次回滚之前，暂存区不会改变。如果已有新改动，将自动停止。"
  }
  let ticket = parts[0].to_owned()
  confirm(
    if parts[1] == "index" {
      "恢复原暂存版本？"
    } else {
      "恢复到回滚前？"
    },
    confirm_path(parts[2].to_owned(), note),
    "恢复",
    () => write_git("recover", { "ticket": Json(ticket) }),
  )
}
