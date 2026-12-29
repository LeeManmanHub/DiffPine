///|
/// 远端同步先选目标，再查看 Git 给出的真实预览，确认时只交回一次性票据。@author liy
fn track_choice() -> String {
  if has_upstream() {
    return "<span class='upstream-note'>\{icon("check-circle")} 已关联此上游分支</span>"
  }
  let flag = if refs.track { " checked" } else { "" }
  let note = if refs.list.upstream == "" {
    "将所选分支设为上游，供下次拉取和推送使用"
  } else {
    "替换当前上游 " + refs.list.upstream + "/" + refs.list.target
  }
  "<label><input type='checkbox' id='sync-track'\{flag}>\{h(note)}</label>"
}

///|
fn sync_dialog() -> Unit {
  app.confirm = None
  refs.plan = None
  let push = refs.mode == "push"
  let title = remote_title()
  if refs.list.remotes.is_empty() {
    modal(
      "sync",
      title,
      empty(
        "cloud", "当前项目没有远端", "可先添加远端地址，然后重新打开同步窗口。",
      ),
      footer=button("remotes", "cloud", "管理远端", "", cls="primary"),
    )
    return
  }
  if refs.list.branch == "" || app.repo.head == "" {
    let hint = if app.repo.head == "" {
      "创建首次提交后即可同步。"
    } else {
      "当前为分离 HEAD。请先切到本地分支，或从当前提交新建分支。"
    }
    modal(
      "sync",
      title,
      empty("branch", "还不能同步", hint),
      footer=button("branches", "branch", "查看分支", "", cls="outlined"),
    )
    return
  }
  guard selected_remote() is Some(remote) else { return }
  let out = StringBuilder()
  let endpoint = if push { remote.push } else { remote.fetch }
  let target_label = if push { "目标分支" } else { "来源分支" }
  let glyph = if push { "push" } else { "pull" }
  out.write_string(
    "<div class='sync-target'><small>本地分支</small>\{icon("branch")}<strong>\{h(refs.list.branch)}</strong><code>\{short_id(app.repo.head)}</code></div>",
  )
  out.write_string(
    "<div class='sync-inputs'><label class='ref-label'>远端\{remote_options()}</label><label class='ref-label'>\{target_label}<input id='remote-target' list='remote-hints' type='text' spellcheck='false' autocomplete='off' placeholder='输入或选择分支名' value='\{h(refs.target)}'></label></div>",
  )
  out.write_string("<datalist id='remote-hints'>")
  for item in refs.list.others {
    if item.remote == remote.name {
      out.write_string("<option value='\{h(item.name)}'></option>")
    }
  }
  out.write_string(
    "</datalist><div class='remote-address'>\{icon("cloud")}<span>\{h(endpoint)}</span></div>",
  )
  out.write_string(
    "<div class='track-choice' id='track-choice'>\{track_choice()}</div>",
  )
  if push && remote.blocked != "" {
    out.write_string(
      "<div class='sync-warning'>\{icon("alert")}<p>\{h(remote.blocked)}</p></div>",
    )
  } else {
    let hint = if push {
      "先检查实际推送目标和待发送的提交。确认前不会写入远端。"
    } else {
      "检查更新只获取远端提交。确认前不会改动本地代码。"
    }
    out.write_string("<p class='subtle'>\{hint}</p>")
  }
  let footer = button("dismiss", "", "取消", "", cls="outlined") +
    button(
      "sync-inspect",
      glyph,
      if push {
        "预览推送"
      } else {
        "检查更新"
      },
      "",
      cls="primary",
      off=read_only() || (push && remote.blocked != ""),
    )
  modal("sync", title, out.to_string(), footer~)
}

///|
fn remote_target(text : String) -> Unit {
  refs.target = text
  put("track-choice", track_choice())
}

///|
fn plan_dialog(plan : SyncPlan) -> Unit {
  refs.plan = Some(plan)
  refs.revision = ""
  app.confirm = None
  let push = plan.direction == "push"
  let is_local = plan.direction == "local"
  let remote = if is_local {
    plan.target
  } else {
    plan.remote + "/" + plan.target
  }
  let title = if is_local {
    "本地合并预览"
  } else if push {
    "推送预览"
  } else {
    "拉取预览"
  }
  let out = StringBuilder()
  out.write_string(
    if push {
      ref_route(plan.branch, remote)
    } else {
      ref_route(remote, plan.branch)
    },
  )
  if is_local {
    out.write_string(
      "<p class='subtle'>合入当前分支，来源分支保持不变。此操作不拉取、不推送。</p>",
    )
  } else if selected_remote() is Some(address) {
    let url = if push { address.push } else { address.fetch }
    out.write_string(
      "<div class='remote-address'>\{icon("cloud")}<span>\{h(url)}</span></div>",
    )
  }
  let uncertain = plan.mode == "merge" ||
    plan.mode == "resolve" ||
    plan.mode == "blocked"
  let style = if uncertain { "sync-warning" } else { "sync-hint" }
  let glyph = if uncertain {
    "alert"
  } else if plan.mode == "current" {
    "check-circle"
  } else if push {
    "push"
  } else {
    "pull"
  }
  out.write_string(
    "<div class='\{style}'>\{icon(glyph)}<p>\{h(plan.notice)}</p></div>",
  )
  if plan.track && plan.ticket != "" {
    out.write_string(
      "<p class='subtle'>完成后将关联上游 <strong>\{h(remote)}</strong>。</p>",
    )
  }
  let entries = parse_log(plan.raw)
  if !entries.is_empty() {
    let count = if push { plan.outgoing } else { plan.incoming }
    let label = if plan.mode == "publish" {
      "分支历史"
    } else if push {
      "待推送提交"
    } else if is_local {
      "待合入提交"
    } else {
      "远端新增提交"
    }
    let extra = if count > entries.length() {
      " · 显示最近 \{entries.length()} 条"
    } else {
      ""
    }
    out.write_string(
      "<div class='plan-head'><strong>\{label}</strong><span class='qty'>\{count}</span><small>\{extra}</small>",
    )
    if !push && plan.outgoing > 0 {
      out.write_string(
        "<small class='end'>本地另有 \{plan.outgoing} 条</small>",
      )
    }
    out.write_string("</div><div class='plan-commits'>")
    for item in entries {
      out.write_string(
        "<button class='plan-entry' \{action("plan-commit",item.id)} title='查看改动目录和代码差异'>\{icon("commit")}<span class='truncate'><b title='\{h(item.title)}'>\{h(item.title)}</b><small>\{h(item.author)} · \{h(local_date(item.date))}</small></span><code>\{short_id(item.id)}</code>\{icon("right")}</button>",
      )
    }
    out.write_string("</div>")
  } else if plan.tip != "" {
    out.write_string(
      "<p class='subtle'>\{if is_local {"来源提交"} else {"远端提交"}}　\{short_id(plan.tip)}</p>",
    )
  }
  let mut footer = if is_local {
    button("branch-back", "", "返回分支", "", cls="outlined")
  } else {
    button("sync-back", "", "修改目标", "", cls="outlined")
  }
  if !push &&
    plan.tip != "" &&
    plan.outgoing > 0 &&
    plan.incoming > 0 &&
    !read_only() {
    footer += button(
      "history-rebase",
      "branch",
      "预览变基",
      "改用变基将本地提交重放到目标上",
      data=plan.tip,
      cls="outlined",
    )
  }
  if plan.ticket == "" {
    footer += button("dismiss", "", "完成", "", cls="primary")
  } else {
    let label = if is_local && plan.mode == "pull" {
      "确认快进合并"
    } else if is_local && plan.mode == "merge" {
      "合并并检查暂存区"
    } else {
      action_label(plan.mode)
    }
    app.confirm = Some(() => {
      let wait = if plan.mode == "track" {
        "正在设置上游…"
      } else if push {
        "正在向 " + remote + " 推送已确认的提交…"
      } else {
        "正在应用 " + remote + " 的更新…"
      }
      repo_write("syncApply", { "ticket": Json(plan.ticket) }, label, wait)
    })
    footer += button(
      "confirm",
      if push {
        "push"
      } else if is_local {
        "merge"
      } else {
        "pull"
      },
      label,
      "",
      cls="primary",
    )
  }
  modal("plan", title, out.to_string(), footer~)
}

///|
/// 选择明确的本地来源引用和提交号，复用拉取预演、目录审阅和三栏解决入口。
fn inspect_local(name : String) -> Unit {
  for branch in refs.list.locals {
    if branch.name != name || branch.here || read_only() {
      continue
    }
    repo_wait(
      "本地合并预览",
      "正在检查 " + name + " 与当前分支的改动…",
    )
    request(
      "syncPreview",
      { "kind": "local", "target": Json(name), "oid": Json(branch.oid) },
      fn(data : SyncPlan) {
        busy(false)
        app.repo = data.snapshot
        plan_dialog(data)
      },
      fail=repo_problem,
    )
    return
  }
}

///|
fn inspect_sync() -> Unit {
  guard selected_remote() is Some(remote) else { return }
  refs.target = value("remote-target").trim().to_owned()
  if refs.target == "" {
    report("请填写远端分支名。")
    return
  }
  let args : Json = {
    "remote": Json(remote.name),
    "target": Json(refs.target),
    "version": Json(remote.version),
    "kind": Json(refs.mode),
    "track": Json(refs.track && !has_upstream()),
  }
  let wait = if refs.mode == "push" {
    "正在检查推送目标和提交范围…"
  } else {
    "正在获取远端分支并检查差异…"
  }
  repo_wait(remote_title(), wait)
  request(
    "syncPreview",
    args,
    fn(data : SyncPlan) {
      busy(false)
      // 检查拉取会更新跟踪引用，立即同步快照令牌与领先、落后数量。
      app.repo = data.snapshot
      render_header()
      render_footer()
      plan_dialog(data)
    },
    fail=repo_problem,
  )
}
