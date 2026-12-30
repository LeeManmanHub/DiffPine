///|
/// 冲突入口、文件队列和合并提交。所有 Git 操作仍经过原生宿主与版本核验。@author liy
fn conflicts() -> Array[Change] {
  work.conflicts
}

///|
fn merging() -> Bool {
  app.repo.operation != "" || !work.conflicts.is_empty()
}

///|
fn merge_status() -> String {
  let n = conflicts().length()
  if n > 0 {
    return "解决冲突 · \{n}"
  }
  match app.repo.operation {
    "merge" => "完成合并"
    "rebase" => "继续变基"
    "cherry-pick" => "继续拣选"
    "revert" => "继续反向提交"
    "am" => "继续应用补丁"
    _ => "检查暂存内容"
  }
}

///|
fn merge_composer() -> String {
  let hint = if conflicts().is_empty() {
    "所有冲突均已处理，可检查暂存内容。"
  } else {
    "逐个应用结果后，再确认提交。"
  }
  "<div class='merge-info'>\{icon("merge")}<b>\{h(app.repo.state)}</b><small>\{hint}</small></div>" +
  button(
    "conflicts",
    "merge",
    merge_status(),
    "查看合并进度",
    cls="primary commit",
  )
}

///|
fn conflict_landing(file : Change) -> String {
  let open = button(
    "open-conflict",
    "merge",
    "三栏解决冲突",
    "打开三栏合并编辑器",
    cls="primary",
    data=file.path,
  )
  empty(
    "merge", "此文件有合并冲突", "在中间编辑合并结果，确认后只暂存这个文件。",
  ) +
  "<div class='conflict-options'>\{open}\{button("conflicts","list","所有冲突","查看待解决文件",cls="outlined")}</div>"
}

///|
fn conflict_row(item : Change) -> String {
  let label = match item.x + item.y {
    "AA" => "双方新增"
    "DU" | "UD" | "DD" | "UA" | "AU" => "涉及删除或移动"
    _ => "双方修改"
  }
  let path = item.path
  let first = button(
    "take-left",
    "",
    "本地",
    "选择整份本地版本，删除也需确认",
    data=path,
    cls="outlined",
  )
  let other = button(
    "take-right",
    "",
    "传入",
    "选择整份传入版本，删除也需确认",
    data=path,
    cls="outlined",
  )
  let open = button(
    "open-conflict",
    "merge",
    "合并",
    "逐块解决冲突",
    data=path,
    cls="primary",
  )
  "<div class='conflict-row'>\{file_icon(path)}<button class='truncate' title='\{h(path)}' \{action("open-conflict",path)}><b>\{h(filename(path))}</b><small>\{h(draft_title(path))}</small></button><small>\{label}</small>\{first}\{other}\{open}</div>"
}

///|
/// 解决后没有相对 HEAD 差异的文件也会离开待办列表，因此不以暂存数量推算剩余冲突。
fn merge_queue() -> Unit {
  merge_session.file = None
  if !merging() {
    close_dialog()
    return
  }
  let list = make_tree(conflicts(), {}).ordered()
  let out = StringBuilder()
  let title = if list.is_empty() {
    "检查合并结果"
  } else {
    "解决冲突"
  }
  if !list.is_empty() {
    out.write_string(
      "<div class='queue-title'><b>待解决　\{list.length()} 个文件</b>\{button("prepare-simple","merge","批量预填简单冲突","生成合并建议草稿，不写工作区",cls="active")}</div>",
    )
    for f in list {
      out.write_string(conflict_row(f))
    }
  } else {
    out.write_string(
      "<div class='sync-hint'>\{icon("check-circle")}<p>所有冲突均已解决。请核对暂存区，再继续当前操作。</p></div>",
    )
  }
  out.write_string(
    "<div class='v5-row'><b>本轮决策与重复提示</b>" +
    button("audit", "list", "合并结果复查", "", cls="outlined") +
    "</div>",
  )
  let staged = staged_files()
  if !staged.is_empty() {
    out.write_string(
      "<details class='resolved-files'><summary>已暂存的改动 · \{staged.length()}</summary>",
    )
    for file in staged {
      out.write_string("<div>\{badge(file.x)}\{h(file.path)}</div>")
    }
    out.write_string("</details>")
  }
  if app.repo.operation == "rebase" {
    out.write_string(
      "<p class='subtle'>变基时左侧为正在重放的本地提交，右侧为变基目标。</p>",
    )
  }
  let mut footer = ""
  if app.repo.operation != "" && app.repo.operation != "index" {
    footer += button(
      "merge-abort",
      "undo",
      "中止操作",
      "检查中止操作的范围",
      cls="danger-text",
    )
  }
  footer += button(
    "merge-review",
    "box",
    "检查暂存区",
    "查看已暂存的文件",
    cls="outlined",
  )
  if !list.is_empty() {
    footer += button(
      "open-conflict",
      "merge",
      "开始处理",
      "打开第一个冲突文件",
      cls="primary",
      data=list[0].path,
    )
  } else {
    footer += button(
      "merge-finish",
      "commit",
      merge_status(),
      "确认下一步操作",
      cls="primary",
    )
  }
  modal("conflicts", title, out.to_string(), footer~)
}

///|
fn end_merge(abort : Bool) -> Unit {
  let committing = app.repo.operation == "merge" && !abort
  let title = if abort { "确认中止当前操作" } else { merge_status() }
  let files = if abort {
    app.files.filter(f => f.x != "?" && f.y != "?")
  } else {
    staged_files()
  }
  let out = StringBuilder()
  if abort {
    out.write_string(
      "<div class='sync-warning'>\{icon("alert")}<p>将中止当前 Git 操作，放弃本轮处理结果并恢复操作前的分支。下列文件的磁盘内容会先备份，未保存的编辑不会被提交。</p></div>",
    )
  } else if committing {
    out.write_string(
      "<p>将在本地创建合并提交，不会推送。合入版本　<code>\{h(short_id(app.repo.mergeHead))}</code></p>",
    )
    out.write_string(
      "<textarea id='merge-message' aria-label='合并提交说明' placeholder='填写合并提交说明' spellcheck='false'>\{h(app.repo.mergeMessage)}</textarea>",
    )
  } else {
    out.write_string(
      "<p>继续执行当前 Git 操作，使用 Git 准备好的提交说明。后续提交如有冲突，会重新打开冲突列表。</p>",
    )
  }
  out.write_string(
    "<h3>\{if abort { "涉及的已跟踪文件" } else { "全部暂存文件" }} · \{files.length()}</h3><div class='commit-list'>",
  )
  for file in files {
    out.write_string(
      "<div>\{badge(file.kind(true))}<span>\{h(file.path)}</span></div>",
    )
  }
  out.write_string("</div>")
  // Git 继续合并时不能裁剪索引，必须明确说明暂不提交的路径并单独确认。
  let held = files.filter(f => assigned_list(f.path) == hold_name)
  if !abort && !held.is_empty() && app.repo.operation != "index" {
    out.write_string("<div class='dp-warning'>Git 继续操作会包含完整暂存区，其中有 \{held.length()} 个「暂不提交」的文件。\{shelf_paths(held)}<label><input type='checkbox' id='merge-include-held'>本次允许包含这些文件</label></div>")
  }
  let label = if abort {
    "确认中止"
  } else if committing {
    "创建合并提交"
  } else {
    title
  }
  let footer = button("conflicts", "", "返回", "", cls="outlined") +
    button(
      "merge-submit",
      if abort {
        "undo"
      } else {
        "commit"
      },
      label,
      "",
      cls=if abort { "danger" } else { "primary" },
      data=if abort { "abort" } else { "finish" },
    )
  modal("merge-final", title, out.to_string(), footer~)
}

///|
fn submit_merge(abort : Bool) -> Unit {
  let files = if abort {
    app.files.filter(f => f.x != "?" && f.y != "?")
  } else {
    staged_files()
  }
  let message = value("merge-message")
  if !abort && app.repo.operation != "index" {
    if !lists_current() { return }
    if files.any(f => assigned_list(f.path) == hold_name) && !checked("merge-include-held") {
      report("请先核对「暂不提交」文件。Git 继续操作会包含完整暂存区。")
      return
    }
  }
  if !abort && app.repo.operation == "merge" && message.trim().is_empty() {
    report("请填写合并提交说明。")
    return
  }
  let op = if abort { "abortMerge" } else { "finishMerge" }
  busy(true)
  request(
    op,
    { "message": Json(message), "paths": Json(files.map(f => f.path)) },
    fn(result : WriteResult) {
      busy(false)
      close_dialog()
      save(audit_key(app.repo), "")
      accept(result.snapshot, op)
      if merging() {
        merge_queue()
      } else {
        toast(result.notice)
      }
    },
    fail=fn(msg) {
      busy(false)
      report(msg)
    },
  )
}
