///|
/// 三栏编辑器的 WebView2 接口。编辑器只管理文本和选择，写盘时由 MoonBit 提交快照版本。@author liy
extern "js" fn mount_merge_editor(
  text : String,
  send : (String, String) -> Unit,
) -> Unit =
  #| (text, send) => window.diffpineMerge.open(JSON.parse(text), send)

///|
extern "js" fn merge_command(key : String) -> Unit =
  #| key => window.diffpineMerge.command(key)

///|
extern "js" fn merge_content(kind : String) -> String =
  #| kind => window.diffpineMerge.data(kind)

///|
extern "js" fn destroy_merge_editor() -> Unit =
  #| () => window.diffpineMerge?.destroy()

///|
extern "js" fn merge_error(text : String) -> Unit =
  #| text => window.diffpineMerge.failure(text)

///|
struct ActiveMerge {
  mut file : ConflictFile?
}

///|
let merge_session : ActiveMerge = { file: None, }

///|
#derive(@json.FromJson)
struct DraftSaved {
  notice : String
}

///|
fn compare_file(data : ConflictFile) -> Array[MergeBlock] {
  merge_blocks(
    data.ancestor,
    data.left,
    data.right,
    data.leftEdits,
    data.rightEdits,
    force=!data.leftExists || !data.rightExists || !data.baseExists,
  )
}

///|
fn open_conflict(path : String, side~ : String = "") -> Unit {
  if !conflicts().any(f => f.path == path) {
    return
  }
  repo_wait("准备合并", "正在比较 " + path + " 的三个版本…")
  request(
    "conflict",
    { "path": Json(path) },
    fn(data : ConflictFile) {
      busy(false)
      merge_session.file = Some(data)
      if side != "" {
        accept_file_side(data, side)
        return
      }
      if !data.text {
        let footer = button("conflicts", "", "返回", "", cls="outlined") +
          button(
            "take-left",
            "",
            if data.leftExists {
              "采用本地"
            } else {
              "按本地删除"
            },
            "",
            data=path,
            cls="outlined",
          ) +
          button(
            "take-right",
            "",
            if data.rightExists {
              "采用传入"
            } else {
              "按传入删除"
            },
            "",
            data=path,
            cls="primary",
          )
        modal(
          "binary-conflict",
          "选择完整版本",
          confirm_path(path, data.note),
          footer~,
        )
        return
      }
      let pieces = compare_file(data)
      if data.draft != "" {
        draft_batch.created[path] = "已有草稿"
      } else {
        draft_batch.created.remove(path)
      }
      let payload : Json = {
        "doc": Json(data),
        "pieces": Json(pieces),
        "remaining": Json(conflicts().length()),
        "operation": Json(app.repo.operation),
        "dark": Json(app.dark),
      }
      modal("merge-editor", "三栏解决冲突", "<div id='merge-root'></div>")
      mount_merge_editor(payload.stringify(), event)
    },
    fail=repo_problem,
  )
}

///|
fn accept_file_side(file : ConflictFile, side : String) -> Unit {
  let left = side == "left"
  let remove = if left { !file.leftExists } else { !file.rightExists }
  let name = if left { "本地" } else { "传入" }
  let title = if remove {
    "确认删除文件"
  } else {
    "整份采用" + name + "版本"
  }
  let description = if remove {
    name +
    "一侧没有此文件。确认后将备份并删除工作区文件，同时暂存删除结果。"
  } else {
    "将覆盖整个文件，包括另一侧的非冲突改动。原文件会备份，结果会暂存，不会自动提交。"
  }
  let footer = button("conflicts", "", "返回", "", cls="outlined") +
    button(
      "merge-apply",
      "",
      if remove {
        "确认删除并暂存"
      } else {
        "确认采用并暂存"
      },
      "",
      cls=if remove { "danger" } else { "primary" },
      data=side + "-list",
    )
  modal("choose-side", title, confirm_path(file.path, description), footer~)
}

///|
fn merge_failed(msg : String) -> Unit {
  busy(false)
  if app.dialog == "merge-editor" {
    merge_error(msg)
  } else {
    report(msg)
  }
}

///|
fn save_merge_draft() -> Unit {
  guard merge_session.file is Some(file) else { return }
  if app.dialog != "merge-editor" {
    return
  }
  let text = merge_content("draft")
  busy(true)
  request(
    "saveDraft",
    {
      "path": Json(file.path),
      "version": Json(file.version),
      "message": Json(text),
    },
    fn(data : DraftSaved) {
      busy(false)
      merge_session.file = None
      draft_batch.created[file.path] = "已存草稿"
      merge_queue()
      toast(data.notice)
    },
    fail=merge_failed,
  )
}

///|
/// 应用只处理一条路径。关闭后重读状态，依据新快照打开下一个尚未解决的文件。
fn apply_merge(command : String) -> Unit {
  guard merge_session.file is Some(file) else { return }
  if app.dialog != "merge-editor" && app.dialog != "choose-side" {
    return
  }
  let kind = if command.has_prefix("left-") {
    "left"
  } else if command.has_prefix("right-") {
    "right"
  } else {
    "manual"
  }
  let deletion = (kind == "left" && !file.leftExists) ||
    (kind == "right" && !file.rightExists)
  let text = if kind == "manual" { merge_content("result") } else { "" }
  let audit = audit_entries(
    kind,
    if kind == "left" {
      file.left
    } else if kind == "right" {
      file.right
    } else {
      text
    },
    if kind == "manual" {
      merge_content("draft")
    } else {
      ""
    },
  )
  let args : Json = {
    "path": Json(file.path),
    "version": Json(file.version),
    "kind": Json(kind),
    "message": Json(text),
    "confirmDelete": Json(deletion),
  }
  busy(true)
  request(
    "resolve",
    args,
    fn(result : WriteResult) {
      busy(false)
      close_dialog()
      merge_session.file = None
      draft_batch.created.remove(file.path)
      record_audit(file.path, audit, result.snapshot)
      accept(result.snapshot, "resolve")
      let rest = make_tree(conflicts(), {}).ordered()
      if command.has_suffix("-next") && !rest.is_empty() {
        open_conflict(rest[0].path)
      } else if merging() {
        merge_queue()
      } else {
        toast(result.notice)
      }
    },
    fail=merge_failed,
  )
}
