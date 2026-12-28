///|
/// 用户选中的是字面路径，不能把路径里的特殊字符当成模式。@author liy
test "ignore rule is anchored and literal" {
  assert_eq(
    ignore_rule("!临时/#订单 [1].txt", false),
    Some("/!临时/#订单 \\[1\\].txt"),
  )
  assert_eq(ignore_rule("a/target", true), Some("/a/target/"))
  assert_eq(ignore_rule("a?b*.js", false), Some("/a\\?b\\*.js"))
}

///|
test "ignore rule rejects metadata, absolute paths and extra lines" {
  for
    path in [
      "", "../outside", "src//a", "./out", ".GIT/config", ".gitignore", "/src", "C:/data",
      "a\\b", "a\rb", "a\n*",
    ] {
    assert_eq(ignore_rule(path, false), None)
  }
}

///|
test "ignore only matches untracked children with a path boundary" {
  let files = parse_status(
    ["?? a/log/x", "?? a/logs/y", " M a/log/old", "A  a/log/new", "?? b/log/x"].join(
      nul,
    ),
  )
  assert_eq(files.filter(f => ignore_matches(f, "a/log", true)).length(), 1)
  assert_true(ignore_matches(files[0], "a/log/x", false))
  assert_false(ignore_matches(files[0], "a/log", false))
}
