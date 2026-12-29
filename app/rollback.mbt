///|
/// 整文件回滚独立于勾选范围。确认只绑定右键路径和当前快照。@author liy
#derive(@json.FromJson)
struct RollbackPreview {
  version : String
  missing : Bool
}

///|
/// 保留本地是每次打开时的默认选项，不继承上一个文件的选择。
fn rollback_submit(remove : Bool) -> String {
  if remove {
    button("confirm", "", "备份并删除", "", cls="danger")
  } else {
    button("confirm", "", "回滚并保留", "", cls="primary")
  }
}

///|
fn rollback_message(file : Change, missing : Bool) -> String {
  match file.rollback_kind() {
    "new" =>
      if missing {
        "本地文件已不存在。将从暂存区取回文件并取消暂存，保留为未跟踪文件。"
      } else if is_untracked(file) {
        "此文件尚未添加到 Git。默认保留本地文件并移出本次提交，仍会显示为未跟踪。"
      } else {
        "将取消新增文件的暂存，默认保留本地内容。未跟踪的文件仍会显示在工作区。"
      }
    "deleted" =>
      if missing {
        "将从最近一次提交恢复此文件，同时撤销该文件的暂存改动。"
      } else {
        "此路径已重新出现同名文件。将先备份本地内容，再用最近一次提交的版本覆盖，并撤销已暂存的删除。"
      }
    _ =>
      "将工作区和暂存区的此文件都恢复到最近一次提交的版本。"
  }
}

///|
fn confirm_rollback(file : Change, view : RollbackPreview) -> Unit {
  let fresh = file.rollback_kind() == "new"
  let optional_delete = fresh && !view.missing
  let title = match file.rollback_kind() {
    "new" => "回滚新增文件？"
    "deleted" => "回滚文件删除？"
    _ => "回滚文件修改？"
  }
  let mut body = confirm_path(file.path, rollback_message(file, view.missing))
  if optional_delete {
    body += "<div class='dp-options rollback-option'><label><input type='checkbox' id='rollback-delete'>同时删除本地文件</label></div><p class='subtle'>勾选后会先备份，再删除此文件。可从「恢复记录」找回。</p>"
  }
  if file.partial() && file.x != "D" {
    body += "<p class='dp-warning'>此文件还有独立的暂存版本，回滚前会单独备份。</p>"
  } else if !fresh && !view.missing && file.x != "D" {
    body += "<p class='subtle'>覆盖前会备份本地文件，可从「恢复记录」找回。</p>"
  }
  let token = app.repo.token
  let root = app.repo.root
  app.confirm = Some(() => {
    let remove = optional_delete && checked("rollback-delete")
    close_dialog()
    if token != app.repo.token || root != app.repo.root {
      report("仓库已变化，请重新确认回滚。")
      return
    }
    write_git(
      "rollback",
      {
        "path": Json(file.path),
        "version": Json(view.version),
        "confirmDelete": Json(remove),
      },
      rollback_path=file.path,
    )
  })
  let submit = if optional_delete {
    "<div id='rollback-submit'>" + rollback_submit(false) + "</div>"
  } else {
    button(
      "confirm",
      "",
      "确认回滚",
      "",
      cls=if fresh { "primary" } else { "danger" },
    )
  }
  modal(
    "rollback",
    title,
    body,
    danger=!fresh,
    footer=button("dismiss", "", "取消", "", cls="outlined") + submit,
  )
}

///|
/// 不复用正在浏览的差异。已暂存、未跟踪和分段文件都要校验完整的磁盘版本。
fn rollback_preview(file : Change) -> Unit {
  if read_only() || is_past() || file.rollback_kind() == "" {
    return
  }
  let epoch = app.epoch
  busy(true)
  request(
    "rollbackPreview",
    { "path": Json(file.path) },
    fn(view : RollbackPreview) {
      busy(false)
      if epoch == app.epoch {
        confirm_rollback(file, view)
      }
    },
    fail=fn(msg) {
      busy(false)
      report(msg)
      refresh(automatic=true)
    },
  )
}
