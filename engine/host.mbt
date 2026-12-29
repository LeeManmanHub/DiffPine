///|
/// 本机调用只接受宿主筛选的意图。Git 命令、选项和执行顺序由 MoonBit 构造。@author liy
#borrow(name, data)
extern "C" fn invoke(name : String, data : String) -> String = "diffpine_host"

///|
priv suberror Rejected {
  Rejected(String)
}

///|
let stale = "项目已经改变。请刷新后重新检查文件，再执行操作。"

///|
let invalid_plan = "本次同步预览已失效，请重新检查远端。"

///|
fn host(name : String, data : String) -> String raise {
  let response = invoke(name, data)
  guard response.length() > 0 else {
    raise Rejected("本机组件没有返回结果。")
  }
  let message = response[1:].to_owned()
  if !response.has_prefix("+") {
    raise Rejected(message)
  }
  message
}

///|
fn digest(text : String) -> String raise {
  host("digest", text)
}

///|
fn read(args : Array[String]) -> String raise {
  host("read", Json(args).stringify())
}

///|
fn write(args : Array[String], input~ : String = "") -> Unit raise {
  ignore(
    host(
      "write",
      ({ "args": Json(args), "input": Json(input) } : Json).stringify(),
    ),
  )
}

///|
/// 非零退出码在引用不存在、预演冲突等场景有明确含义，只有调用方显式接受才放行。
#derive(@json.FromJson)
priv struct Outcome {
  code : Int32
  text : String
  error : String
}

///|
fn Outcome::require(self : Outcome, allow~ : Int32 = 0) -> String raise {
  if self.code != 0 && self.code != allow {
    raise Rejected(self.error)
  }
  self.text
}

///|
fn attempt(
  args : Array[String],
  write~ : Bool = false,
  network~ : Bool = false,
) -> Outcome raise {
  let result = host(
    "attempt",
    (
      { "args": Json(args), "write": Json(write), "network": Json(network) } :
      Json).stringify(),
  )
  @json.from_json(@json.parse(result))
}

///|
fn verify(merge~ : Bool = false) -> Unit raise {
  ignore(host(if merge { "verifyMerge" } else { "verify" }, ""))
}

///|
fn hex(value : String) -> Bool {
  value.length() > 0 &&
  value.iter().all(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))
}

///|
fn oid(value : String) -> String raise {
  if (value.length() != 40 && value.length() != 64) || !hex(value) {
    raise Rejected("提交编号不完整。")
  }
  value
}

///|
fn head() -> String raise {
  attempt(["rev-parse", "--verify", "--quiet", "HEAD"])
  .require(allow=1)
  .trim()
  .to_owned()
}

///|
fn lines(text : String) -> Array[String] {
  text
  .split("\n")
  .filter(s => !s.is_empty())
  .map(s => s.trim_end(chars="\r").to_owned())
  .to_array()
}

///|
/// 不把客户端提供的同步计划、版本或命令回传给执行端。plan 始终来自受信宿主的一次性票据。
#derive(@json.FromJson)
priv struct Command {
  action : String
  head : String
  branch : String
  raw : String
  kind : String
  remote : String
  target : String
  source : String
  oid : String
  version : String
  track : Bool
  confirmDelete : Bool
  path : String
  paths : Array[String]
  message : String
  query : String
  skip : Int32
  operation : String
  mergeHead : String
  plan : String
}

///|
fn Command::execute(self : Command) -> String raise {
  match self.action {
    "trees" => Json(worktrees()).stringify()
    "treeEdit" => manage_tree(self)
    "shelves" => list_shelves()
    "shelfFiles" => shelf_files(self.oid)
    "shelfSave" => save_shelf(self)
    "shelfApply" => restore_shelf(self)
    "remoteEdit" => edit_remote(self)
    "branches" => Json(branches()).stringify()
    "switch" => switch_branch(self)
    "fetch" => fetch_branches(self)
    "syncPreview" => Json(inspect_sync(self)).stringify()
    "syncApply" => apply_sync(self)
    "ignorePath" => ignore_path(self)
    "rollbackPreview" | "rollback" => rollback_file(self)
    "stage" | "unstage" => select_files(self)
    "planPreview" if self.kind == "plan" => commit_selection(self)
    "commit" if self.kind == "selected" || self.kind == "plan" =>
      commit_selection(self)
    "commit" => commit(self, false)
    "undo" => undo(self)
    "revert" => revert(self)
    "finishMerge" => finish_merge(self)
    "historyPreview" | "historyApply" => history_operation(self)
    "compare" => compare_revisions(self)
    "graph" => history_graph(self)
    "revisionInfo" => revision_info(self)
    "historyRefs" => history_refs()
    "log" => history(self)
    _ => raise Rejected("未知操作。")
  }
}

///|
/// 成功与拒绝用首字符区分，错误在本机边界转回可显示的提示。
pub fn dispatch(input : String) -> String {
  try "+" + parse_input(@json.parse(input)) catch {
    Rejected(message) => "-" + message
    _ => "-无法解析本机 Git 数据，请刷新后重试。"
  }
}

///|
/// 宿主已刷新仓库。仅用快照里仍可忽略的项生成规则，拒绝前端传入任意文件内容。@author liy
fn ignore_path(cmd : Command) -> String raise {
  let folder = cmd.kind == "folder"
  guard folder || cmd.kind == "file" else { raise Rejected(stale) }
  guard @gitcore.ignore_rule(cmd.path, folder) is Some(rule) else {
    raise Rejected("无法为这个路径生成忽略规则。")
  }
  let files = parse_status(cmd.raw)
  guard files.any(f => @gitcore.ignore_matches(f, cmd.path, folder)) else {
    raise Rejected(stale)
  }
  if files.any(f => {
      f.path.to_lower() == ".gitignore" && (f.x == "D" || f.y == "D")
    }) {
    raise Rejected(
      "根目录的 .gitignore 正在删除，请先处理该改动。",
    )
  }
  host("appendIgnore", rule)
}
