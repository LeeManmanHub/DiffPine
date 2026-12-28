///|
/// 行选择只接受预览中的 +/- 行号。按写入方向重建补丁，绝不接收界面拼好的补丁。@author liy
pub fn selected_patch(
  raw : String,
  keys : Array[String],
  reverse : Bool,
) -> String? {
  let wanted : Map[String, Bool] = Map([])
  for key in keys {
    wanted[key] = true
  }
  if wanted.is_empty() ||
    wanted.length() != keys.length() ||
    raw.contains("\ndiff --git ") {
    return None
  }
  let parts = raw.split("\n@@ -").to_array()
  if parts.length() < 2 {
    return None
  }
  let out = StringBuilder()
  out.write_string(parts[0].to_owned() + "\n")
  let mut shift = 0
  for i = 1; i < parts.length(); i = i + 1 {
    guard parts[i].split_once("\n") is Some((heading, body)) else {
      return None
    }
    let fields = ("-" + heading.to_owned()).split(" ").to_array()
    guard fields.length() >= 3 && fields[2] == "@@" else { return None }
    guard coordinate(fields[0]) is Some((old_start, old_size)) &&
      coordinate(fields[1]) is Some((new_start, new_size)) else {
      return None
    }
    let mut a = old_start
    let mut b = new_start
    let mut minus = 0
    let mut plus = 0
    let block = StringBuilder()
    let mut keep = false
    let mut terminated_old = false
    let mut terminated_new = false
    let mut previous = ""
    for row in paired_body(body) {
      if row == "" {
        continue
      }
      let sign = row[:1].to_owned()
      if sign == "\\" {
        if keep {
          if previous != "+" {
            terminated_old = true
          }
          if previous != "-" {
            terminated_new = true
          }
          block.write_string(row.to_owned() + "\n")
        }
        continue
      }
      if sign != "+" && sign != "-" && sign != " " {
        return None
      }
      if sign != "+" {
        a += 1
      }
      if sign != "-" {
        b += 1
      }
      let key = sign + (if sign == "+" { b } else { a }).to_string()
      keep = true
      previous = sign
      if sign != " " {
        if wanted.contains(key) {
          wanted.remove(key)
          if sign == "-" {
            minus += 1
          } else {
            plus += 1
          }
        } else if (sign == "+") != reverse {
          keep = false
        } else {
          previous = " "
        }
      }
      if keep {
        if (terminated_old && previous != "+") ||
          (terminated_new && previous != "-") {
          return None
        }
        block.write_string(previous + row[1:].to_owned() + "\n")
      }
    }
    if a != old_start + old_size || b != new_start + new_size {
      return None
    }
    if plus + minus == 0 {
      continue
    }
    // 以实际应用侧为锚点，跳过前面未选择的区块时不能沿用另一侧的原行号。
    let left = if reverse { new_start + shift } else { old_start }
    let right = if reverse { new_start } else { old_start + shift }
    let n = if reverse { new_size + minus - plus } else { old_size }
    let m = n + plus - minus
    let l = if n == 0 { left } else { left + 1 }
    let r = if m == 0 { right } else { right + 1 }
    out.write_string("@@ -\{l},\{n} +\{r},\{m} @@\n")
    out.write_string(block.to_string())
    shift += if reverse { minus - plus } else { plus - minus }
  }
  if wanted.is_empty() {
    Some(out.to_string())
  } else {
    None
  }
}

///|
/// Git 先列全部删除行，再列新增行。按双栏中的同行交织，让未选中的旧行留在正确的位置。
fn paired_body(body : StringView) -> Array[StringView] {
  let result = []
  let left : Array[Array[StringView]] = []
  let right : Array[Array[StringView]] = []
  let mut last : Array[StringView] = []
  fn flush() -> Unit {
    for i = 0; i < left.length() || i < right.length(); i = i + 1 {
      if left.get(i) is Some(group) {
        result.append(group[:])
      }
      if right.get(i) is Some(group) {
        result.append(group[:])
      }
    }
    left.clear()
    right.clear()
  }
  for line in body.split("\n") {
    if line.has_prefix("-") || line.has_prefix("+") {
      last = [line]
      if line.has_prefix("-") {
        left.push(last)
      } else {
        right.push(last)
      }
    } else if line.has_prefix("\\") && !last.is_empty() {
      last.push(line)
    } else {
      flush()
      last = []
      result.push(line)
    }
  }
  flush()
  result
}
