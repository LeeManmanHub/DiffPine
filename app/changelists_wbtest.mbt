///|
/// 变更列表以本机工作树和精确路径为界，不写入仓库。@author liy
test "变更列表忽略 Windows 根路径拼写差异，每个工作树有独立设置" {
  assert_eq(list_key("C:\\Workspace\\Demo\\"), list_key("c:/workspace/demo"))
  assert_true(
    list_key("C:/workspace/demo") != list_key("C:/workspace/demo-backup"),
  )
  assert_true(valid_list_name("开发环境 & 配置"))
  for name in ["", " ", "默认变更", hold_name, "换\n行", "尾空格 "] {
    assert_false(valid_list_name(name))
  }
  let book : ListBook = {
    names: [hold_name, "开发环境 & 配置"],
    paths: {
      "模块一/test.iml": hold_name,
      "模块二/test.iml": "开发环境 & 配置",
    },
  }
  let back = parse_book(Json(book).stringify()).unwrap()
  assert_eq(back.paths["模块一/test.iml"], hold_name)
  assert_eq(back.paths["模块二/test.iml"], "开发环境 & 配置")
  assert_eq(back.names.length(), 2)
}

///|
test "缺省列表可用，损坏记录或归属不明确的路径不能静默进入默认列表" {
  assert_true(parse_book("") is Some(_))
  assert_true(parse_book("{broken") is None)
  for
    book in [
      ListBook::{ names: [], paths: {}, },
      { names: [hold_name, "A", "a"], paths: {}, },
      { names: [hold_name], paths: { "project.iml": "已删除" }, },
      { names: [hold_name], paths: { "": hold_name }, },
    ] {
    assert_true(parse_book(Json(book).stringify()) is None)
  }
}

///|
test "部分暂存和普通未跟踪文件分别归组，冲突始终可见" {
  let raw = [
    "MM base/b.iml", " M web/src.ts", "?? note.md", "UU api/a.iml", "?? other/out/a.iml",
  ].join(@gitcore.nul)
  let group = group_work(parse_status(raw + @gitcore.nul), "", "")
  let book : ListBook = {
    names: [hold_name, "文档"],
    paths: {
      "base/b.iml": hold_name,
      "note.md": "文档",
      "api/a.iml": hold_name,
    },
  }
  let (normal, owners) = partition_lists(group, book, all=false)
  assert_eq(normal[""].length(), 2)
  assert_true(normal[""].any(f => f.conflict()))
  assert_true(normal[hold_name][0].partial())
  assert_eq(normal["文档"][0].path, "note.md")
  assert_eq(owners["api/a.iml"], hold_name)
  let (merge, saved) = partition_lists(group, book, all=true)
  assert_eq(merge[""].length(), 4)
  assert_eq(merge[hold_name].length(), 0)
  assert_eq(saved["base/b.iml"], hold_name)
  assert_eq(group.generated.length(), 1)
}

///|
test "重命名两端统一处理，复制不继承排除，移动失败可保留原设置" {
  let book : ListBook = {
    names: [hold_name, "需求二"],
    paths: {
      "old.iml": hold_name,
      "new.iml": "需求二",
      "another.iml": hold_name,
    },
  }
  let rename : Change = { path: "new.iml", old: "old.iml", x: "R", y: " ", }
  let copy : Change = { path: "copy.iml", old: "old.iml", x: "C", y: " ", }
  assert_eq(list_owner(book, rename), hold_name)
  assert_eq(list_owner(book, copy), "")
  let next = changed_book(book, [rename], "")
  assert_eq(next.paths.length(), 1)
  assert_eq(next.paths["another.iml"], hold_name)
  assert_eq(book.paths.length(), 3)
  let moved = changed_book(book, [copy], "需求二")
  assert_eq(moved.paths["old.iml"], hold_name)
  assert_eq(moved.paths["copy.iml"], "需求二")
}

///|
test "已分组路径变成未跟踪产物后仍能找回，清理绑定后恢复原分类" {
  let nul = @gitcore.nul
  let group = group_work(
    parse_status("?? a/module.iml" + nul + "?? b/module.iml" + nul),
    "",
    "",
  )
  let book : ListBook = {
    names: [hold_name],
    paths: { "a/module.iml": hold_name },
  }
  let active = prefer_lists(group, book)
  let (groups, _) = partition_lists(active, book, all=false)
  assert_eq(groups[hold_name][0].path, "a/module.iml")
  assert_eq(groups[""].length(), 0)
  assert_eq(active.generated.length(), 1)
  assert_eq(active.generated[0].path, "b/module.iml")
  let clean = prefer_lists(group, empty_book())
  assert_true(clean.changes.is_empty())
  assert_eq(clean.generated.length(), 2)
}
