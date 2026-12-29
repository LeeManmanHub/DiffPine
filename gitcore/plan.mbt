///|
/// 计划只保存路径、来源和区块摘要，不持久化补丁正文。@author liy
#derive(ToJson, @json.FromJson)
pub(all) struct PlanItem {
  path : String
  kind : String
  parts : Array[String]
  context : Int32
  stamp : String
}

///|
/// 仅从宿主刚读取的真实补丁按唯一摘要定位区块。不能唯一对应时拒绝自动匹配。
pub fn planned_patch(
  raw : String,
  hashes : Array[String],
  wanted : Array[String],
) -> String? {
  if wanted.is_empty() || raw.contains("\ndiff --git ") {
    return None
  }
  let chunks = raw.split("\n@@ -").to_array()
  if chunks.length() != hashes.length() + 1 {
    return None
  }
  let pick : Map[String, Bool] = Map([])
  let duplicate : Map[String, Bool] = Map([])
  for id in wanted {
    if id == "" || pick.contains(id) {
      return None
    }
    pick[id] = true
  }
  let out = StringBuilder()
  out.write_string(chunks[0].to_owned())
  for i, id in hashes {
    if duplicate.contains(id) {
      return None
    }
    if !pick.contains(id) {
      continue
    }
    duplicate[id] = true
    pick.remove(id)
    out.write_string("\n@@ -" + chunks[i + 1].to_owned())
  }
  if !pick.is_empty() {
    return None
  }
  let patch = out.to_string()
  Some(if patch.has_suffix("\n") { patch } else { patch + "\n" })
}
