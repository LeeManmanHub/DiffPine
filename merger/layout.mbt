///|
/// 合并工作区的静态控件。图标、标题、快捷键均为内部常量，用户内容由 DOM 绑定。@author liy
fn icon(key : String) -> String {
  let path = match key {
    "back" => "M14 5l-7 7 7 7"
    "up" => "M5 15l7-7 7 7"
    "down" => "M5 9l7 7 7-7"
    "left" => "M13 6l-6 6 6 6M7 12h13"
    "right" => "M11 6l6 6-6 6M4 12h13"
    "close" => "M6 6l12 12M6 18L18 6"
    "tick" => "M4 12l5 5L20 6"
    "undo" => "M9 5L3 11l6 6M4 11h8c6 0 8 3 8 8"
    "redo" => "M15 5l6 6-6 6m5-6h-8c-6 0-8 3-8 8"
    "both" => "M3 6l5 6-5 6M21 6l-5 6 5 6M12 4v16"
    "search" => "M16 16l5 5M10 3a7 7 0 1 1 0 14 7 7 0 1 1 0-14Z"
    "compare" =>
      "M12 3v18M8 5H4a1 1 0 0 0-1 1v12a1 1 0 0 0 1 1h4M16 5h4a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1h-4"
    "settings" =>
      "M3 6h5m4 0h9M3 12h11m4 0h3M3 18h4m4 0h10M8 4h4v4H8zM14 10h4v4h-4zM7 16h4v4H7z"
    "sync" =>
      "M9 15l6-6M8 10l-3 3a4.2 4.2 0 0 0 6 6l3-3M10 8l3-3a4.2 4.2 0 1 1 6 6l-3 3"
    "apply" => "M4 12l5 5L20 6M3 6h6M3 9h3"
    "smart" =>
      "M10 3l2.4 6.6L19 12l-6.6 2.4L10 21l-2.4-6.6L1 12l6.6-2.4zM19 2v6m-3-3h6"
    "more" => "M5 12h.2M12 12h.2M19 12h.2"
    "file" => "M5 3h9l5 5v13H5zM14 3v6h5M8 13h8M8 17h5"
    "edit" => "M5 16L17 4l3 3L8 19l-5 2zM14 7l3 3"
    "branch" =>
      "M6 3v13m2-4q10 0 10-6M6 16a2.5 2.5 0 1 0 .1 0M18 2a2.5 2.5 0 1 0 .1 0"
    _ => return ""
  }
  let weight = if key == "more" { "3.8" } else { "1.8" }
  "<svg class=\"i\" aria-hidden=\"true\" viewBox=\"0 0 24 24\"><path d=\"\{path}\" stroke-width=\"\{weight}\"/></svg>"
}

///|
fn button(
  cmd : String,
  key : String,
  label : String,
  hint : String,
  css~ : String = "",
) -> String {
  let classes = css + (if label == "" { " square" } else { "" })
  let name = if label == "" { hint } else { label }
  let text = if label == "" { "" } else { "<span>" + label + "</span>" }
  "<button type=\"button\" data-merge=\"\{cmd}\" class=\"btn \{classes}\" title=\"\{hint}\" aria-label=\"\{name}\">" +
  icon(key) +
  text +
  "</button>"
}

///|
fn panel(name : String, label : String) -> String {
  let middle = name == "result"
  let symbol = icon(if middle { "edit" } else { "branch" })
  let heading = "<div class=\"mc-pane-label\">" +
    symbol +
    "<b>" +
    label +
    "</b></div>"
  let extra = if middle {
    "<small id=\"mc-result-note\">可编辑</small><small id=\"mc-encoding\"></small>"
  } else {
    "<span id=\"mc-\{name}-label\" class=\"truncate\"></span>" +
    button(
      "take-" + name,
      "",
      "整份采用",
      "整份替换，含非冲突内容",
      css="mc-whole",
    )
  }
  "<div class=\"mc-pane mc-\{name}\"><div class=\"mc-pane-head\">" +
  heading +
  extra +
  "</div><div class=\"mc-code\" id=\"mc-\{name}\"></div></div>"
}

///|
fn lane(name : String, label : String) -> String {
  "<div class=\"mc-lane mc-\{name}\"><div class=\"mc-handle\" role=\"separator\" tabindex=\"0\" aria-label=\"调整\{label}栏宽度\" aria-orientation=\"vertical\" title=\"拖动调整宽度，双击恢复均分\" data-resize=\"\{name}\"></div><div class=\"mc-controls\" id=\"mc-\{name}-lane\"></div></div>"
}

///|
fn checkbox(key : String, label : String) -> String {
  "<label>\{label}<input data-pref=\"\{key}\" aria-label=\"\{label}\" type=\"checkbox\" role=\"switch\"></label>"
}

///|
fn select_option(
  key : String,
  label : String,
  options : Array[Int32],
) -> String {
  let markup = options.map(n => "<option value=\"\{n}\">\{n}</option>").join("")
  "<label>\{label}<select data-pref=\"\{key}\" aria-label=\"\{label}\">\{markup}</select></label>"
}

///|
fn settings() -> String {
  "<div class=\"mc-pop scroll\" id=\"mc-prefs\" hidden><b>合并偏好</b>" +
  select_option("size", "代码字号", [11, 12, 13, 14, 15, 16, 18, 20]) +
  select_option("tab", "缩进宽度", [2, 4, 8]) +
  checkbox("numbers", "显示行号") +
  checkbox("wrap", "自动换行") +
  checkbox("spaces", "显示空格与制表符") +
  checkbox("syntax", "语法高亮") +
  checkbox("words", "突出行内差异") +
  checkbox("sync", "联动滚动") +
  checkbox("advance", "处理后跳到下个待办") +
  checkbox("auto", "打开时合入非冲突改动") +
  "<small>自动合入从下次打开文件时生效。拖动分隔线可调整列宽。</small>" +
  button(
    "reset-prefs", "", "恢复默认偏好", "恢复默认偏好和三栏宽度",
  ) +
  "</div>"
}

///|
/// 查找工具栏独立占满一行，保证各栏的垂直坐标一致。
fn search_slot(id : String, label : String) -> String {
  "<div class=\"mc-search-slot\" id=\"mc-find-\{id}\" data-label=\"\{label}\"></div>"
}

///|
#export_name("layout")
pub fn layout() -> String {
  "<div class=\"mc-work\"><div class=\"mc-top\">" +
  button("leave", "back", "所有冲突", "返回冲突列表 · Esc") +
  "<i></i><div class=\"mc-file\">" +
  icon("file") +
  "<strong class=\"truncate\" id=\"mc-filename\"></strong><small class=\"truncate\" id=\"mc-path\"></small></div>" +
  "<div class=\"mc-progress\"><span id=\"mc-ring\" role=\"progressbar\" aria-label=\"当前文件合并进度\" aria-valuemin=\"0\" aria-valuemax=\"100\"></span><span id=\"mc-count\" role=\"status\"></span></div><i></i>" +
  button("undo", "undo", "", "撤销 · Ctrl+Z") +
  button("redo", "redo", "", "重做 · Ctrl+Y") +
  button("search", "search", "", "查找与替换 · Ctrl+F") +
  button(
    "compare",
    "compare",
    "版本对比",
    "比较任意两个版本",
    css="outlined",
  ) +
  button("settings", "settings", "", "合并偏好") +
  "</div>" +
  "<div class=\"mc-tools\"><div class=\"mc-jump\">" +
  button("prev", "up", "", "上一处 · Shift+F7") +
  "<button type=\"button\" id=\"mc-index\" data-merge=\"locate\" title=\"定位到当前区块\"></button>" +
  button("next", "down", "", "下一处 · F7") +
  "</div>" +
  button("filter", "", "跳过已处理", "仅在待处理区块之间跳转") +
  "<i></i>" +
  "<span id=\"mc-status\" class=\"truncate\"></span><span class=\"mc-fill\"></span>" +
  button(
    "bulk", "apply", "合入非冲突改动", "合入所有尚未处理的非冲突改动",
  ) +
  button(
    "smart", "smart", "简单合并", "本块两侧改动不重叠时，尝试自动合并",
  ) +
  button("sync", "sync", "", "联动滚动") +
  button("more", "more", "", "更多合并操作") +
  "</div>" +
  search_slot("left", "查找本地") +
  search_slot("result", "查找结果") +
  search_slot("right", "查找传入") +
  "<div class=\"mc-split\">" +
  panel("left", "本地") +
  lane("left", "本地") +
  panel("result", "合并结果") +
  lane("right", "传入") +
  panel("right", "远端 / 传入") +
  "<div class=\"mc-map\" role=\"group\" aria-label=\"改动位置，点按跳转\"></div></div>" +
  "<div class=\"mc-actions\">" +
  button(
    "left",
    "right",
    "采用本地",
    "当前块使用本地版本 · Alt+←",
    css="mc-local",
  ) +
  button("lr", "both", "保留双方", "当前块先本地，后传入") +
  button(
    "right",
    "left",
    "采用传入",
    "当前块使用传入版本 · Alt+→",
    css="mc-remote",
  ) +
  "<i></i>" +
  button("base", "", "采用祖先", "当前块使用共同祖先") +
  button(
    "manual",
    "tick",
    "确认手改",
    "标记当前块已手动解决 · Alt+Enter",
    css="mc-confirm-edit",
  ) +
  button("reset", "undo", "", "重置本块") +
  "<span class=\"mc-fill\"></span><small id=\"mc-cursor\"></small></div>" +
  "<div class=\"mc-bottom\"><svg class=\"coast\" aria-hidden=\"true\"><use href=\"#i-coast\"/></svg><span id=\"mc-message\" class=\"truncate\" role=\"status\"></span><span class=\"mc-fill\"></span>" +
  button(
    "save",
    "",
    "保存草稿并关闭",
    "只保存本机草稿，不写仓库 · Ctrl+S",
    css="outlined",
  ) +
  button(
    "apply",
    "",
    "应用结果",
    "备份、写入并暂存 · Ctrl+Enter",
    css="primary",
  ) +
  "</div></div>" +
  settings() +
  "<div id=\"mc-menu\" class=\"mc-pop mc-menu scroll\" hidden></div>" +
  "<div class=\"mc-compare\" hidden><div class=\"mc-top\">" +
  button("back", "back", "返回合并", "关闭对比 · Esc") +
  "<b class=\"truncate\" id=\"mc-compare-file\"></b><span class=\"mc-fill\"></span><small>只读对比</small></div>" +
  "<div class=\"mc-pickers\"><select aria-label=\"对比左侧\" id=\"mc-a\"></select><select aria-label=\"对比右侧\" id=\"mc-b\"></select></div>" +
  search_slot("a", "查找左侧") +
  search_slot("b", "查找右侧") +
  "<div class=\"mc-comparison\"></div></div>" +
  "<div class=\"mc-scrim\" hidden><div class=\"mc-alert\" role=\"alertdialog\" aria-modal=\"true\" aria-labelledby=\"mc-question\" aria-describedby=\"mc-description\">" +
  "<div class=\"mc-alert-head\"><svg class=\"coast\" aria-hidden=\"true\"><use href=\"#i-coast\"/></svg><h3 id=\"mc-question\"></h3></div><p id=\"mc-description\"></p><div id=\"mc-options\"></div></div></div>"
}
