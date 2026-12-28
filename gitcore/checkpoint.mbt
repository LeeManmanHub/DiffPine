///|
/// 按 Git 预览的行区间取原始字符串，保留 BOM、混合行尾和末尾无换行。@author liy
fn point_range(text : String, first : Int32, count : Int32) -> (Int32, Int32)? {
  let mut line = 0
  let mut begin = -1
  let mut pos = 0
  for part in text.split("\n") {
    if line == first {
      begin = pos
    }
    if line == first + count {
      return Some((begin, pos))
    }
    if pos == text.length() {
      break
    }
    pos = (pos + part.length() + 1).min(text.length())
    line += 1
  }
  if begin >= 0 && first + count == line {
    Some((begin, pos))
  } else {
    None
  }
}

///|
pub fn restore_block(
  raw : String,
  saved : String,
  live : String,
  index : Int32,
) -> String? {
  guard edit_ranges(raw) is Some(rows) && rows.get(index) is Some(row) else {
    return None
  }
  guard point_range(saved, row[0], row[1]) is Some((a, b)) &&
    point_range(live, row[2], row[3]) is Some((c, d)) else {
    return None
  }
  Some(live[:c].to_owned() + saved[a:b].to_owned() + live[d:].to_owned())
}
