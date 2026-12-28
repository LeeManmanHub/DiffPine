///|
/// 解析 Git unified diff。行号和新增、删除统计只取自实际区块。@author liy
struct PatchLine {
  before : Int32
  after : Int32
  sign : String
  text : String
}

///|
struct Hunk {
  heading : String
  lines : Array[PatchLine]
}

///|
struct Patch {
  hunks : Array[Hunk]
  meta : Array[String]
  plus : Int32
  minus : Int32
  binary : Bool
}

///|
fn number(value : StringView) -> Int32 {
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
fn parse_patch(text : String) -> Patch {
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
fn pair_lines(lines : Array[PatchLine]) -> Array[(PatchLine?, PatchLine?)] {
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
