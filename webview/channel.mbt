///|
/// WebView2 只接收结构化消息，响应按请求编号分发，关闭窗口单独处理。@author liy
using @dom {type Node, type Event, by_id, body}

///|
priv struct Channel {
  callbacks : Map[Int32, (Bool, String) -> Unit]
  mut id : Int32
  mut initialized : Bool
  mut handler : (String, String) -> Unit
  mut activate : Int32
  mut toast : Int32
  mut composing : Bool
  mut previous : String
  mut time : Double
}

///|
let channel : Channel = {
  callbacks: Map([]),
  id: 0,
  initialized: false,
  handler: fn(_, _) { () },
  activate: 0,
  toast: 0,
  composing: false,
  previous: "",
  time: 0.0,
}

///|
extern "js" fn expose(
  bind : ((String, String) -> Unit) -> Unit,
  native : (String, String, String, String, (Bool, String) -> Unit) -> Unit,
  put : (String, String) -> Unit,
  effect : (String, String) -> Unit,
  load : (String) -> String,
  save : (String, String) -> Unit,
  parse : (String) -> String,
) -> Unit =
  #| (bind,native,put,effect,load,save,parseTime)=>{
  #|   const editorState=kind=>window.chrome?.webview?.postMessage(JSON.stringify({id:0,action:'editorState',kind}));
  #|   window.diffpine={bind,native,put,effect,load,save,parseTime,editorState};
  #| }

///|
extern "js" fn listen(cb : (Int32, Bool, String) -> Unit) -> Unit =
  #| cb=>window.chrome?.webview?.addEventListener('message',e=>{
  #|   const msg=JSON.parse(e.data);
  #|   cb(msg.id,!!msg.ok,msg.id===0?msg.command:(msg.ok?JSON.stringify(msg.data):String(msg.data)));
  #| })

///|
extern "js" fn post(
  id : Int32,
  action : String,
  repo : String,
  token : String,
  params : String,
) -> Bool =
  #| (id,action,repo,token,params)=>{
  #|   const view=window.chrome?.webview;
  #|   if (!view) {return false;}
  #|   view.postMessage(JSON.stringify({...JSON.parse(params),id,action,repo,token}));
  #|   return true;
  #| }

///|
extern "js" fn exit_editor() -> Unit =
  #| ()=>window.diffpineMerge?.command('exit')

///|
fn request(
  action : String,
  repo : String,
  token : String,
  params : String,
  callback : (Bool, String) -> Unit,
) -> Unit {
  channel.id += 1
  let id = channel.id
  channel.callbacks[id] = callback
  if !post(id, action, repo, token, params) {
    channel.callbacks.remove(id)
    callback(false, "请从 DiffPine.exe 打开 DiffPine。")
  }
}

///|
fn respond(id : Int32, ok : Bool, text : String) -> Unit {
  if id == 0 && text == "watch-unavailable" {
    note("文件系统监听不可用，按 F5 刷新项目。", true)
    return
  }
  if id == 0 && text == "watch" {
    if channel.composing {
      send("watch-later")
    } else {
      send(text)
    }
    return
  }
  if id == 0 && text == "exit" {
    exit_editor()
    return
  }
  guard channel.callbacks.get(id) is Some(callback) else { return }
  channel.callbacks.remove(id)
  callback(ok, text)
  channel.initialized = true
}

///|
fn send(key : String, value~ : String = "") -> Unit {
  (channel.handler)(key, value)
}

///|
extern "js" fn load(key : String) -> String =
  #| key=>{try{return localStorage.getItem('zhilan:'+key)||'';}catch{return '';}}

///|
extern "js" fn store(key : String, text : String) -> Bool =
  #| (key,text)=>{try{localStorage.setItem('zhilan:'+key,text);return true;}catch{return false;}}

///|
fn save(key : String, text : String) -> Unit {
  if !store(key, text) {
    note("本地设置存储空间不足，部分偏好未保存。", true)
  }
}

///|
extern "js" fn local_time(raw : String) -> FixedArray[Int32] =
  #| raw=>{
  #|   const d=new Date(Number(raw));
  #|   if (!Number.isFinite(d.valueOf())) { return []; }
  #|   return [d.getFullYear(),d.getMonth()+1,d.getDate(),d.getHours(),d.getMinutes()];
  #| }

///|
fn parse_time(raw : String) -> String {
  let date = local_time(raw)
  if date.length() != 5 {
    return ""
  }
  fn pair(n : Int32) -> String {
    if n < 10 {
      "0\{n}"
    } else {
      n.to_string()
    }
  }
  "\{date[0]}-\{pair(date[1])}-\{pair(date[2])} \{pair(date[3])}:\{pair(date[4])}"
}

///|
fn note(text : String, error : Bool) -> Unit {
  @dom.cancel_delay(channel.toast)
  let dialog = by_id("dialog")
  if dialog.flag("open") {
    let mut hint = dialog.find(".dialog-note")
    if !hint.exists() {
      hint = @dom.create("div")
      hint.put("className", "dialog-note")
      hint.attr("role", "alert")
      dialog.find(".modal-head").insert("after", hint)
    }
    hint.toggle("success", !error)
    hint.put("textContent", text)
    return
  }
  let toast = by_id("toast")
  toast.put("textContent", text)
  toast.put("className", if error { "error" } else { "" })
  toast.set_flag("hidden", false)
  channel.toast = @dom.delay(
    fn() { toast.set_flag("hidden", true) },
    if error {
      10500
    } else {
      2850
    },
  )
}

///|
fn main {
  expose(
    fn(cb) { channel.handler = cb },
    request,
    put,
    effect,
    load,
    save,
    parse_time,
  )
  listen(respond)
  by_id("toast").on("click", fn(_) { by_id("toast").set_flag("hidden", true) })
  @dom.on_window("error", fn(event) {
    let message = event.str("message")
    note(if message == "" { "界面加载失败" } else { message }, true)
  })
  diff.observer = Some(@dom.resize(schedule))
  body().put_data("dock", load("dock"))
  bind_events()
  bind_grip()
}
