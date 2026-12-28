///|
/// 保留旧版键名。逐个验证类型和值，一个无效偏好不会清空其他偏好。@author liy
extern "js" fn load(key : String) -> String =
  #| key=>window.diffpine.load(key)

///|
extern "js" fn save_prefs(text : String) -> Unit =
  #| text=>window.diffpine.save('merge-prefs',text)

///|
fn Preferences::persist(self : Preferences) -> Unit {
  save_prefs(Json(self).stringify())
}

///|
fn preferences(reset : Bool) -> Preferences {
  let raw = if reset { "{}" } else { load("merge-prefs") }
  let saved : Map[String, Json] = @json.from_json(@json.parse(raw)) catch {
    _ => Map([])
  }
  fn number(key : String, default_value : Double) -> Double {
    guard saved.get(key) is Some(value) else { return default_value }
    @json.from_json(value) catch {
      _ => default_value
    }
  }
  fn checked(key : String, default_value : Bool) -> Bool {
    guard saved.get(key) is Some(value) else { return default_value }
    @json.from_json(value) catch {
      _ => default_value
    }
  }
  let font = @string.parse_int(load("font")) catch { _ => 13 }
  let size = number(
      "size",
      if font >= 11 && font <= 20 {
        font.to_double()
      } else {
        13.0
      },
    )
    .min(20.0)
    .max(11.0)
    .round()
    .to_int()
  let tab = number("tab", 4.0)
  let left = number("left", 32.0).min(50.0).max(18.0)
  let right = number("right", 32.0).min(50.0).min(80.0 - left).max(18.0)
  {
    size,
    line: size + 9,
    tab: if tab == 2.0 || tab == 8.0 {
      tab.to_int()
    } else {
      4
    },
    left,
    right,
    advance: checked("advance", true),
    filter: checked("filter", true),
    sync: checked("sync", true),
    auto: checked("auto", true),
    syntax: checked("syntax", true),
    numbers: checked("numbers", true),
    wrap: checked("wrap", false),
    spaces: checked("spaces", false),
    words: checked("words", true),
  }
}

///|
fn Preferences::checked(self : Preferences, key : String) -> Bool {
  match key {
    "advance" => self.advance
    "filter" => self.filter
    "sync" => self.sync
    "auto" => self.auto
    "syntax" => self.syntax
    "numbers" => self.numbers
    "wrap" => self.wrap
    "spaces" => self.spaces
    "words" => self.words
    _ => false
  }
}

///|
fn Preferences::read_field(self : Preferences, node : Node) -> Unit {
  let yes = node.flag("checked")
  let value = @string.parse_int(node.str("value")) catch { _ => 0 }
  match node.data("pref") {
    "size" if value >= 11 && value <= 20 => self.size = value
    "tab" if [2, 4, 8].contains(value) => self.tab = value
    "advance" => self.advance = yes
    "filter" => self.filter = yes
    "sync" => self.sync = yes
    "auto" => self.auto = yes
    "syntax" => self.syntax = yes
    "numbers" => self.numbers = yes
    "wrap" => self.wrap = yes
    "spaces" => self.spaces = yes
    "words" => self.words = yes
    _ => ()
  }
}

///|
fn Preferences::reset(self : Preferences) -> Unit {
  let defaults = preferences(true)
  self.advance = defaults.advance
  self.filter = defaults.filter
  self.sync = defaults.sync
  self.auto = defaults.auto
  self.syntax = defaults.syntax
  self.numbers = defaults.numbers
  self.wrap = defaults.wrap
  self.spaces = defaults.spaces
  self.words = defaults.words
  self.size = defaults.size
  self.tab = defaults.tab
  self.left = defaults.left
  self.right = defaults.right
}
