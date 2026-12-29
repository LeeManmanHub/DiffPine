///|
/// 本地分支、远端跟踪分支和网络预览的显示模型。@author liy
#derive(@json.FromJson)
struct BranchInfo {
  name : String
  oid : String
  remote : String
  target : String
  subject : String
  delta : String
  here : Bool
  occupied : Bool
}

///|
#derive(@json.FromJson)
struct RemoteInfo {
  name : String
  fetch : String
  push : String
  version : String
  blocked : String
}

///|
#derive(@json.FromJson)
struct BranchList {
  locals : Array[BranchInfo]
  others : Array[BranchInfo]
  remotes : Array[RemoteInfo]
  branch : String
  upstream : String
  target : String
  preferredPush : String
}

///|
#derive(@json.FromJson)
struct SyncPlan {
  snapshot : Snapshot
  ticket : String
  branch : String
  remote : String
  target : String
  direction : String
  mode : String
  notice : String
  raw : String
  tip : String
  incoming : Int32
  outgoing : Int32
  track : Bool
}

///|
struct BranchUI {
  mut list : BranchList
  mut committed : String
  mut mode : String
  mut pane : String
  mut remote : String
  mut target : String
  mut query : String
  mut track : Bool
  mut chosen : BranchInfo?
  mut plan : SyncPlan?
  mut revision : String
  mut serial : Int32
}

///|
let refs : BranchUI = {
  list: {
    locals: [],
    others: [],
    remotes: [],
    branch: "",
    upstream: "",
    target: "",
    preferredPush: "",
  },
  committed: "",
  mode: "branches",
  pane: "local",
  remote: "",
  target: "",
  query: "",
  track: false,
  chosen: None,
  plan: None,
  revision: "",
  serial: 0,
}

///|
/// 仅根据已获取的远端信息展示数量，刷新工作区本身不联网。
fn tracking_count(detail : String, key : String) -> Int32 {
  guard detail.after(" [") is Some(state) else { return 0 }
  guard state.after(key + " ") is Some(s) else { return 0 }
  let value = match s.before(",") {
    Some(part) => part
    None => s.trim_end(chars="]")
  }
  number(value)
}

///|
fn tracking_label(detail : String) -> String {
  if detail == "" {
    return "未设置上游"
  }
  let remote = match detail.before(" [") {
    Some(name) => name.to_owned()
    None => detail
  }
  if detail.has_suffix(" [gone]") {
    return remote + " · 上游已移除"
  }
  let ahead = tracking_count(detail, "ahead")
  let behind = tracking_count(detail, "behind")
  let mut result = remote
  if ahead > 0 {
    result += " · 领先 \{ahead}"
  }
  if behind > 0 {
    result += " · 落后 \{behind}"
  }
  result
}

///|
/// 推送优先遵循仓库单独配置的 pushRemote，然后使用现有上游和 origin。
fn preferred_remote(list : BranchList, mode : String) -> String {
  if mode == "push" && list.remotes.any(r => r.name == list.preferredPush) {
    return list.preferredPush
  }
  if list.remotes.any(r => r.name == list.upstream) {
    return list.upstream
  }
  if list.remotes.any(r => r.name == "origin") {
    return "origin"
  }
  if list.remotes.is_empty() {
    ""
  } else {
    list.remotes[0].name
  }
}

///|
fn default_target(list : BranchList, remote : String) -> String {
  if list.upstream == remote && list.target != "" {
    list.target
  } else {
    list.branch
  }
}

///|
fn selected_remote() -> RemoteInfo? {
  for r in refs.list.remotes {
    if r.name == refs.remote {
      return Some(r)
    }
  }
  None
}

///|
fn remote_options() -> String {
  let out = StringBuilder()
  for item in refs.list.remotes {
    let chosen = if item.name == refs.remote { " selected" } else { "" }
    out.write_string(
      "<option value='\{h(item.name)}'\{chosen}>\{h(item.name)}</option>",
    )
  }
  "<select id='remote-name' aria-label='选择远端'>\{out.to_string()}</select>"
}

///|
fn has_upstream() -> Bool {
  refs.list.upstream == refs.remote && refs.list.target == refs.target
}

///|
fn remote_title() -> String {
  match refs.mode {
    "remotes" => "管理远端"
    "push" =>
      if refs.committed != "" {
        "已提交 " + refs.committed + " · 推送到远端"
      } else {
        "推送到远端"
      }
    "pull" => "拉取远端更新"
    _ => "切换分支"
  }
}

///|
fn action_label(mode : String) -> String {
  match mode {
    "pull" => "确认拉取"
    "push" => "确认推送"
    "publish" => "发布新分支"
    "merge" => "合并并拉取"
    "resolve" => "开始合并并解决冲突"
    "track" => "设置上游"
    _ => "完成"
  }
}

///|
fn repo_wait(title : String, text : String) -> Unit {
  modal("progress", title, "<div class='loading'>\{h(text)}</div>")
  busy(true)
}

///|
fn repo_problem(msg : String) -> Unit {
  busy(false)
  let content = "<div class='sync-warning'>\{icon("alert")}<p>\{h(msg)}</p></div>"
  let retry = refs.mode == "push" && refs.committed != ""
  let primary = if refs.mode == "push" && msg.contains("请先拉取") {
    button(
      "pull",
      "pull",
      "打开拉取窗口",
      "重新核对拉取远端与分支",
      cls="primary",
    )
  } else if retry {
    button("push", "push", "仅重新检查推送", "", cls="primary")
  } else {
    button("reload-repo", "refresh", "刷新工作区", "", cls="primary")
  }
  modal(
    "problem",
    if retry {
      "本地已提交 " + refs.committed + " · 请核对远端状态"
    } else {
      "操作未完成"
    },
    content,
    footer=button("dismiss", "", "关闭", "", cls="outlined") + primary,
  )
}

///|
/// 原生宿主返回结果后再刷新页面，避免让旧标签页保留另一条分支的历史。
fn repo_write(op : String, args : Json, title : String, wait : String) -> Unit {
  repo_wait(title, wait)
  request(
    op,
    args,
    fn(data : WriteResult) {
      busy(false)
      refs.committed = ""
      close_dialog()
      accept(data.snapshot, op)
      if (op == "syncApply" || op == "historyApply" || op == "shelfApply") &&
        merging() {
        merge_queue()
      } else if op == "treeEdit" {
        show_trees()
        toast(data.notice)
      } else if op == "fetch" {
        load_refs("branches", remote=refs.remote)
      } else {
        toast(data.notice)
      }
    },
    fail=repo_problem,
  )
}

///|
fn load_refs(mode : String, remote~ : String = "") -> Unit {
  if app.repo.root == "" {
    return
  }
  if mode != "push" {
    refs.committed = ""
  }
  refs.mode = mode
  refs.query = ""
  refs.chosen = None
  refs.pane = if remote == "" { "local" } else { "remote" }
  repo_wait(remote_title(), "正在读取分支和远端配置…")
  request(
    "branches",
    {},
    fn(data : BranchList) {
      busy(false)
      refs.list = data
      refs.remote = if data.remotes.any(r => r.name == remote) {
        remote
      } else {
        preferred_remote(data, mode)
      }
      refs.target = default_target(data, refs.remote)
      refs.track = data.upstream == ""
      if mode == "remotes" {
        remote_panel()
      } else if mode == "branches" {
        branch_dialog()
      } else {
        sync_dialog()
      }
    },
    fail=repo_problem,
  )
}

///|
fn choose_remote(remote : String) -> Unit {
  refs.remote = remote
  refs.target = default_target(refs.list, remote)
  refs.track = refs.list.upstream == ""
  refs.query = ""
  if refs.mode == "branches" {
    branch_dialog()
  } else {
    sync_dialog()
  }
}
