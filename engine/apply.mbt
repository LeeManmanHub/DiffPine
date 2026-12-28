///|
/// 应用一次性同步计划。写入依据始终为预演时显示的完整对象 ID。@author liy
fn Plan::set_tracking(self : Plan, note : String) -> String raise {
  if !self.track {
    return note
  }
  if current_branch() != self.branch ||
    upstream_config(self.branch) != self.previousUpstream {
    return note + "。分支配置有变化，未更改上游。"
  }
  let name = tracking_name(self.remote, self.target)
  let changed = attempt(
    ["branch", "--set-upstream-to=" + name, "--", self.branch],
    write=true,
  )
  if changed.code != 0 {
    return note + "。未能设置上游，请检查远端的 fetch 映射。"
  }
  note + "，已设置上游 " + self.remote + "/" + self.target
}

///|
/// 发生冲突时推迟建立上游，合并提交已成功后不能把配置失败误报为提交失败。
fn after_merge(cmd : Command, note : String) -> String {
  try {
    if cmd.plan == "" {
      return note
    }
    let plan : Plan = @json.from_json(@json.parse(cmd.plan))
    if plan.original != cmd.head || plan.tip != cmd.mergeHead || !plan.track {
      return note
    }
    ignore(require_remote(plan.remote, plan.version))
    plan.set_tracking(note)
  } catch {
    _ => note + "。上游配置发生变化，未重新关联。"
  }
}

///|
fn apply_sync(cmd : Command) -> String raise {
  let plan : Plan = @json.from_json(@json.parse(cmd.plan))
  if current_branch() != plan.branch ||
    cmd.head != plan.original ||
    (
      plan.direction != "local" &&
      upstream_config(plan.branch) != plan.previousUpstream
    ) {
    raise Rejected(invalid_plan)
  }
  if plan.direction == "local" {
    return plan.apply_incoming(cmd, local_prefix + plan.target)
  }
  let remote = require_remote(plan.remote, plan.version)
  let tracking = tracking_name(plan.remote, plan.target)
  if plan.direction == "push" &&
    (remote.blocked != "" || plan.push_remote(true) != plan.tip) {
    raise Rejected(invalid_plan)
  }
  if plan.mode == "track" {
    if plan.direction == "push" {
      let cached = attempt(["rev-parse", "--verify", "--quiet", tracking]).require(
        allow=1,
      )
      if cached.trim() != plan.tip[:] {
        fetch_heads(plan.remote, plan.target)
      }
    }
    if read(["rev-parse", "--verify", tracking]).trim() != plan.tip[:] ||
      head() != plan.original {
      raise Rejected(invalid_plan)
    }
    return plan.set_tracking("无需传输新提交")
  }
  if plan.direction == "push" {
    verify()
    ignore(require_remote(plan.remote, plan.version))
    ignore(plan.push_remote(false))
    return plan.set_tracking("已推送到 " + plan.remote + "/" + plan.target)
  }
  plan.apply_incoming(cmd, tracking)
}

///|
fn has_unmerged() -> Bool raise {
  read(["ls-files", "--unmerged", "-z"]) != ""
}

///|
fn Plan::apply_incoming(
  self : Plan,
  cmd : Command,
  reference : String,
) -> String raise {
  if read(["rev-parse", "--verify", reference]).trim() != self.tip[:] {
    raise Rejected(invalid_plan)
  }
  let is_local = self.direction == "local"
  let source = if is_local {
    self.target
  } else {
    self.remote + "/" + self.target
  }
  let resolving = self.mode == "resolve"
  let merge = self.mode == "merge" || resolving
  if merge && cmd.raw != "" {
    raise Rejected(stale)
  }
  if !merge {
    check_overlap(cmd, self.tip)
  }
  verify()
  let args = [
    "-c",
    "branch." + self.branch + ".mergeOptions=",
    "-c",
    "submodule.recurse=false",
    "merge",
    if merge {
      "--no-ff"
    } else {
      "--ff-only"
    },
    "--no-edit",
    "--no-autostash",
    "--no-overwrite-ignore",
    "--no-stat",
  ]
  if merge {
    args.append(["-m", "Merge " + source + " into " + self.branch])
  }
  let review = resolving || (is_local && merge)
  if review {
    args.push("--no-commit")
  }
  args.push(oid(self.tip))
  if review {
    let result = attempt(args, write=true)
    let merging = host("mergeHead", "")
    if result.code != 0 &&
      !(result.code == 1 && merging == self.tip && has_unmerged()) {
      ignore(result.require())
    }
    if merging != self.tip {
      raise Rejected("合并状态已变化，请刷新核对。")
    }
    ignore(host("remember", ""))
    return "已进入合并，尚未提交"
  }
  write(args)
  if is_local {
    return "已快进合并本地分支 " + source + "，未推送"
  }
  self.set_tracking(
    if merge {
      "已合并远端改动并保留双方历史"
    } else {
      "已拉取 " + self.incoming.to_string() + " 条提交"
    },
  )
}
