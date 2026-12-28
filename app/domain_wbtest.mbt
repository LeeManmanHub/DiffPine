///|
using @gitcore {nul}

///|
/// 文件状态、层级、历史与行号的回归样例。@author liy
test "preserve rename order and names in porcelain" {
  let files = parse_status(
    ["RM 业务/首页 [1].vue", "old/首页.vue", "?? -new.md", ""].join(nul),
  )
  assert_eq(files.length(), 2)
  assert_eq(files[0].path, "业务/首页 [1].vue")
  assert_eq(files[0].old, "old/首页.vue")
  assert_true(files[0].partial())
  assert_eq(files[0].kind(true), "R")
  assert_eq(files[0].kind(false), "M")
  assert_true(matches(files[0], "old 首页"))
  assert_false(files[1].staged())
  assert_true(files[1].pending())
}

///|
test "history rename order and root commits" {
  let files = parse_changes(
    ["R092", "a.txt", "名字.txt", "D", "docs/a.txt", ""].join(nul),
  )
  assert_eq(files[0].path, "名字.txt")
  assert_eq(files[0].old, "a.txt")
  assert_eq(files[1].kind(true), "D")
  let log = parse_log(
    [
      "abc", "xyz qrs", "作者 A", "2026-01-02", "feat: 你好", "xyz", "", "李",
      "2026-01-01", "init", "",
    ].join(nul),
  )
  assert_eq(log.length(), 2)
  assert_eq(log[1].parents, "")
  assert_eq(log[0].title, "feat: 你好")
  assert_eq(log[0].author, "作者 A")
  assert_eq(log[1].id, "xyz")
  assert_eq(log[1].date, "2026-01-01")
}

///|
test "same filename in distinct folders" {
  let files = parse_status(
    [
      " M src/b/index.vue", "M  src/a/index.vue", "MM src2/index.vue", "?? README",
      "",
    ].join(nul),
  )
  let tree = make_tree(files, { "src/a/index.vue": true })
  assert_eq(tree.count, 4)
  assert_eq(tree.check(), "mixed")
  assert_eq(tree.dirs["src"].seen, 1)
  assert_eq(tree.dirs["src"].dirs["a"].check(), "on")
  assert_eq(tree.dirs["src"].dirs["b"].check(), "off")
  assert_eq(tree.dirs["src2"].check(), "mixed")
  assert_false(belongs("src2/index.vue", "src"))
  assert_eq(tree.ordered()[0].path, "src/a/index.vue")
  assert_eq(dirname("src/index.vue"), "src")
  assert_eq(filename("src/index.vue"), "index.vue")
}

///|
test "conflicts are never selectable" {
  let tree = make_tree(
    parse_status(["AA a", "UU file", "DD x", ""].join(nul)),
    {},
  )
  assert_eq(tree.conflicts, 3)
  assert_eq(tree.check(), "locked")
  assert_eq(tree.staged, 0)
}

///|
test "line numbers and patch header lookalikes" {
  let patch = parse_patch(
    "--- a/t\n+++ b/t\n@@ -7,3 +7,4 @@ f\n same\n--- old\n+++ new\n+\n end\n@@ -20 +21 @@\n-x\n+y\n\\ No newline at end of file\n",
  )
  assert_eq(patch.plus, 3)
  assert_eq(patch.minus, 2)
  assert_eq(patch.hunks.length(), 2)
  let rows = patch.hunks[0].lines
  assert_eq(rows[1].text, "-- old")
  assert_eq(rows[2].text, "++ new")
  assert_eq(rows[4].before, 9)
  assert_eq(rows[4].after, 10)
  assert_eq(patch.hunks[1].lines[1].after, 21)
  let pairs = pair_lines(rows)
  assert_eq(pairs.length(), 4)
  assert_true(pairs[2].0 is None)
  assert_eq(patch.hunks[1].heading, "@@ -20 +21 @@")
}

///|
test "binary, empty file and clean tree" {
  assert_true(parse_patch("Binary files a/a and b/a differ\n").binary)
  assert_eq(
    parse_patch("new file mode 100644\n").meta[0],
    "new file mode 100644",
  )
  assert_true(parse_status("").is_empty())
  assert_true(parse_log("").is_empty())
  assert_true(parse_changes("").is_empty())
}

///|
test "index deletion and untracked reappearance share one row" {
  let files = parse_status(
    ["D  src/index.vue", "?? src/index.vue", ""].join(nul),
  )
  assert_eq(files.length(), 1)
  assert_true(files[0].partial())
  assert_eq(files[0].kind(false), "?")
  assert_eq(files[0].kind(true), "D")
}

///|
test "alphabetic directory ordering independent of path length" {
  let tree = make_tree(
    parse_status(
      [" M users/index.vue", " M orders/index.vue", " M api/config.json", ""].join(
        nul,
      ),
    ),
    {},
  )
  let files = tree.ordered()
  assert_eq(files[0].path, "api/config.json")
  assert_eq(files[1].path, "orders/index.vue")
  assert_eq(files[2].path, "users/index.vue")
}

///|
test "Git text is escaped in path attributes and code" {
  assert_eq(h("研发 & 'a' <x>"), "研发 &amp; &#39;a&#39; &lt;x&gt;")
  assert_false(syntax("<img onerror='bad'>").contains("<img"))
  assert_false(action("select", "a' onclick='bad").contains(" onclick='bad"))
}

///|
test "word-level differences preserve Unicode character boundaries" {
  assert_eq(
    changed_text("修改 🚀 格式", "修改 📚 格式"),
    "修改 <mark>🚀</mark> 格式",
  )
  assert_true(
    changed_text("订单 total = 25", "订单 total = 10").contains(
      "<mark>25</mark>",
    ),
  )
}

///|
test "search supports Chinese, mixed-case paths and empty result" {
  let list = parse_status(
    [
      " M web/Orders/index.vue", " M web/users/index.vue", "?? docs/审阅清单.md",
      "",
    ].join(nul),
  )
  assert_eq(list.filter(f => matches(f, "index.vue")).length(), 2)
  assert_eq(list.filter(f => matches(f, "orders INDEX.VUE")).length(), 1)
  assert_eq(list.filter(f => matches(f, "审阅 清单")).length(), 1)
  assert_eq(list.filter(f => matches(f, "does-not-exist")).length(), 0)
}
