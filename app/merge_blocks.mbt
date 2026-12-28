///|
/// Git 提供两组相对于祖先的零上下文改动。这里按区间重叠划分三方可操作代码块。@author liy
#derive(@json.FromJson, ToJson)
struct ConflictFile {
  path : String
  version : String
  ancestor : String
  left : String
  right : String
  working : String
  leftName : String
  rightName : String
  remoteSource : Bool
  leftId : String
  baseId : String
  rightId : String
  leftExists : Bool
  rightExists : Bool
  baseExists : Bool
  present : Bool
  text : Bool
  marked : Bool
  bom : Bool
  eol : String
  note : String
  draft : String
  leftEdits : Array[Array[Int32]]
  rightEdits : Array[Array[Int32]]
}

///|
#derive(ToJson)
struct MergeBlock {
  kind : String
  base : String
  left : String
  right : String
  suggestion : String
}

///|
struct SideEdit {
  start : Int32
  stop : Int32
  delta : Int32
  first : Bool
}

///|
/// 保留每行的换行符，插入、删除、无末行换行与空文件可以精确还原。
fn merge_lines(text : String) -> Array[String] {
  let result : Array[String] = []
  let pieces = text.split("\n").to_array()
  for i, piece in pieces {
    if i + 1 < pieces.length() {
      result.push(piece.to_owned() + "\n")
    } else if piece.length() != 0 {
      result.push(piece.to_owned())
    }
  }
  result
}

///|
fn line_range(lines : Array[String], start : Int32, count : Int32) -> String {
  let out = StringBuilder()
  for i = start; i < start + count; i = i + 1 {
    out.write_string(lines[i])
  }
  out.to_string()
}

///|
/// 计算单侧实际替换的字符范围。按 Unicode 字符比较，避免截断表情或生僻字。
fn char_span(base : Array[Char], other : Array[Char]) -> (Int32, Int32, String) {
  let mut a = 0
  let mut b = 0
  let limit = base.length().min(other.length())
  while a < limit && base[a] == other[a] {
    a += 1
  }
  while b + a < limit &&
        base[base.length() - 1 - b] == other[other.length() - 1 - b] {
    b += 1
  }
  (a, base.length() - b, String::from_array(other[a:other.length() - b]))
}

///|
/// 仅当两侧编辑范围能严格分离时给出建议，是否使用始终由用户决定。
fn simple_merge(base : String, left : String, right : String) -> String {
  if base == "" ||
    left == "" ||
    right == "" ||
    base.length() + left.length() + right.length() > 64000 {
    return ""
  }
  let original = base.to_array()
  let a = char_span(original, left.to_array())
  let b = char_span(original, right.to_array())
  let (first, second) = if a.0 < b.0 { (a, b) } else { (b, a) }
  if first.0 == second.0 || first.1 > second.0 {
    return ""
  }
  String::from_array(original[:first.0]) +
  first.2 +
  String::from_array(original[first.1:second.0]) +
  second.2 +
  String::from_array(original[second.1:])
}

///|
fn make_merge_block(
  base : String,
  left : String,
  right : String,
  force~ : Bool = false,
) -> MergeBlock {
  let kind = if force {
    "conflict"
  } else if left == right {
    if left == base {
      "same"
    } else {
      "both"
    }
  } else if left == base {
    "right"
  } else if right == base {
    "left"
  } else {
    "conflict"
  }
  let suggestion = if kind == "conflict" && !force {
    simple_merge(base, left, right)
  } else {
    ""
  }
  { kind, base, left, right, suggestion, }
}

///|
/// 校验两列行号和长度。一旦输入不连续，降级到整份三方比较，绝不漏掉文件内容。
fn collect_ranges(
  changes : Array[Array[Int32]],
  first : Bool,
  source : Int32,
  dest : Int32,
  out : Array[SideEdit],
) -> Bool {
  let mut shift = 0
  let mut stop = 0
  for row in changes {
    if row.length() != 4 ||
      row.any(n => n < 0) ||
      row[0] < stop ||
      row[0] + row[1] > source ||
      row[2] != row[0] + shift ||
      row[2] + row[3] > dest {
      return false
    }
    stop = row[0] + row[1]
    shift += row[3] - row[1]
    out.push({ start: row[0], stop, delta: row[3] - row[1], first, })
  }
  source + shift == dest
}

///|
fn merge_blocks(
  base : String,
  left : String,
  right : String,
  a : Array[Array[Int32]],
  b : Array[Array[Int32]],
  force~ : Bool = false,
) -> Array[MergeBlock] {
  fn fallback() -> Array[MergeBlock] {
    [make_merge_block(base, left, right, force=true)]
  }
  if force {
    return fallback()
  }
  let src = merge_lines(base)
  let lhs = merge_lines(left)
  let rhs = merge_lines(right)
  let edits : Array[SideEdit] = []
  if !collect_ranges(a, true, src.length(), lhs.length(), edits) ||
    !collect_ranges(b, false, src.length(), rhs.length(), edits) {
    return fallback()
  }
  edits.sort_by((x, y) => x.start.compare(y.start))
  let out : Array[MergeBlock] = []
  let mut i = 0
  let mut seen = 0
  let mut l = 0
  let mut r = 0
  while i < edits.length() {
    let start = edits[i].start
    let gap = start - seen
    if gap > 0 {
      let common = line_range(src, seen, gap)
      if common != line_range(lhs, l, gap) || common != line_range(rhs, r, gap) {
        return fallback()
      }
      out.push(make_merge_block(common, common, common))
      l += gap
      r += gap
    }
    let mut stop = start
    let mut dl = 0
    let mut dr = 0
    // 同一点插入、相交、相接或被第三段跨越的改动视为一组。
    while i < edits.length() && edits[i].start <= stop {
      let edit = edits[i]
      if edit.first {
        dl += edit.delta
      } else {
        dr += edit.delta
      }
      stop = stop.max(edit.stop)
      i += 1
    }
    let n = stop - start
    if n + dl < 0 ||
      n + dr < 0 ||
      l + n + dl > lhs.length() ||
      r + n + dr > rhs.length() {
      return fallback()
    }
    out.push(
      make_merge_block(
        line_range(src, start, n),
        line_range(lhs, l, n + dl),
        line_range(rhs, r, n + dr),
      ),
    )
    seen = stop
    l += n + dl
    r += n + dr
  }
  let tail = line_range(src, seen, src.length() - seen)
  if tail != line_range(lhs, l, lhs.length() - l) ||
    tail != line_range(rhs, r, rhs.length() - r) {
    return fallback()
  }
  if tail != "" {
    out.push(make_merge_block(tail, tail, tail))
  }
  if out.is_empty() || out.all(p => p.kind == "same") {
    return fallback()
  }
  out
}
