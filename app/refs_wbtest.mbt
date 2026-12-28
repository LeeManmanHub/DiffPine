///|
/// 远端跟踪状态、推送默认值与分支隔离的回归样例。@author liy
test "translate tracking state from git porcelain" {
  let both = "origin/功能 [ahead 12, behind 3]"
  assert_eq(tracking_count(both, "ahead"), 12)
  assert_eq(tracking_count(both, "behind"), 3)
  assert_eq(tracking_label(both), "origin/功能 · 领先 12 · 落后 3")
  assert_eq(
    tracking_label("team/release [behind 1]"),
    "team/release · 落后 1",
  )
  assert_eq(tracking_label("team/main [ahead 7]"), "team/main · 领先 7")
  assert_eq(
    tracking_label("origin/main [gone]"),
    "origin/main · 上游已移除",
  )
  assert_eq(tracking_label(""), "未设置上游")
  assert_eq(tracking_label("origin/ahead"), "origin/ahead")
}

///|
test "triangular network keeps fetch and push targets distinct" {
  let list : BranchList = {
    locals: [],
    others: [],
    remotes: ["fork", "team", "origin"].map(name => RemoteInfo::{
      name,
      fetch: "",
      push: "",
      version: "",
      blocked: "",
    }),
    branch: "review",
    upstream: "team",
    target: "main",
    preferredPush: "fork",
  }
  assert_eq(preferred_remote(list, "pull"), "team")
  assert_eq(preferred_remote(list, "push"), "fork")
  assert_eq(default_target(list, "team"), "main")
  assert_eq(default_target(list, "fork"), "review")
  assert_eq(
    preferred_remote({ ..list, upstream: "", preferredPush: "", }, "push"),
    "origin",
  )
  assert_eq(preferred_remote({ ..list, remotes: [], }, "pull"), "")
}

///|
test "switch keeps drafts and review flags separate" {
  let left = { ..app.repo, root: "E:/demo", branch: "分支-A", }
  let right = { ..left, branch: "main", }
  assert_false(branch_key("draft", left) == branch_key("draft", right))
  assert_false(branch_key("draft", left) == branch_key("reviewed", left))
  assert_false(
    branch_key("reviewed", left) ==
    branch_key("reviewed", { ..left, root: "E:/demo2", }),
  )
}

///|
test "remote and local ref names are rendered as text" {
  let route = ref_route("a'<b>", "origin/hi&bye")
  assert_true(route.contains("a&#39;&lt;b&gt;"))
  assert_true(route.contains("origin/hi&amp;bye"))
  assert_eq(action_label("publish"), "发布新分支")
  assert_eq(action_label("merge"), "合并并拉取")
  assert_eq(action_label("track"), "设置上游")
}
