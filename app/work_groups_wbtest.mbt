///|
/// 普通新文件进入改动树，疑似产物不参与默认审阅或全选。@author liy
test "单个业务改动和 3196 个未跟踪文件" {
  let out = StringBuilder()
  let nul = @gitcore.nul
  out.write_string(" M api/src/ErrorTicketController.java" + nul)
  for
    name in [
      "app/src/RedistributionException.java", "web/src/approvalCandidates.js", ".idea/compiler.xml",
      ".vscode/settings.json", "logs/app/test.log", "web/src/main/resources/static/index.html",
    ] {
    out.write_string("?? " + name + nul)
  }
  for i = 0; i < 658; i = i + 1 {
    out.write_string(
      "?? web/src/main/resources/static/assets/app-\{i}-AbC9d_w-.js" + nul,
    )
  }
  for i = 0; i < 2532; i = i + 1 {
    out.write_string("?? base/target/classes/pkg/\{i}.xml" + nul)
  }
  let groups = group_work(parse_status(out.to_string()), "", "")
  assert_eq(groups.changes.length(), 3)
  assert_eq(groups.changes[0].path, "api/src/ErrorTicketController.java")
  assert_eq(groups.candidates.length(), 2)
  assert_eq(groups.changes[1].path, "app/src/RedistributionException.java")
  assert_eq(groups.changes[2].path, "web/src/approvalCandidates.js")
  assert_true(groups.changes[1].pending() && !groups.changes[1].staged())
  assert_eq(groups.generated.length(), 3194)
  let (first, page) = new_page(groups.generated, 0)
  assert_eq(first, 0)
  assert_eq(page.length(), 100)
  let (last, end) = new_page(groups.generated, 3200)
  assert_eq(last, 3100)
  assert_eq(end.length(), 94)
  assert_eq(end[93].path, groups.generated[3193].path)
  let (_, empty) = new_page([], 100)
  assert_eq(empty.length(), 0)
}

///|
test "已跟踪、冲突、暂存新增和暂存删除后重建的文件不能被归入产物" {
  let raw = [
    " M .idea/project.xml", "UU module/target/a.java", "A  dist/README", "D  out/name.txt",
    "?? out/name.txt", "?? src/static/index.html", "?? src/building/tool.js",
  ].join(@gitcore.nul)
  let g = group_work(parse_status(raw), "", "")
  assert_eq(g.changes.length(), 6)
  assert_eq(g.generated.length(), 0)
  assert_eq(g.candidates.length(), 2)
}

///|
test "自定义片段仅影响未跟踪，保留规则优先" {
  let raw = [
    "?? app/target/schema.sql", "?? app/temp/note.txt", "?? app/generated/foo.vue",
    " M app/temp/data.json",
  ].join(@gitcore.nul)
  let g = group_work(
    parse_status(raw),
    "TARGET\\schema.sql",
    "temp/ | target/ | generated/",
  )
  assert_eq(g.changes.length(), 2)
  assert_eq(g.generated.length(), 2)
  assert_eq(g.candidates[0].path, "app/target/schema.sql")
}

///|
test "只有普通新文件和疑似产物时也能手动添加代码，取消暂存后仍可见" {
  for status in ["?? ", "A  ", "?? "] {
    let raw = [status + "src/a.ts", "?? module/target/output.class"].join(
      @gitcore.nul,
    )
    let g = group_work(parse_status(raw), "", "")
    assert_eq(g.changes.length(), 1)
    assert_eq(g.changes[0].path, "src/a.ts")
    assert_eq(g.changes[0].staged(), status == "A  ")
    assert_eq(g.candidates.length(), if status == "A  " { 0 } else { 1 })
    assert_eq(g.generated.length(), 1)
  }
}
