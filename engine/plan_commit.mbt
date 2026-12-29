///|
/// 预览与提交共用临时索引构建。用户提交时重新计算实际树并要求与预览完全一致。@author liy
#derive(@json.FromJson)
priv struct PartPreview {
  text : String
  blockKeys : Array[String]
  canHunk : Bool
}

///|
fn apply_plan_part(item : @gitcore.PlanItem) -> Unit raise {
  let data = host("planDiff", Json(item).stringify())
  let preview : PartPreview = @json.from_json(@json.parse(data))
  guard preview.canHunk &&
    @gitcore.planned_patch(preview.text, preview.blockKeys, item.parts)
    is Some(patch) else {
    raise Rejected(
      "区块已变化、重复或无法分离，请重新分配：" + item.path,
    )
  }
  let apply = ["apply", "--cached", "--whitespace=nowarn", "-"]
  ignore(isolated(apply, input=patch))
}

///|
fn plan_items(cmd : Command) -> Map[String, @gitcore.PlanItem] raise {
  let items : Array[@gitcore.PlanItem] = @json.from_json(@json.parse(cmd.query))
  let result : Map[String, @gitcore.PlanItem] = Map([])
  for item in items {
    if result.contains(item.path) ||
      (item.kind != "index" && item.kind != "work") {
      raise Rejected("同一路径在计划中重复或来源无效。")
    }
    result[item.path] = item
  }
  if items.length() != cmd.paths.length() ||
    !cmd.paths.all(s => result.contains(s)) {
    raise Rejected(stale)
  }
  result
}

///|
/// 在临时索引里分别按「计划 → 原暂存」和「原暂存 → 计划」构造新版本。
/// 两种顺序得到的文件内容和模式必须完全一致，否则拒绝混合拆分。真实索引此时仍未写入。
fn project_mixed_index(
  mixed : Array[@gitcore.PlanItem],
  base : String,
  tree : String,
  before : String,
) -> String raise {
  if mixed.is_empty() {
    return tree
  }
  for item in mixed {
    let patch = isolated([
      "diff",
      "--no-ext-diff",
      "--no-textconv",
      "--no-renames",
      "--binary",
      "--no-color",
      "--src-prefix=a/",
      "--dst-prefix=b/",
      base,
      before,
      "--",
      item.path,
    ])
    ignore(
      isolated(["apply", "--cached", "--whitespace=nowarn", "-"], input=patch),
    ) catch {
      _ =>
        raise Rejected(
          "此区块与原暂存内容重叠，无法安全拆分：" +
          item.path,
        )
    }
  }
  let projection = shelf_tree()
  ignore(isolated(["read-tree", before]))
  for item in mixed {
    apply_plan_part(item)
    let changed = isolated([
      "diff",
      "--cached",
      "--no-ext-diff",
      "--no-renames",
      "--name-only",
      "-z",
      projection,
      "--",
      item.path,
    ])
    if changed != "" {
      raise Rejected(
        "两种拆分顺序的结果不一致，已停止：" + item.path,
      )
    }
  }
  ignore(isolated(["read-tree", tree]))
  projection
}

///|
fn check_plan(
  cmd : Command,
  base : String,
  tree : String,
  before : String,
  projection : String,
) -> String raise {
  let version = digest(
    [cmd.head, cmd.branch, base, tree, before, projection, cmd.query].join(nul),
  )
  if cmd.action == "planPreview" {
    let raw = isolated([
      "diff", "--name-status", "--no-renames", "--no-ext-diff", "-z", base, tree,
      "--",
    ])
    return (
      {
        "base": Json(base),
        "target": Json(tree),
        "version": Json(version),
        "raw": Json(raw),
      } : Json).stringify()
  }
  if cmd.version != version {
    raise Rejected(
      "计划预览已失效，请重新查看本次实际差异。",
    )
  }
  ""
}
