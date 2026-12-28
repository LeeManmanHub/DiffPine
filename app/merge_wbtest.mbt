///|
using @gitcore {merge_lines, simple_merge}

///|
/// 三方分块的内容守恒、边界条件与简单冲突建议。@author liy
test "three way simultaneous edits retain every side" {
  let base = "a\nb\nc\nd\ne\nf\ng\nh\ni"
  let l = "a\nleft1\nleft2\nc\nd\ne\nf\ng\nh\n尾"
  let r = "a\nright\nc\nd\nf\ng\nh\ni"
  let parts = merge_blocks(base, l, r, [[1, 1, 1, 2], [8, 1, 9, 1]], [
    [1, 1, 1, 1],
    [4, 1, 4, 0],
  ])
  assert_eq(parts.map(p => p.left).join(""), l)
  assert_eq(parts.map(p => p.right).join(""), r)
  assert_eq(parts.map(p => p.base).join(""), base)
  assert_eq(
    parts.map(p => p.kind).join(","),
    "same,conflict,same,right,same,left",
  )
}

///|
test "zero width inserts and deletions" {
  let result = merge_blocks(
    "a\nb\n",
    "x\na\nb\n",
    "y\na\nb\n",
    [[0, 0, 0, 1]],
    [[0, 0, 0, 1]],
  )
  assert_eq(result[0].base, "")
  assert_eq(result[0].kind, "conflict")
  let end = merge_blocks("a\n", "a\nx", "a\n", [[1, 0, 1, 1]], [])
  assert_eq(end[1].left, "x")
  assert_eq(end[1].kind, "left")
  let del = merge_blocks("a\nb\n", "", "a\nc\n", [[0, 2, 0, 0]], [[1, 1, 1, 1]])
  assert_eq(del.length(), 1)
  assert_eq(del[0].left, "")
  assert_eq(del[0].kind, "conflict")
}

///|
test "never invent a resolution for competing changes or absent sides" {
  assert_eq(simple_merge("let a = 1", "let a = 2", "let a = 3"), "")
  assert_eq(simple_merge("a", "x", "y"), "")
  assert_eq(simple_merge("", "x", "y"), "")
  assert_eq(
    merge_blocks("", "", "b", [], [[0, 0, 0, 1]], force=true)[0].kind,
    "conflict",
  )
  assert_eq(merge_blocks("a", "a", "b", [], [[2, 1, 3, 1]])[0].kind, "conflict")
}

///|
test "single line simple conflicts use Unicode code points" {
  assert_eq(
    simple_merge("let 价格 = 20;", "const 价格 = 20;", "let 价格 = 42;"),
    "const 价格 = 42;",
  )
  assert_eq(
    simple_merge("🌙abc🍐", "🌙abc🍊", "月abc🍐"),
    "月abc🍊",
  )
  assert_eq(simple_merge("a=b", "a=2b", "a=3b"), "")
}

///|
test "identical edits and irregular last newline" {
  let result = merge_blocks("x\nb", "x\nc\n", "x\nc\n", [[1, 1, 1, 1]], [
    [1, 1, 1, 1],
  ])
  assert_eq(result[1].kind, "both")
  assert_eq(result[1].left, "c\n")
  assert_eq(merge_lines("a\n\n").length(), 2)
  assert_eq(merge_lines("").length(), 0)
}

///|
test "overlaps propagate across several hunks" {
  let blocks = merge_blocks(
    "a\nb\nc\nd\ne\n",
    "A\nb\nc\nD\ne\n",
    "one\ne\n",
    [[0, 1, 0, 1], [3, 1, 3, 1]],
    [[0, 4, 0, 1]],
  )
  assert_eq(blocks[0].kind, "conflict")
  assert_eq(blocks[0].left, "A\nb\nc\nD\n")
  assert_eq(blocks[0].right, "one\n")
  assert_eq(blocks[1].kind, "same")
}
