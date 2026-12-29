///|
/// 固定两种后端都需要支持的 Git 记录和补丁边界。@author liy
test "分支头与重命名前后路径共享原始记录" {
  let raw = ["RM 新/🍊.ts", "旧/🍊.ts", "?? 测试 [1].js", ""].join(nul)
  let parsed = status(
    "## feature/订单...origin/feature/订单 [ahead 1, behind 2]" + nul + raw,
  ).unwrap()
  assert_eq(parsed.branch, "feature/订单")
  assert_eq(parsed.tracking, "origin/feature/订单 [ahead 1, behind 2]")
  assert_eq(parsed.raw, raw)
  assert_eq(parsed.files.length(), 2)
  assert_eq(parsed.files[0].old, "旧/🍊.ts")
  assert_true(parsed.files[0].partial())
  assert_false(parsed.files[1].staged())
}

///|
test "空仓库和分离 HEAD 标题有明确语义" {
  for prefix in ["Initial commit on ", "No commits yet on "] {
    let parsed = status("## " + prefix + "main" + nul).unwrap()
    assert_eq(parsed.branch, "main")
    assert_true(parsed.files.is_empty())
  }
  assert_eq(status("## HEAD (no branch)" + nul).unwrap().branch, "分离 HEAD")
  assert_true(status("## main") is None)
  assert_true(status("main" + nul) is None)
}

///|
test "索引删除后重新出现的路径保留双重状态" {
  let state = status(
    ["## main", "D  my.ts", "?? my.ts", "UU 冲突.ts", ""].join(nul),
  ).unwrap()
  assert_eq(state.files.length(), 2)
  assert_true(state.files[0].partial())
  assert_eq(state.files[0].rollback_kind(), "deleted")
  assert_true(state.files[1].conflict())
  assert_false(state.files[1].pending())
}

///|
/// 只有相对 HEAD 真正新增的路径才能提供删除本地文件的选项。@author liy
test "整文件回滚按两列状态分类，排除冲突、重命名与类型变化" {
  for code in ["??", " A", "A ", "AM", "AD"] {
    assert_eq(parse_status(code + " 新增.java" + nul)[0].rollback_kind(), "new")
  }
  for code in [" D", "D ", "MD"] {
    assert_eq(parse_status(code + " 删除.java" + nul)[0].rollback_kind(), "deleted")
  }
  for code in [" M", "M ", "MM"] {
    assert_eq(parse_status(code + " 修改.java" + nul)[0].rollback_kind(), "modified")
  }
  for code in ["AA", "DD", "UU", "UA", "DU", "RM", "C ", " T", "T "] {
    let raw = [code + " 路径.java", "原名.java", ""].join(nul)
    assert_eq(parse_status(raw)[0].rollback_kind(), "")
  }
}

///|
test "阶段解析保留路径内的分隔符并拒绝 stage 0" {
  let item = parse_stages("100755 abc 3\t目录/a\tb.txt" + nul).unwrap()[0]
  assert_eq(item.path, "目录/a\tb.txt")
  assert_eq(item.stage, 3)
  assert_eq(item.mode, "100755")
  assert_true(parse_stages("100644 abc 0\t文件" + nul) is None)
  assert_true(parse_stages("100644 abc 2" + nul) is None)
}

///|
test "空范围为插入点，末行和区块正文不误判" {
  let input = "@@ -0,0 +1 @@\n+first\n@@ -4,2 +4,0 @@ fn\n-@@ -1 +2 @@\n-end"
  let ranges = edit_ranges(input).unwrap()
  assert_eq(ranges.length(), 2)
  assert_eq(ranges[0][0], 0)
  assert_eq(ranges[0][1], 0)
  assert_eq(ranges[0][2], 0)
  assert_eq(ranges[0][3], 1)
  assert_eq(ranges[1][0], 3)
  assert_eq(ranges[1][2], 4)
  assert_true(edit_ranges(input, limit=1) is None)
  assert_true(edit_ranges("@@ -1,bad +10 @@") is None)
}

///|
test "区块提取不丢失非 BMP 字符、行尾和无换行提示" {
  let header = "diff --git a/🌙 b/🌙\n--- a/🌙\n+++ b/🌙\n"
  let a = "@@ -1 +1 @@\n-一\r\n+二🍊\r\n"
  let b = "@@ -8 +8 @@\n-前\n+后\n\\ No newline at end of file"
  let text = header + a + b
  assert_eq(extract_hunk(text, 0).unwrap(), header + a)
  assert_eq(extract_hunk(text, 1).unwrap(), header + b)
  assert_true(extract_hunk(text, 2) is None)
  assert_true(extract_hunk(text, -1) is None)
  assert_true(extract_hunk(header, 0) is None)
}
