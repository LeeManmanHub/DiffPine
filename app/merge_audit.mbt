///|
/// 保存合并决策和行号，不保存代码。复查只使用本次应用时记录的结果。@author liy
#derive(@json.FromJson)
struct FinalRanges {
  ranges : Array[(Int32, Int32, String)]
  full : Bool
}

///|
#derive(ToJson, @json.FromJson)
struct AuditEntry {
  mode : String
  line : Int32
}

///|
#derive(ToJson, @json.FromJson)
struct AuditFile {
  stamp : String
  entries : Array[AuditEntry]
}

///|
fn audit_key(snap : Snapshot) -> String {
  branch_key("audit", snap) + "|" + snap.head + "|" + snap.mergeHead
}

///|
fn audit_title(key : String) -> String {
  match key {
    "left" => "采用本地"
    "right" => "采用传入"
    "both" => "保留双方"
    "manual" => "手动修改"
    "auto" => "自动合入"
    "base" => "保留祖先"
    "repeat" => "疑似重复"
    _ => "全部"
  }
}

///|
/// 连续同一行或相邻重复片段只做提示，保留合法重复代码的决定权。
fn duplicate_lines(text : String) -> Array[Int32] {
  let lines = text.split("\n").map(s => s.trim().to_owned()).to_array()
  let found = []
  for i = 1; i < lines.length() && found.length() < 80; i = i + 1 {
    if lines[i].length() < 5 {
      continue
    }
    for size = 1
        size <= 6 && size <= i && i + size <= lines.length()
        size = size + 1 {
      if lines[i] != lines[i - size] {
        continue
      }
      let mut same = true
      for k = 1; k < size; k = k + 1 {
        if lines[i + k] != lines[i - size + k] {
          same = false
          break
        }
      }
      if same {
        found.push(i + 1)
        break
      }
    }
  }
  found
}

///|
fn audit_entries(
  mode : String,
  text : String,
  raw : String,
) -> Array[AuditEntry] {
  let entries : Array[AuditEntry] = []
  let doc : FinalRanges = @json.from_json(@json.parse(raw)) catch {
    _ => { ranges: [], full: true, }
  }
  if mode != "manual" || doc.full {
    entries.push({ mode, line: 1, })
  } else {
    let mut pos = 0
    let mut line = 1
    for item in doc.ranges {
      let start = item.0.min(text.length()).max(pos)
      line += text[pos:start].split("\n").count() - 1
      pos = start
      let choice = match item.2 {
        "lr" | "rl" => "both"
        "left" | "right" | "base" | "manual" => item.2
        _ => "auto"
      }
      entries.push({ mode: choice, line, })
    }
  }
  for line in duplicate_lines(text) {
    entries.push({ mode: "repeat", line, })
  }
  entries
}

///|
fn record_audit(
  path : String,
  entries : Array[AuditEntry],
  snap : Snapshot,
) -> Unit {
  let key = audit_key(snap)
  let files : Map[String, AuditFile] = read_saved(key, {})
  files[path] = { stamp: snap.indexStamps.get_or_default(path, ""), entries, }
  save(key, Json(files).stringify())
}

///|
fn audit_dialog(filter : String) -> Unit {
  let files : Map[String, AuditFile] = read_saved(audit_key(app.repo), {})
  let counts : Map[String, Int32] = Map([])
  let rows = StringBuilder()
  let mut shown = 0
  for path, file in files {
    let stamp = app.repo.indexStamps.get_or_default(path, "")
    if file.stamp != stamp || conflicts().any(f => f.path == path) {
      rows.write_string(
        "<p class='subtle'>\{h(path)} · 版本已变，旧决策不计入统计</p>",
      )
      continue
    }
    let items = []
    for item in file.entries {
      counts[item.mode] = counts.get_or_default(item.mode, 0) + 1
      if filter == "" || item.mode == filter {
        items.push(audit_title(item.mode) + " · L" + item.line.to_string())
      }
    }
    if !items.is_empty() {
      shown += 1
      rows.write_string(
        "<div class='audit-row'><b>\{h(path)}</b><p>\{h(items.join("　"))}</p>",
      )
      if stamp != "" {
        rows.write_string(
          button(
            "audit-file",
            "doc",
            "查看提交差异",
            "",
            data=path,
            cls="outlined",
          ),
        )
      } else {
        rows.write_string("<small>相对本地 HEAD 没有暂存差异</small>")
      }
      rows.write_string("</div>")
    }
  }
  let out = StringBuilder()
  out.write_string(
    "<p class='subtle'>按已应用的合并结果统计。整份采用或整份手改计一次，重复提示只检查相邻片段。未经过本编辑器的文件请核对完整暂存区。</p><div class='audit-tabs'>",
  )
  for key in ["", "manual", "both", "left", "right", "auto", "base", "repeat"] {
    let n = counts.get_or_default(key, 0)
    let title = audit_title(key) + (if key == "" { "" } else { " \{n}" })
    out.write_string(
      button(
        "audit",
        "",
        title,
        "",
        data=key,
        cls="outlined" + active(filter == key),
      ),
    )
  }
  out.write_string("</div>" + rows.to_string())
  if shown == 0 {
    out.write_string("<p>此范围内没有合并记录。</p>")
  }
  modal(
    "audit",
    "合并结果复查",
    out.to_string(),
    footer=(if merging() {
        button("conflicts", "", "返回冲突列表", "", cls="outlined")
      } else {
        ""
      }) +
      button(
        "merge-review",
        "box",
        "查看最终提交内容",
        "",
        cls="primary",
      ),
  )
}
