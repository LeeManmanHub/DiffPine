///|
/// 同步计划只在宿主内保存完整版本和上游配置。界面拿到票据和可展示字段。@author liy
#derive(@json.FromJson, ToJson)
priv struct Plan {
  branch : String
  remote : String
  target : String
  direction : String
  track : Bool
  original : String
  version : String
  previousUpstream : String
  mut mode : String
  mut notice : String
  mut tip : String
  mut incoming : Int32
  mut outgoing : Int32
  mut raw : String
}

///|
fn tracking_name(remote : String, target : String) -> String {
  remote_prefix + remote + "/" + target
}

///|
fn upstream_config(branch : String) -> String raise {
  let cfg = settings()
  let prefix = "branch." + branch + "."
  cfg.all(prefix + "remote") + nul + cfg.all(prefix + "merge")
}

///|
/// 仅更新指定的远端跟踪引用，不隐式改动标签、子模块或 FETCH_HEAD。
fn fetch_heads(remote : String, target : String) -> Unit raise {
  let tracking = tracking_name(remote, target)
  if target != "*" && attempt(["symbolic-ref", "-q", tracking]).code == 0 {
    raise Rejected("目标跟踪引用不是普通分支，已停止。")
  }
  let refspec = "+" + local_prefix + target + ":" + tracking
  let fetched = attempt(
    [
      "fetch", "--no-tags", "--no-prune", "--no-prune-tags", "--no-recurse-submodules",
      "--no-write-fetch-head", "--no-auto-maintenance", "--refmap=", "--", remote,
      refspec,
    ],
    write=true,
    network=true,
  )
  ignore(fetched.require())
}

///|
fn fetch_branches(cmd : Command) -> String raise {
  let remote = require_remote(cmd.remote, cmd.version)
  fetch_heads(remote.name, "*")
  "已获取 " + remote.name + " 的分支信息，本地分支未切换"
}

///|
let log_format = "--format=%H%x00%P%x00%an%x00%at000%x00%s"

///|
fn preview_log(range : String) -> String raise {
  read([
    "log", "-z", "--max-count=10", "--no-notes", "--no-show-signature", log_format,
    range, "--",
  ])
}

///|
fn count_range(range : String) -> Int32 raise {
  @string.parse_int(read(["rev-list", "--count", range, "--"]).trim())
}

///|
/// push --porcelain 返回目标引用及旧、新短哈希。只有唯一匹配的快进、创建、无变化才接受。
fn Plan::push_remote(self : Plan, preview : Bool) -> String raise {
  let args = [
    "-c",
    "remote." + self.remote + ".mirror=false",
    "-c",
    "push.autoSetupRemote=false",
    "push",
    "--porcelain",
    "--no-follow-tags",
    "--recurse-submodules=no",
    "--no-force",
  ]
  if preview {
    args.append(["--dry-run", "--no-verify"])
  }
  let suffix = ":" + local_prefix + self.target
  args.append(["--", self.remote, oid(self.original) + suffix])
  let output = attempt(args, write=true, network=true)
  let records : Array[(String, String)] = []
  for line in lines(output.text) {
    let fields = line.split("\t").to_array()
    if fields.length() == 3 && fields[1].has_suffix(suffix) {
      records.push((fields[0].to_owned(), fields[2].to_owned()))
    }
  }
  if output.code != 0 || records.length() != 1 {
    let detail = records.map(r => r.1).join("\n") + "\n" + output.error
    let problem = host("sanitize", detail.trim().to_owned())
    if problem == "" {
      raise Rejected(
        "远端未确认推送结果，请刷新后再次检查。",
      )
    }
    raise Rejected(problem[:problem.length().min(1500)].to_owned())
  }
  let (flag, summary) = records[0]
  if flag == "*" {
    return ""
  }
  if flag == "=" {
    return self.original
  }
  let ids = summary.split(" ").to_array()[0]
    .split("..")
    .map(s => s.to_owned())
    .to_array()
  if flag != " " ||
    ids.length() != 2 ||
    !hex(ids[0]) ||
    !hex(ids[1]) ||
    !self.original.has_prefix(ids[1]) {
    raise Rejected("无法确认远端的快进状态，请刷新检查。")
  }
  oid(read(["rev-parse", "--verify", ids[0] + "^{commit}"]).trim().to_owned())
}

///|
fn Plan::inspect_push(self : Plan, blocked : String) -> Unit raise {
  if blocked != "" {
    raise Rejected(blocked)
  }
  self.tip = self.push_remote(true)
  if self.tip == self.original {
    self.mode = if self.track { "track" } else { "current" }
    self.notice = "远端已经包含当前提交。"
    return
  }
  let range = if self.tip == "" {
    self.original
  } else {
    oid(self.tip) + ".." + self.original
  }
  self.outgoing = count_range(range)
  self.raw = preview_log(range)
  if self.tip == "" {
    self.mode = "publish"
    self.notice = "将在远端创建新分支。下方列出当前分支可达的提交，不代表要重新上传全部对象。"
  } else {
    self.mode = "push"
    self.notice = "只推送所列范围内的提交，不包含未提交或仅暂存的改动。"
  }
}

///|
/// 同一条预演路径覆盖本地合入和远端拉取。冲突预演只写 Git 对象，不动索引。
fn Plan::inspect_incoming(self : Plan, cmd : Command) -> Unit raise {
  let is_local = self.direction == "local"
  let range = self.original + ".." + self.tip
  self.incoming = count_range(range)
  self.outgoing = count_range(self.tip + ".." + self.original)
  if self.incoming == 0 {
    self.mode = if self.track { "track" } else { "current" }
    self.notice = if is_local {
      "当前分支已包含所选本地分支的全部提交。"
    } else if self.outgoing == 0 {
      "本地和远端已经同步。"
    } else {
      "本地已经包含远端所有提交，可以直接推送。"
    }
    return
  }
  self.raw = preview_log(range)
  if self.outgoing == 0 {
    self.mode = "pull"
    self.notice = if is_local {
      "可快进合并到当前分支，不切换分支，不创建额外提交。"
    } else {
      "可以快进更新，不产生新的合并提交。"
    }
    check_overlap(cmd, self.tip) catch {
      Rejected(message) => {
        self.mode = "blocked"
        self.notice = message
      }
      other => raise other
    }
    return
  }
  if cmd.raw != "" {
    self.mode = "blocked"
    self.notice = "双方都有新提交。请先处理本地改动，再预演合并。"
    return
  }
  if attempt(["merge-base", self.original, self.tip]).code != 0 {
    self.mode = "blocked"
    self.notice = "未找到共同祖先，请检查分支，或补全浅克隆历史。"
    return
  }
  let trial = attempt(
    ["merge-tree", "--write-tree", "--name-only", self.original, self.tip],
    write=true,
  )
  if trial.code == 1 {
    let paths = lines(trial.text.split("\n\n").to_array()[0].to_owned())
      .iter()
      .drop(1)
      .take(5)
      .to_array()
    self.mode = "resolve"
    self.notice = "预演发现冲突。确认后进入合并状态，逐个解决冲突，再单独确认提交。\n" +
      paths.join("\n")
    return
  }
  ignore(trial.require())
  self.mode = "merge"
  self.notice = if is_local {
    "两个分支都有新提交。预演未发现冲突，合并后先检查暂存内容，再确认创建合并提交。"
  } else {
    "本地和远端都有新提交。预演没有发现冲突，确认后会在本地创建合并提交，保留双方历史。"
  }
}

///|
fn inspect_sync(cmd : Command) -> Plan raise {
  let is_local = cmd.kind == "local"
  let blocked = if is_local {
    ""
  } else {
    require_remote(cmd.remote, cmd.version).blocked
  }
  let branch = current_branch()
  if branch == "" || cmd.head == "" {
    raise Rejected("请先切换到本地分支并创建首次提交。")
  }
  let plan : Plan = {
    branch,
    original: oid(cmd.head),
    version: if is_local {
      ""
    } else {
      cmd.version
    },
    remote: if is_local {
      ""
    } else {
      cmd.remote
    },
    direction: cmd.kind,
    target: check_branch(cmd.target),
    previousUpstream: if is_local {
      ""
    } else {
      upstream_config(branch)
    },
    track: !is_local && cmd.track,
    tip: "",
    mode: "",
    notice: "",
    incoming: 0,
    outgoing: 0,
    raw: "",
  }
  match cmd.kind {
    "push" => plan.inspect_push(blocked)
    "local" | "pull" => {
      let reference = if is_local {
        if branch == plan.target {
          raise Rejected("请选择另一个本地分支。")
        }
        local_prefix + plan.target
      } else {
        fetch_heads(plan.remote, plan.target)
        tracking_name(plan.remote, plan.target)
      }
      plan.tip = oid(
        read(["rev-parse", "--verify", reference + "^{commit}"])
        .trim()
        .to_owned(),
      )
      if is_local && plan.tip != cmd.oid {
        raise Rejected(invalid_plan)
      }
      plan.inspect_incoming(cmd)
    }
    _ => raise Rejected("同步类型无效。")
  }
  plan
}
