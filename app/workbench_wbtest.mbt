///|
/// 工作台在 JS 目标上共享的规则、图和文件状态。@author liy
test "跨段文本以原始字节为准，支持中文和代理对" {
  let f : FileVersions = {
    path: "a",
    kind: "work",
    source: "",
    oid: "",
    space: "",
    context: 3,
  }
  let cursor = scan_start()
  let first = "diff --git a/a b/a\n--- a/a\n+++ b/a\n@@ -8,2 +10,2 @@\n 首行\n-原始\n+修改🎈中文"
  let second = "内容甲\n@@ -50,1 +73,1 @@\n-中文内容乙\n+其他\n"
  let at = patch_bytes(first)
  let total = at + patch_bytes(second)
  assert_eq(patch_bytes("中文🎈"), 10)
  search_code.needle = "中文内容"
  search_code.hits = []
  scan_hits(cursor, f, 0, { text: first, version: "id", total, next: at, })
  scan_hits(cursor, f, at, { text: second, version: "id", total, next: total, })
  assert_eq(search_code.hits.length(), 2)
  let added = search_code.hits[0]
  assert_eq(added.key, "+11")
  assert_eq(added.byte_at, at - patch_bytes("修改🎈中文"))
  assert_eq(added.start, 4)
  assert_eq(search_code.hits[1].key, "-50")
  assert_eq(
    search_code.hits[1].byte_at,
    at + patch_bytes("内容甲\n@@ -50,1 +73,1 @@\n"),
  )
  search_code.hits = []
  search_code.needle = ""
}

///|
test "只在增删行检索，排除文件头、上下文行与片段重复" {
  let f : FileVersions = {
    path: "a",
    kind: "history",
    source: "",
    oid: "",
    space: "",
    context: 3,
  }
  let cursor = scan_start()
  search_code.needle = "hello"
  search_code.exact = false
  search_code.hits = []
  let first = "--- hello\n+++ hello\n@@ -8,1 +10,2 @@\n hello\n+HELLO"
  let at = patch_bytes(first)
  scan_hits(cursor, f, 0, {
    text: first,
    version: "a",
    total: at + 1,
    next: at,
  })
  scan_hits(cursor, f, at, {
    text: "\n",
    version: "a",
    total: at + 1,
    next: at + 1,
  })
  assert_eq(search_code.hits.length(), 1)
  assert_eq(search_code.hits[0].key, "+11")
  search_code.hits = []
  search_code.needle = ""
}

///|
test "行追溯保留开头缩进，零对象归为未提交" {
  let lines = line_credits(
    "0123456789012345678901234567890123456789 5 19 1\nauthor 甲\nauthor-time 1770000011\nsummary 提交\nfilename demo\n\t\t内容\r\n0000000000000000000000000000000000000000 0 20\nauthor 本机\n\t新行\n",
  )
  assert_eq(lines.length(), 2)
  assert_eq(lines[0].author, "甲")
  assert_eq(lines[0].time, "1770000011000")
  assert_eq(lines[0].line, 19)
  assert_eq(lines[0].code, "\t内容")
  assert_eq(lines[1].oid, "")
  assert_eq(lines[1].summary, "")
}

///|
test "关联规则和避免夹带的提醒只检查已经变更的文件" {
  let files = parse_status(
    [
      " M src/OrderServiceImpl.java", " M sql/OrderMapper.xml", " M app/BuyMapper.xml",
      "?? web/orders.vue", "?? local/debug.sql", "",
    ].join(@gitcore.nul),
  )
  let rules = parse_pair_rules(
    "orders.vue => BuyMapper.xml | unused.js\norders.vue => !local/",
  ).unwrap_or([])
  let matches = paired_files(
    files,
    ["src/OrderServiceImpl.java", "web/orders.vue", "local/debug.sql"],
    rules,
    true,
  )
  assert_eq(matches.map(item => item.0), [
    "sql/OrderMapper.xml", "app/BuyMapper.xml", "local/debug.sql",
  ])
  assert_true(matches[2].1.contains("夹带"))
  assert_eq(java_family("src/Service.java"), "")
  assert_true(parse_pair_rules("=> *.vue") is None)
  assert_true(parse_pair_rules("src => !") is None)
  assert_true(parse_pair_rules("src => a => b") is None)
}

///|
test "模板一次替换，文件名中的占位文本保持原样" {
  let result = format_template(
    "{分支}/{任务}/{文件}/{数量}/{自定义}",
    ["x/{分支}.txt", "b.txt"],
    "main",
    "审批",
    [],
  )
  assert_eq(result, "main/审批/{分支}.txt、b.txt/2/{自定义}")
}

///|
test "多父提交的轨道先展开再合流，不重复已有父提交" {
  let after = next_lanes(["merge", "c"], "merge", ["a", "b", "c"])
  assert_eq(after, ["a", "b", "c"])
  let next = next_lanes(after, "b", ["a"])
  assert_eq(next, ["a", "c"])
  assert_eq(next_lanes(next, "a", []), ["c"])
  assert_eq(next_lanes(["x"], "x", []).length(), 0)
}

///|
test "Windows 工作树路径兼容 Git 斜线与大小写" {
  assert_true(same_root("D:\\Dev\\MyProject\\", "d:/dev/myproject"))
  assert_false(same_root("D:/Dev", "d:/dev/other"))
}
