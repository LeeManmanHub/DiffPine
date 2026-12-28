///|
/// 增量审阅和业务视图回归。@author liy
test "上方增行平移新区块，旧侧锚点和变更内容都相同才沿用" {
  let a = block_ids(parse_patch("@@ -20,3 +20,3 @@\n a\n-b\n+c\n d\n"))
  let b = block_ids(parse_patch("@@ -20,3 +24,3 @@\n a\n-b\n+c\n d\n"))
  let c = block_ids(parse_patch("@@ -20,3 +24,3 @@\n a\n-b\n+e\n d\n"))
  assert_eq(a[0], b[0])
  assert_true(a[0] != c[0])
}

///|
test "业务模块按优先级匹配中英文路径并保留未分类项目" {
  let rules = parse_rules("订单 = order | 订单\n前端 = views/")
  assert_eq(module_name("views/订单/index.vue", rules), "订单")
  assert_eq(module_name("service/OrderService.java", rules), "订单")
  assert_eq(module_name("views/index.vue", rules), "前端")
  assert_eq(module_name("docs/team.md", rules), "未分类文件")
}

///|
test "手动、双方、自动与重复行提示独立" {
  let items = audit_entries(
    "manual", "first();\nsecond();\nsecond();", "{\"ranges\":[[0,8,\"manual\"],[9,18,\"lr\"],[19,28,\"auto\"]],\"full\":false}",
  )
  assert_eq(items.length(), 4)
  assert_eq(items[1].mode, "both")
  assert_eq(items[1].line, 2)
  assert_eq(items[2].mode, "auto")
  assert_eq(items[3].mode, "repeat")
  assert_eq(items[3].line, 3)
}
