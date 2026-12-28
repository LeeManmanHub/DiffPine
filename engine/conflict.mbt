///|
/// 由 Git 索引的三个阶段建立合并视图。仅宿主读取原始对象字节、文件编码与草稿。@author liy
#derive(@json.FromJson)
priv struct ConflictInput {
  path : String
  branch : String
  head : String
  operation : String
  mergeHead : String
  stages : String
  attrs : String
  plan : String
}

///|
/// 合并由其他客户端发起时，一个对象可能对应多个分支。仅在唯一匹配时显示名称。
fn incoming_name(source : String) -> (String, Bool) raise {
  if (source.length() != 40 && source.length() != 64) || !hex(source) {
    return ("传入分支", false)
  }
  let refs = read([
    "for-each-ref",
    "--points-at=" + oid(source),
    "--format=%(refname)",
    remote_prefix,
    local_prefix,
  ])
  let names = lines(refs).filter(s => !s.has_suffix("/HEAD"))
  if names.length() == 1 {
    let name = names[0]
    if name.has_prefix(remote_prefix) {
      return (name[remote_prefix.length():].to_owned(), true)
    }
    if name.has_prefix(local_prefix) {
      return (local_name(name), false)
    }
  }
  ("传入分支 · " + source[:8].to_owned(), false)
}

///|
fn ConflictInput::label(self : ConflictInput) -> (String, Bool) raise {
  if self.operation == "rebase" {
    return ("变基目标", false)
  }
  if self.plan != "" {
    let plan : Plan = @json.from_json(@json.parse(self.plan))
    if plan.tip == self.mergeHead && plan.original == self.head {
      if plan.direction == "local" {
        return (plan.target, false)
      }
      return (plan.remote + "/" + plan.target, true)
    }
  }
  if self.operation == "merge" {
    return incoming_name(self.mergeHead)
  }
  let name = match self.operation {
    "cherry-pick" => "拣选提交"
    "revert" => "反向改动"
    "index" => "传入修改"
    _ => "传入分支"
  }
  if self.mergeHead.length() >= 8 {
    (name + " · " + self.mergeHead[:8].to_owned(), false)
  } else {
    (name, false)
  }
}

///|
/// check-attr -z 逐项返回 路径、属性、值。过滤器和二进制属性禁止文本重写。
fn conflict_options(raw : String) -> (Int32, String) {
  let fields = raw.split(nul).to_array()
  let mut marker = 7
  let mut blocked = ""
  for i = 0; i + 2 < fields.length(); i = i + 3 {
    let name = fields[i + 1]
    let value = fields[i + 2]
    if value == "unspecified" {
      continue
    }
    if name == "conflict-marker-size" {
      let size = @string.parse_int(value) catch { _ => 0 }
      if size > 0 && size < 10000 {
        marker = size
      }
    }
    if (
        (name == "filter" || name == "working-tree-encoding") &&
        value != "unset"
      ) ||
      (
        (name == "merge" || name == "diff") &&
        (value == "unset" || value == "binary")
      ) {
      blocked = "文件设有编码过滤器或二进制属性，只能选择整份版本。"
    }
  }
  (marker, blocked)
}

///|
fn parse_conflict(input : Json) -> String raise {
  let data : ConflictInput = @json.from_json(input)
  guard @gitcore.parse_stages(data.stages) is Some(rows) && !rows.is_empty() else {
    raise Rejected(stale)
  }
  let modes = ["", "", "", ""]
  let ids = ["", "", "", ""]
  for row in rows {
    if row.path != data.path || ids[row.stage] != "" {
      raise Rejected(stale)
    }
    if row.mode != "100644" && row.mode != "100755" {
      raise Rejected(
        "符号链接或子模块冲突需要在 Git 中单独处理。",
      )
    }
    modes[row.stage] = row.mode
    ids[row.stage] = oid(row.id)
  }
  let reverse = data.operation == "rebase"
  let left = if reverse { 3 } else { 2 }
  let right = if reverse { 2 } else { 3 }
  let left_name = if reverse {
    "正在重放的本地提交"
  } else {
    data.branch
  }
  let (right_name, remote) = data.label()
  let (marker, blocked) = conflict_options(data.attrs)
  let note = if blocked != "" {
    blocked
  } else if ids[2] != "" && ids[3] != "" && modes[2] != modes[3] {
    "两侧文件模式不同，请选择要保留的完整版本。"
  } else {
    ""
  }
  let result : Json = {
    "modes": Json(modes),
    "left": Json(left),
    "right": Json(right),
    "marker": Json(marker),
    "view": {
      "path": Json(data.path),
      "leftName": Json(left_name),
      "rightName": Json(right_name),
      "remoteSource": Json(remote),
      "baseId": Json(ids[1]),
      "leftId": Json(ids[left]),
      "rightId": Json(ids[right]),
      "leftExists": Json(ids[left] != ""),
      "rightExists": Json(ids[right] != ""),
      "baseExists": Json(ids[1] != ""),
      "note": Json(note),
    },
  }
  result.stringify()
}

///|
/// Git 直接比较对象，不引用工作区中的冲突标记。差异太多时交由整份选择流程。
fn object_ranges(before : String, after : String) -> String raise {
  let raw = read([
    "diff",
    "--text",
    "--no-color",
    "--no-ext-diff",
    "--no-textconv",
    "--no-renames",
    "--unified=0",
    "--inter-hunk-context=0",
    "--ignore-cr-at-eol",
    "--output-indicator-new=+",
    "--output-indicator-old=-",
    "--output-indicator-context= ",
    oid(before),
    oid(after),
    "--",
  ])
  match @gitcore.edit_ranges(raw) {
    Some(ranges) => Json(ranges).stringify()
    None => ""
  }
}
