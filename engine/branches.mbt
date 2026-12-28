///|
/// 分支清单与检出策略。区分同名的标签、本地分支以及多级远端。@author liy
using @gitcore {nul, parse_status}

///|
let local_prefix = "refs/heads/"

///|
let remote_prefix = "refs/remotes/"

///|
#derive(ToJson)
priv struct Branch {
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
#derive(ToJson)
priv struct Remote {
  name : String
  fetch : String
  push : String
  version : String
  blocked : String
}

///|
#derive(ToJson)
priv struct Branches {
  locals : Array[Branch]
  others : Array[Branch]
  remotes : Array[Remote]
  branch : String
  upstream : String
  target : String
  preferredPush : String
}

///|
/// 配置值可以含换行，同一个远端也可以配置多个 fetch 映射。
priv struct Settings {
  values : Map[String, Array[String]]
}

///|
fn settings() -> Settings raise {
  let pattern = "^(remote\\.pushdefault|branch\\..*\\.(merge|remote|pushremote)|remote\\..*\\.(mirror|fetch))$"
  let raw = attempt(["config", "--null", "--get-regexp", pattern]).require(
    allow=1,
  )
  let values : Map[String, Array[String]] = Map([])
  for piece in raw.split(nul) {
    if piece.is_empty() {
      continue
    }
    let (key, value) = match piece.split_once("\n") {
      Some((key, value)) => (key.to_owned(), value.to_owned())
      None => (piece.to_owned(), "true")
    }
    match values.get(key) {
      None => values[key] = [value]
      Some(items) => items.push(value)
    }
  }
  { values, }
}

///|
fn Settings::get(self : Settings, key : String) -> String {
  match self.values.get(key) {
    Some(values) => values[values.length() - 1]
    None => ""
  }
}

///|
fn Settings::all(self : Settings, key : String) -> String {
  self.values.get(key).unwrap_or([]).join(nul)
}

///|
fn control_char(text : String) -> Bool {
  text
  .iter()
  .any(c => c.to_int() < 32 || (c.to_int() >= 127 && c.to_int() <= 159))
}

///|
fn remote_names() -> Array[String] raise {
  let names : Array[String] = []
  for name in lines(read(["remote"])) {
    if name == "" ||
      name == "." ||
      name.has_prefix("-") ||
      name.has_prefix("/") ||
      name.contains(":") ||
      name.contains("\\") ||
      name.contains("..") ||
      control_char(name) ||
      names.contains(name) {
      continue
    }
    names.push(name)
  }
  names.sort_by((a, b) => b.length().compare(a.length()))
  names
}

///|
/// 版本标记包括完整地址、镜像开关和 fetch 映射，界面只收到脱敏地址。
fn describe_remote(name : String, config : Settings) -> Remote raise {
  let fetch = lines(read(["remote", "get-url", "--all", "--", name]))
  let push = lines(read(["remote", "get-url", "--push", "--all", "--", name]))
  guard fetch.length() > 0 else {
    raise Rejected("远端没有可用的拉取地址。")
  }
  let prefix = "remote." + name + "."
  let mirror = if config.get(prefix + "mirror") == "" {
    ""
  } else {
    read(["config", "--bool", "--get", prefix + "mirror"]).trim().to_owned()
  }
  let blocked = if mirror == "true" {
    "镜像远端可能改写其他分支，已禁止从此处推送。"
  } else if push.length() != 1 {
    "该远端有多个推送地址，请先在 Git 配置中明确唯一目标。"
  } else {
    ""
  }
  let version = digest(
    [
      name,
      fetch.join("\n"),
      push.join("\n"),
      mirror,
      config.all(prefix + "fetch"),
    ].join(nul),
  )
  {
    name,
    fetch: host("display", fetch[0]),
    push: if push.is_empty() {
      ""
    } else {
      host("display", push[0])
    },
    blocked,
    version,
  }
}

///|
fn require_remote(name : String, version : String) -> Remote raise {
  if !remote_names().contains(name) {
    raise Rejected("请从当前仓库已配置的远端中选择。")
  }
  let remote = describe_remote(name, settings())
  if remote.version != version {
    raise Rejected("远端配置已变化，请重新打开同步窗口。")
  }
  remote
}

///|
fn local_name(full : String) -> String {
  if full.has_prefix(local_prefix) {
    full[local_prefix.length():].to_owned()
  } else {
    ""
  }
}

///|
fn current_branch() -> String raise {
  local_name(
    attempt(["symbolic-ref", "--quiet", "HEAD"])
    .require(allow=1)
    .trim_end(chars="\r\n")
    .to_owned(),
  )
}

///|
fn branches() -> Branches raise {
  let branch = current_branch()
  let names = remote_names()
  let cfg : Settings = if names.is_empty() {
    { values: Map([]), }
  } else {
    settings()
  }
  let remotes = names.map(n => describe_remote(n, cfg))
  remotes.sort_by((a, b) => a.name.to_lower().compare(b.name.to_lower()))
  let prefix = "branch." + branch + "."
  let push = cfg.get(prefix + "pushremote")
  let preferred = if push == "" { cfg.get("remote.pushdefault") } else { push }
  let list : Branches = {
    locals: [],
    others: [],
    remotes,
    branch,
    upstream: if branch == "" {
      ""
    } else {
      cfg.get(prefix + "remote")
    },
    target: if branch == "" {
      ""
    } else {
      local_name(cfg.get(prefix + "merge"))
    },
    preferredPush: if branch != "" && names.contains(preferred) {
      preferred
    } else {
      ""
    },
  }
  let format = "%(refname)%00%(objectname)%00%(symref)%00%(upstream:remotename)%00%(upstream:remoteref)%00%(worktreepath)%00%(subject)%00%(upstream:track)"
  let raw = read([
    "for-each-ref",
    "--sort=-committerdate",
    "--format=" + format,
    local_prefix,
    remote_prefix,
  ])
  for line in lines(raw) {
    let parts = line.split(nul).map(s => s.to_owned()).to_array()
    if parts.length() != 8 || parts[2] != "" {
      continue
    }
    let reference = parts[0]
    let item : Branch = {
      name: "",
      oid: parts[1],
      subject: parts[6],
      delta: parts[7],
      remote: "",
      target: "",
      here: false,
      occupied: false,
    }
    if reference.has_prefix(local_prefix) {
      let name = local_name(reference)
      let here = name == branch
      list.locals.push({
        ..item,
        name,
        here,
        occupied: !here && parts[5] != "",
        remote: parts[3],
        target: local_name(parts[4]),
      })
    } else if reference.has_prefix(remote_prefix) {
      let short = reference[remote_prefix.length():].to_owned()
      for remote in names {
        if short.has_prefix(remote + "/") {
          let name = short[remote.length() + 1:].to_owned()
          if name != "HEAD" {
            list.others.push({ ..item, name, remote, })
          }
          break
        }
      }
    }
  }
  list
}

///|
/// 仅允许通过 Git 检查且原样返回的简称，拒绝会被 Git 展开的回退语法。
fn check_branch(name : String) -> String raise {
  if name.trim().is_empty() ||
    name.has_prefix("-") ||
    name.has_prefix("refs/") ||
    name.contains("@{") ||
    name == "@" ||
    name.to_upper() == "HEAD" ||
    control_char(name) ||
    name.length() > 1024 {
    raise Rejected(
      "请输入有效的分支简称，例如 feature/order-list。",
    )
  }
  let checked = attempt(["check-ref-format", "--branch", name])
  if checked.code != 0 || checked.text.trim_end(chars="\r\n") != name[:] {
    raise Rejected(
      "分支名称无效，不能包含空格、连续的点或 Git 保留符号。",
    )
  }
  name
}

///|
/// Windows 下大小写不同的路径也视为重叠，重命名前后的路径都要保护。
fn check_overlap(cmd : Command, next : String) -> Unit raise {
  if cmd.raw == "" {
    return
  }
  if cmd.head == "" {
    raise Rejected("请先处理尚未提交的初始文件。")
  }
  let paths_here : Map[String, Bool] = Map([])
  for file in parse_status(cmd.raw) {
    paths_here[file.path.to_upper()] = true
    if file.old != "" && (file.x == "R" || file.y == "R") {
      paths_here[file.old.to_upper()] = true
    }
  }
  let paths = read([
    "diff",
    "--no-ext-diff",
    "--no-textconv",
    "--name-only",
    "-z",
    "--no-renames",
    cmd.head,
    oid(next),
    "--",
  ])
  for path in paths.split(nul) {
    if paths_here.contains(path.to_owned().to_upper()) {
      raise Rejected(
        "目标版本也修改了 " +
        path.to_owned() +
        "，已保留本地改动。请先提交或处理该文件。",
      )
    }
  }
}

///|
fn switch_branch(cmd : Command) -> String raise {
  let target = check_branch(cmd.target)
  let list = branches()
  if list.branch == target {
    raise Rejected("已经位于该分支。")
  }
  let args = [
    "switch", "--no-guess", "--no-merge", "--no-overwrite-ignore", "--no-recurse-submodules",
  ]
  let next = if cmd.kind == "local" {
    guard list.locals.iter().find_first(b => b.name == target) is Some(item) &&
      item.oid == cmd.oid else {
      raise Rejected("目标分支已变化，请刷新后重新选择。")
    }
    if item.occupied {
      raise Rejected("该分支已在另一个工作树中检出。")
    }
    args.append(["--", target])
    item.oid
  } else {
    if list.locals.any(b => b.name.to_upper() == target.to_upper()) {
      raise Rejected(
        "本地已存在同名分支，请直接切换或选择其他名称。",
      )
    }
    if cmd.kind == "remote" {
      guard list.others
        .iter()
        .find_first(b => b.name == cmd.source && b.remote == cmd.remote)
        is Some(origin) &&
        origin.oid == cmd.oid else {
        raise Rejected("远端跟踪分支已变化，请重新选择。")
      }
      args.append([
        "--track=direct",
        "-c",
        target,
        "--",
        remote_prefix + origin.remote + "/" + origin.name,
      ])
      origin.oid
    } else if cmd.kind == "new" && cmd.head != "" && cmd.head == cmd.oid {
      args.append(["--no-track", "-c", target, "--", cmd.head])
      cmd.head
    } else {
      raise Rejected("请从有效的提交或分支创建。")
    }
  }
  if next != cmd.head {
    check_overlap(cmd, next)
  }
  verify()
  write(args)
  "已切换到 " + target
}
