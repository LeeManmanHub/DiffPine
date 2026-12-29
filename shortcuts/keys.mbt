///|
/// 桌面工作区命令白名单。合并编辑器使用独立的编辑快捷键。@author liy
pub let commands : Array[(String, String, String)] = [
  ("open", "打开仓库", "Ctrl+O"),
  ("branches", "切换分支", "Ctrl+B"),
  ("focus-filter", "搜索文件", "Ctrl+P"),
  ("refresh", "刷新仓库", "F5"),
  ("prev", "上个文件", "K"),
  ("next", "下个文件", "J"),
  ("seen", "标为已阅", "R"),
  ("next-unseen", "下个未审", "N"),
  ("prev-block", "上个区块", "["),
  ("next-block", "下个区块", "]"),
  ("commit", "确认提交清单", "Ctrl+Enter"),
  ("copy-full", "复制完整路径", "Ctrl+Shift+C"),
  ("reveal", "定位文件", "Ctrl+Shift+E"),
  ("shelves", "临时保存与恢复", "Ctrl+Shift+S"),
  ("read-dir", "连续预览列表", "Ctrl+Shift+L"),
  ("find-code", "搜索改动内容", "Ctrl+Shift+F"),
]

///|
pub fn chord(key : String, ctrl : Bool, shift : Bool) -> String {
  let name = if key == "enter" { "Enter" } else { key.to_upper() }
  (if ctrl { "Ctrl+" } else { "" }) + (if shift { "Shift+" } else { "" }) + name
}

///|
pub fn allowed(code : String) -> Bool {
  let parts = code.split("+").to_array()
  let key = parts[parts.length() - 1].to_owned()
  let ctrl = code.has_prefix("Ctrl+")
  if code != chord(key.to_lower(), ctrl, code.contains("Shift+")) {
    return false
  }
  if key == "Enter" {
    return ctrl
  }
  if ["F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12"].contains(
      key,
    ) {
    return !ctrl
  }
  if key.length() != 1 ||
    !"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789[]".contains(key) {
    return false
  }
  ![
    "Ctrl+X", "Ctrl+C", "Ctrl+V", "Ctrl+Z", "Ctrl+A", "Ctrl+Y", "Ctrl+W", "Ctrl+R",
    "Ctrl+Shift+R", "Ctrl+T", "Ctrl+N",
  ].contains(code)
}

///|
/// 本地偏好损坏或与已有按键冲突时回退默认配置，禁止透传自定义命令。
pub fn bindings(raw : String) -> Map[String, String] {
  let defaults : Map[String, String] = Map([])
  for item in commands {
    defaults[item.0] = item.2
  }
  if raw == "" {
    return defaults
  }
  let saved : Map[String, String] = @json.from_json(@json.parse(raw)) catch {
    _ => return defaults
  }
  let seen : Map[String, Bool] = Map([])
  for item in commands {
    let mut value = saved.get_or_default(item.0, item.2)
    // 老版本允许把 Ctrl+Shift+F 分给其他命令。只给新命令补一个空闲键，保留原有配置。
    if item.0 == "find-code" && !saved.contains(item.0) && seen.contains(value) {
      for key in "GHIJKLMNOPQRSTUVWXYZABCDEF" {
        let candidate = chord(key.to_string(), true, true)
        if allowed(candidate) && !seen.contains(candidate) {
          value = candidate
          saved[item.0] = value
          break
        }
      }
    }
    if !allowed(value) || seen.contains(value) {
      return defaults
    }
    seen[value] = true
  }
  for item in commands {
    defaults[item.0] = saved.get_or_default(item.0, item.2)
  }
  defaults
}
