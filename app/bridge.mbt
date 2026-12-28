///|
/// WebView2 边界只收发固定命令、JSON 与 DOM 片段。@author liy
extern "js" fn bind(callback : (String, String) -> Unit) -> Unit =
  #| callback => window.diffpine.bind(callback)

///|
extern "js" fn native(
  action : String,
  repo : String,
  token : String,
  params : String,
  callback : (Bool, String) -> Unit,
) -> Unit =
  #| (action, repo, token, params, callback) => window.diffpine.native(action,repo,token,params,callback)

///|
extern "js" fn put(region : String, html : String) -> Unit =
  #| (region, html) => window.diffpine.put(region, html)

///|
extern "js" fn effect(name : String, value : String) -> Unit =
  #| (name, value) => window.diffpine.effect(name, value)

///|
extern "js" fn value(id : String) -> String =
  #| id => document.getElementById(id)?.value || ""

///|
extern "js" fn load(key : String) -> String =
  #| key => window.diffpine.load(key)

///|
extern "js" fn save(key : String, value : String) -> Unit =
  #| (key, value) => window.diffpine.save(key, value)

///|
extern "js" fn local_date(input : String) -> String =
  #| input => window.diffpine.parseTime(input)

///|
fn toast(text : String) -> Unit {
  effect("toast", text)
}

///|
fn report(text : String) -> Unit {
  effect("error", text)
}

///|
fn[T : @json.FromJson] read_saved(key : String, fallback : T) -> T {
  let raw = load(key)
  if raw == "" {
    return fallback
  }
  @json.from_json(@json.parse(raw)) catch {
    _ => fallback
  }
}

///|
/// 响应先按操作对应的结构解析，过期请求由调用方的序号丢弃。
fn[T : @json.FromJson] request(
  action : String,
  payload : Json,
  done : (T) -> Unit,
  fail~ : (String) -> Unit = report,
) -> Unit {
  native(action, app.repo.root, app.repo.token, payload.stringify(), (ok, text) => {
    if !ok {
      fail(text)
      return
    }
    let result : T = @json.from_json(@json.parse(text)) catch {
      err => {
        fail("无法读取本机响应（\{action}）\n\{err}")
        return
      }
    }
    done(result)
  })
}

///|
fn signal(action : String, payload : Json, note : String) -> Unit {
  native(action, app.repo.root, app.repo.token, payload.stringify(), (ok, text) => {
    if !ok {
      report(text)
    } else if note != "" {
      toast(note)
    }
  })
}

///|
fn copy_text(text : String) -> Unit {
  if text != "" {
    signal("copy", { "path": Json(text) }, "已复制到剪贴板")
  }
}
