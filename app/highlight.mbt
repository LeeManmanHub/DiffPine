///|
/// 轻量级行着色与字内差异，处理 Unicode 字符而非拆分 UTF-16 代理对。@author liy
fn keyword(word : String) -> Bool {
  match word {
    "if"
    | "else"
    | "when"
    | "try"
    | "catch"
    | "for"
    | "while"
    | "return"
    | "break"
    | "true"
    | "false"
    | "null"
    | "undefined"
    | "import"
    | "from"
    | "match"
    | "export"
    | "default"
    | "final"
    | "new"
    | "static"
    | "public"
    | "private"
    | "async"
    | "await"
    | "const"
    | "let"
    | "var"
    | "mut"
    | "fn"
    | "function"
    | "struct"
    | "interface"
    | "class"
    | "void"
    | "int"
    | "this"
    | "type"
    | "def"
    | "in"
    | "pub"
    | "as"
    | "SELECT"
    | "FROM"
    | "WHERE"
    | "INSERT"
    | "UPDATE"
    | "ORDER"
    | "BY"
    | "LEFT"
    | "JOIN"
    | "ON"
    | "AND" => true
    _ => false
  }
}

///|
fn syntax(text : String) -> String {
  if text.length() > 1600 || text.is_empty() {
    return h(text)
  }
  let chars = text.to_array()
  let size = chars.length()
  let out = StringBuilder()
  let mut i = 0
  while i < size {
    let c = chars[i]
    let start = i
    let mut cls = ""
    i += 1
    if (c == '/' && i < size && chars[i] == '/') || (c == '#' && start == 0) {
      i = size
      cls = "comment"
    } else if c == '"' || c == '\'' || c.to_int() == 96 {
      while i < size {
        let ch = chars[i]
        i += 1
        if ch == c {
          break
        }
        if ch == '\\' && i < size {
          i += 1
        }
      }
      cls = "string"
    } else if c.is_ascii_alphabetic() || c == '_' || c == '$' {
      while i < size &&
            (
              chars[i].is_ascii_alphabetic() ||
              chars[i].is_ascii_digit() ||
              chars[i] == '_' ||
              chars[i] == '$'
            ) {
        i += 1
      }
      let word = String::from_array(chars[start:i])
      if keyword(word) {
        cls = "keyword"
      } else if i < size && chars[i] == '(' {
        cls = "function"
      }
    } else if c.is_ascii_digit() {
      while i < size && (chars[i].is_ascii_digit() || chars[i] == '.') {
        i += 1
      }
      cls = "number"
    }
    let part = String::from_array(chars[start:i])
    if cls == "" {
      out.write_string(h(part))
    } else {
      out.write_string("<span class='syn-\{cls}'>\{h(part)}</span>")
    }
  }
  out.to_string()
}

///|
/// 只突出同一对替换行的变化部分，避免整行着色掩盖小改动。
fn changed_text(text : String, other : String) -> String {
  if text.length() > 1200 || other.length() > 1200 || text == other {
    return h(text)
  }
  let a = text.to_array()
  let b = other.to_array()
  let mut left = 0
  let mut right = 0
  let n = a.length().min(b.length())
  while left < n && a[left] == b[left] {
    left += 1
  }
  while right + left < n &&
        a[a.length() - right - 1] == b[b.length() - right - 1] {
    right += 1
  }
  if left + right < 3 || left + right == a.length() {
    return h(text)
  }
  let end = a.length() - right
  h(String::from_array(a[:left])) +
  "<mark>" +
  h(String::from_array(a[left:end])) +
  "</mark>" +
  h(String::from_array(a[end:]))
}
