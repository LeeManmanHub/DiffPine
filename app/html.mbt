///|
/// 所有 Git 文本和本地路径均转为安全的 HTML 文本，不作为脚本执行。@author liy
fn h(text : String) -> String {
  text
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
  .replace_all(old="\"", new="&quot;")
  .replace_all(old="'", new="&#39;")
}

///|
fn icon(name : String) -> String {
  if name == "" {
    ""
  } else {
    "<svg class='i' aria-hidden='true'><use href='#i-\{name}'></use></svg>"
  }
}

///|
fn active(on : Bool) -> String {
  if on {
    " active"
  } else {
    ""
  }
}

///|
fn disabled(on : Bool) -> String {
  if on {
    " disabled"
  } else {
    ""
  }
}

///|
fn action(key : String, data : String) -> String {
  "data-action='\{key}' data-value='\{h(data)}'"
}

///|
fn button(
  key : String,
  glyph : String,
  label : String,
  tip : String,
  data~ : String = "",
  cls~ : String = "",
  off~ : Bool = false,
) -> String {
  let attr = action(key, data)
  let hint = h(if tip == "" { label } else { tip })
  let style = if label == "" { "square " } else { "" }
  "<button type='button' class='btn \{style}\{cls}' \{attr} title='\{hint}' aria-label='\{hint}'\{disabled(off)}>\{icon(glyph)}\{h(label)}</button>"
}

///|
fn empty(glyph : String, title : String, subtitle : String) -> String {
  "<div class='empty'><div class='empty-icon'>\{icon(glyph)}</div><strong>\{h(title)}</strong><p>\{h(subtitle)}</p></div>"
}

///|
fn logo() -> String {
  "<div class='brand'><svg class='logo' viewBox='0 0 36 36'><use href='#brand'></use></svg><strong>枝览 <span>Git</span></strong></div>"
}

///|
fn status_name(code : String) -> String {
  match code {
    "A" => "新增"
    "M" => "修改"
    "D" => "删除"
    "R" => "重命名"
    "C" => "复制"
    "U" => "冲突"
    "?" => "未跟踪"
    "T" => "类型变更"
    _ => "变动"
  }
}

///|
fn badge(code : String) -> String {
  let style = if code == "?" { "new" } else { h(code) }
  "<span class='status st-\{style}' title='\{status_name(code)}'>\{h(code)}</span>"
}

///|
/// 根据扩展名设置文件图标，图标的形状和颜色都能提供视觉线索。
fn file_icon(path : String) -> String {
  let ext = match path.rev_after(".") {
    Some(s) => s.to_owned().to_lower()
    None => ""
  }
  let (color, glyph) = match ext {
    "vue" => ("mint", "vue")
    "tsx" | "ts" | "jsx" | "cs" => ("blue", "code")
    "java" | "html" | "kt" => ("orange", "code")
    "json" | "js" | "mjs" | "yaml" | "yml" => ("gold", "braces")
    "mbt" | "css" | "less" | "scss" | "py" => ("purple", "code")
    "jpg" | "png" | "webp" | "svg" | "gif" => ("mint", "image")
    "md" | "txt" => ("blue", "doc")
    "sql" | "db" => ("orange", "database")
    _ => ("gray", "file")
  }
  "<span class='type \{color}'>\{icon(glyph)}</span>"
}
