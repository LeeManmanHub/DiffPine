///|
/// 解析 Git unified diff。行号和新增、删除统计只取自实际区块。@author liy
pub(all) struct PatchLine {
  before : Int32
  after : Int32
  sign : String
  text : String
}

///|
pub(all) struct Hunk {
  heading : String
  lines : Array[PatchLine]
}

///|
pub(all) struct Patch {
  hunks : Array[Hunk]
  meta : Array[String]
  plus : Int32
  minus : Int32
  binary : Bool
}

///|
pub fn number(value : StringView) -> Int32 {
  @string.parse_int(value) catch {
    _ => 0
  }
}

///|
fn first_line(value : StringView) -> Int32 {
  match value[1:].before(",") {
    Some(n) => number(n)
    None => number(value[1:])
  }
}

///|
/// 保留空行和文件尾提示，避免把正文中的 +++ 或 --- 误判为文件头。
pub fn parse_patch(text : String) -> Patch {
  let hunks : Array[Hunk] = []
  let meta : Array[String] = []
  let mut before = 0
  let mut after = 0
  let mut plus = 0
  let mut minus = 0
  let mut binary = false
  let mut rows : Array[PatchLine] = []
  for source in text.split("\n") {
    let line = source.trim_end(chars="\r")
    if line.has_prefix("@@ -") {
      let parts = line.split(" ").to_array()
      if parts.length() >= 4 && parts[2].has_prefix("+") {
        before = first_line(parts[1])
        after = first_line(parts[2])
        rows = []
        hunks.push({ heading: line.to_owned(), lines: rows, })
      }
      continue
    }
    if hunks.is_empty() {
      if line.has_prefix("Binary files ") || line.has_prefix("GIT binary patch") {
        binary = true
      } else if line != "" &&
        !line.has_prefix("diff --git ") &&
        !line.has_prefix("index ") &&
        !line.has_prefix("--- ") &&
        !line.has_prefix("+++ ") {
        meta.push(line.to_owned())
      }
      continue
    }
    if line.is_empty() {
      continue
    }
    let sign = line[:1].to_owned()
    let body = line[1:].to_owned()
    match sign {
      "+" => {
        rows.push({ before: 0, after, sign, text: body, })
        plus += 1
        after += 1
      }
      "-" => {
        rows.push({ before, after: 0, sign, text: body, })
        minus += 1
        before += 1
      }
      " " => {
        rows.push({ before, after, sign, text: body, })
        before += 1
        after += 1
      }
      "\\" =>
        rows.push({
          before: 0,
          after: 0,
          sign,
          text: "文件末尾没有换行符",
        })
      _ => ()
    }
  }
  { hunks, meta, plus, minus, binary, }
}

///|
/// 分栏时同一段内的删除、插入行相互对齐，较短的一侧补空槽。
pub fn pair_lines(lines : Array[PatchLine]) -> Array[(PatchLine?, PatchLine?)] {
  let out : Array[(PatchLine?, PatchLine?)] = []
  let removed : Array[PatchLine] = []
  let added : Array[PatchLine] = []
  fn flush() -> Unit {
    for i = 0; i < removed.length() || i < added.length(); i = i + 1 {
      out.push((removed.get(i), added.get(i)))
    }
    removed.clear()
    added.clear()
  }
  for row in lines {
    match row.sign {
      "-" => removed.push(row)
      "+" => added.push(row)
      _ => {
        flush()
        out.push((Some(row), Some(row)))
      }
    }
  }
  flush()
  out
}

///|
/// 解析零上下文差异。Git 插入点使用前一行行号，非空片段则从一开始计数。
fn coordinate(field : StringView) -> (Int32, Int32)? {
  if field.length() < 2 {
    return None
  }
  let parts = field[1:].split(",").to_array()
  guard parts.length() == 1 || parts.length() == 2 else { return None }
  let start = @string.parse_int(parts[0]) catch { _ => return None }
  let count = if parts.length() == 1 {
    1
  } else {
    @string.parse_int(parts[1]) catch {
      _ => return None
    }
  }
  if count < 0 || start < 0 || (count > 0 && start == 0) {
    return None
  }
  Some((if count == 0 { start } else { start - 1 }, count))
}

///|
/// 只提取真正的区块标题，保留插入和删除的空区间。超限时返回 None。
pub fn edit_ranges(raw : String, limit~ : Int32 = 2500) -> Array[Array[Int32]]? {
  let result = []
  for row in raw.split("\n") {
    if !row.has_prefix("@@ -") {
      continue
    }
    let fields = row.split(" ").take(4).to_array()
    guard fields.length() == 4 && fields[2].has_prefix("+") && fields[3] == "@@" else {
      return None
    }
    guard coordinate(fields[1]) is Some((start, removed)) &&
      coordinate(fields[2]) is Some((dest, added)) else {
      return None
    }
    if result.length() >= limit {
      return None
    }
    result.push([start, removed, dest, added])
  }
  Some(result)
}

///|
/// 只从可信的 Git 原始补丁中选取一个块。逐段记录原始 UTF-16 偏移，不重组行尾。
pub fn extract_hunk(text : String, index : Int32) -> String? {
  if index < 0 {
    return None
  }
  let mut header = -1
  let mut pos = 0
  let mut current = -1
  let mut start = -1
  for line in text.split("\n") {
    if line.has_prefix("diff --git ") && pos != 0 {
      return None
    }
    if line.has_prefix("@@ -") {
      if header < 0 {
        header = pos
      }
      current += 1
      if current == index {
        start = pos
      }
      if current > index && start >= 0 {
        return Some(text[:header].to_owned() + text[start:pos].to_owned())
      }
    }
    pos += line.length() + 1
  }
  if start < 0 {
    None
  } else {
    Some(text[:header].to_owned() + text[start:].to_owned())
  }
}
