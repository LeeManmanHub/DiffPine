///|
/// 按 Git line-porcelain 格式解析每一行，保留源码开头的空格和制表符。@author liy
struct LineCredit {
  oid : String
  author : String
  time : String
  summary : String
  line : Int32
  code : String
}

///|
#derive(@json.FromJson)
struct Attribution {
  raw : String
  version : String
  total : Int32
  next : Int32
  removed : Bool
}

///|
fn line_credits(raw : String) -> Array[LineCredit] {
  let rows = []
  let mut oid = ""
  let mut line = 0
  let mut author = ""
  let mut time = ""
  let mut summary = ""
  for field in raw.split("\n") {
    if field.has_prefix("\t") {
      if line > 0 {
        let code = field[1:].trim_end(chars="\r").to_owned()
        rows.push({ oid, author, time, summary, line, code, })
      }
      oid = ""
      line = 0
      author = ""
      time = ""
      summary = ""
    } else if field.has_prefix("author ") {
      author = field[7:].to_owned()
    } else if field.has_prefix("author-time ") {
      time = field[12:].to_owned() + "000"
    } else if field.has_prefix("summary ") {
      summary = field[8:].to_owned()
    } else if line == 0 && !field.is_empty() {
      let pieces = field.split(" ").to_array()
      if pieces.length() >= 3 &&
        (pieces[0].length() == 40 || pieces[0].length() == 64) {
        line = number(pieces[2])
        let id = pieces[0].to_owned()
        if !id.trim(chars="0").is_empty() {
          oid = id
        }
      }
    }
  }
  rows
}

///|
fn credit_html(rows : Array[LineCredit]) -> String {
  let out = StringBuilder()
  let mut previous = "-"
  for row in rows {
    let content = if row.oid == "" {
      "尚未提交"
    } else {
      short_id(row.oid) + "  " + row.author + " · " + local_date(row.time)
    }
    let caption = if row.oid == previous { "" } else { content }
    let detail = if row.oid == "" {
      content
    } else {
      content + "\n" + row.summary
    }
    let click = if row.oid == "" {
      "disabled"
    } else {
      action("blame-revision", row.oid)
    }
    out.write_string(
      "<div class='dp-source-row'><button \{click} class='truncate' aria-label='\{h(detail)}' title='\{h(detail)}'>\{h(caption)}</button><em>\{row.line}</em><code>\{h(row.code)}</code></div>",
    )
    previous = row.oid
  }
  out.to_string()
}

///|
fn blame_page(offset : Int32) -> Unit {
  let pair = inspector.pair
  let request_body = pair.payload(offset~, stamp=inspector.stamp)
  repo_wait("逐行追溯", "正在从本地历史读取行归属…")
  request(
    "blame",
    request_body,
    fn(data : Attribution) {
      busy(false)
      inspector.stamp = data.version
      inspector.offset = offset
      let rows = line_credits(data.raw)
      let target = if data.removed {
        "删除前版本"
      } else if pair.kind == "index" {
        "暂存区"
      } else if pair.kind == "work" {
        "工作区"
      } else {
        short_id(pair.oid)
      }
      let body = "<div class='dp-stack'><span class='dp-sub'>\{target} · \{h(pair.path)}　点击左侧作者查看提交详情</span><div class='dp-credits scroll'>\{credit_html(rows)}</div></div>"
      let before = if offset < 200 { 0 } else { offset - 200 }
      let foot = "<small>第 \{offset+1}–\{data.next} 行，共 \{data.total} 行</small><input id='blame-line' aria-label='行号' type='number' min='1' max='\{data.total}' placeholder='行号'>" +
        button("blame-jump", "", "跳转", "", cls="outlined") +
        button(
          "blame-prev",
          "undo",
          "上一页",
          "",
          cls="outlined",
          off=offset == 0,
          data=before.to_string(),
        ) +
        button(
          "blame-next",
          "arrow",
          "下一页",
          "",
          cls="primary",
          off=data.next >= data.total,
          data=data.next.to_string(),
        )
      modal(
        "blame",
        "逐行追溯 · " + filename(pair.path),
        body,
        footer=foot,
      )
    },
    fail=repo_problem,
  )
}
