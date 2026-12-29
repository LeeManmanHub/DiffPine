///|
/// 两个独立的滚动校验值仅用于匹配已读块。恢复和提交仍由原生宿主核对完整内容。@author liy
pub fn block_ids(patch : Patch) -> Array[String] {
  let ids = []
  for part in patch.hunks {
    let mut x = 17
    let mut y = 41
    let mut anchor = -1
    // 公共 API 也允许调用方手工构造 Hunk，非标准标题从零开始定位。
    let mut position = match part.heading.split(" ").to_array().get(1) {
      Some(s) if s.has_prefix("-") => number(s[1:].split(",").to_array()[0])
      _ => 0
    }
    for line in part.lines {
      if line.sign != " " {
        if anchor < 0 {
          anchor = position
        }
        for c in (line.sign + line.text + "\n").iter() {
          x = x * 31 + c.to_int()
          y = y * 131 + c.to_int()
        }
      }
      if line.sign == " " || line.sign == "-" {
        position += 1
      }
    }
    ids.push("\{anchor}.\{x}.\{y}")
  }
  ids
}

///|
/// 返回需要复审的零基区块序号。仅在同一仓库、路径、基线和差异侧之间复用已阅标记。
/// 重复标识不能唯一匹配，保守地交给用户复查。
pub fn pending_hunks(
  previously_read : Array[String],
  current : Patch,
) -> Array[Int32] {
  let ids = block_ids(current)
  let prior : Map[String, Int32] = Map([])
  let now : Map[String, Int32] = Map([])
  for id in previously_read {
    prior[id] = prior.get_or_default(id, 0) + 1
  }
  for id in ids {
    now[id] = now.get_or_default(id, 0) + 1
  }
  let pending = []
  for i, id in ids {
    if prior.get(id) != Some(1) || now.get(id) != Some(1) {
      pending.push(i)
    }
  }
  pending
}
