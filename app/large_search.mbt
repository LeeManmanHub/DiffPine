///|
/// 流式检索较大的统一差异。一次只保留当前段和上一段末尾的小片段。@author liy
struct ScanPosition {
  mut old_line : Int32
  mut new_line : Int32
  mut body : Bool
  mut carry : String
  mut key : String
  mut pending : Bool
}

///|
fn scan_start() -> ScanPosition {
  { old_line: 0, new_line: 0, body: false, carry: "", key: "", pending: false, }
}

///|
/// 页面读取按 UTF-8 字节寻址，界面高亮按 UTF-16 字符位置寻址。
fn patch_bytes(text : StringView) -> Int32 {
  let mut bytes = 0
  for c in text {
    let n = c.to_int()
    bytes += if n < 128 {
      1
    } else if n < 2048 {
      2
    } else if n < 65536 {
      3
    } else {
      4
    }
  }
  bytes
}

///|
/// 片段起点不拆开代理对。即使一行跨过多段，也能通过字节偏移直接定位。
fn slice_start(text : String, i : Int32) -> Int32 {
  let at = i.max(0).min(text.length())
  if at > 0 && at < text.length() {
    let ch = text[at].to_int()
    if ch >= 56320 && ch <= 57343 {
      return at - 1
    }
  }
  at
}

///|
fn match_snippet(text : String, start : Int32, width : Int32) -> String {
  let begin = slice_start(text, start - 60)
  let end = slice_start(text, start + width + 90)
  text[begin:end].to_owned()
}

///|
fn ScanPosition::advance(self : ScanPosition, line : StringView) -> String {
  if line.has_prefix("diff --git ") {
    self.body = false
  }
  if line.has_prefix("@@ -") {
    let fields = line.split(" ").take(3).to_array()
    if fields.length() == 3 && fields[2].has_prefix("+") {
      self.old_line = number(fields[1][1:].split(",").next().unwrap_or(""))
      self.new_line = number(fields[2][1:].split(",").next().unwrap_or(""))
      self.body = true
    }
    return ""
  }
  if !self.body || line.is_empty() {
    return ""
  }
  if line.has_prefix("+") {
    let key = "+" + self.new_line.to_string()
    self.new_line += 1
    return key
  }
  if line.has_prefix("-") {
    let key = "-" + self.old_line.to_string()
    self.old_line += 1
    return key
  }
  if line.has_prefix(" ") {
    self.new_line += 1
    self.old_line += 1
  }
  ""
}

///|
/// 从匹配附近开始分段，防止某一行远长于普通阅读窗口。跨段匹配只计一次。
fn scan_hits(
  cursor : ScanPosition,
  file : FileVersions,
  offset : Int32,
  page : DiffPage,
) -> Unit {
  let word = if search_code.exact {
    search_code.needle
  } else {
    search_code.needle.to_lower()
  }
  if word == "" {
    return
  }
  let mut start = offset
  for raw in page.text.split("\n") {
    if start >= page.next || search_code.hits.length() >= 1000 {
      break
    }
    let end = start + patch_bytes(raw)
    let continuation = cursor.pending
    if !continuation {
      cursor.key = cursor.advance(raw)
      cursor.carry = ""
    }
    if cursor.key != "" {
      let line = if continuation {
        cursor.carry + raw.to_owned()
      } else {
        raw[1:].to_owned()
      }
      let line_start = if continuation {
        start - patch_bytes(cursor.carry)
      } else {
        start + 1
      }
      let text = if search_code.exact { line } else { line.to_lower() }
      let mut at = 0
      let mut previous = 0
      let mut bytes = line_start
      while at < text.length() && search_code.hits.length() < 1000 {
        guard text[at:].find(word) is Some(p) else { break }
        let pos = at + p
        at = pos + word.length()
        if at <= cursor.carry.length() || pos >= line.length() {
          continue
        }
        let begin = slice_start(line, pos - 60)
        bytes += patch_bytes(line[previous:begin])
        previous = begin
        let sign = if begin == 0 && !continuation { 1 } else { 0 }
        search_code.hits.push({
          path: file.path,
          kind: file.kind,
          version: page.version,
          start: pos - begin + sign,
          snippet: match_snippet(line, pos, word.length()),
          key: cursor.key,
          byte_at: bytes - sign,
        })
      }
      let tail = slice_start(line, line.length() - word.length() - 2)
      cursor.carry = line[tail:].to_owned()
    }
    cursor.pending = end == page.next && page.next < page.total
    start = end + 1
  }
}

///|
fn scan_large(file : FileVersions, serial : Int32, done : () -> Unit) -> Unit {
  let cursor = scan_start()
  let initial = search_code.hits.length()
  fn read_piece(offset : Int32, version : String) -> Unit {
    if serial != search_code.serial || app.dialog != "code-search" {
      return
    }
    request(
      "scanDiff",
      file.payload(offset~, stamp=version),
      fn(page : DiffPage) {
        if serial != search_code.serial || app.dialog != "code-search" {
          return
        }
        if offset == 0 &&
          (
            page.text.contains("\nBinary files ") ||
            page.text.contains("\nGIT binary patch")
          ) {
          search_code.omitted += 1
          done()
          return
        }
        scan_hits(cursor, file, offset, page)
        if page.next < page.total &&
          page.next > offset &&
          search_code.hits.length() < 1000 {
          read_piece(page.next, page.version)
        } else {
          if search_code.hits.length() > initial {
            search_code.matched += 1
          }
          done()
        }
      },
      fail=fn(_) {
        if serial != search_code.serial || app.dialog != "code-search" {
          return
        }
        while search_code.hits.length() > initial {
          ignore(search_code.hits.pop())
        }
        search_code.omitted += 1
        done()
      },
    )
  }
  read_piece(0, "")
}
