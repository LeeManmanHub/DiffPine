///|
/// 对原生 DOM 节点和事件的窄绑定，选择器为空时先检查节点。@author liy
#external
pub type Node

///|
#external
pub type Event

///|
#external
pub type Observer

///|
pub extern "js" fn by_id(id : String) -> Node =
  #| id=>document.getElementById(id)

///|
pub extern "js" fn body() -> Node =
  #| ()=>document.body

///|
pub extern "js" fn root() -> Node =
  #| ()=>document.documentElement

///|
pub extern "js" fn active() -> Node =
  #| ()=>document.activeElement

///|
pub extern "js" fn create(tag : String) -> Node =
  #| tag=>document.createElement(tag)

///|
pub extern "js" fn Node::exists(self : Node) -> Bool =
  #| n=>n!=null

///|
pub extern "js" fn Node::same(self : Node, other : Node) -> Bool =
  #| (a,b)=>a===b

///|
pub extern "js" fn Node::contains(self : Node, child : Node) -> Bool =
  #| (n,c)=>n.contains(c)

///|
pub extern "js" fn Node::matches(self : Node, selector : String) -> Bool =
  #| (n,s)=>!!n?.matches?.(s)

///|
pub extern "js" fn Node::find(self : Node, selector : String) -> Node =
  #| (n,s)=>n?.querySelector(s)

///|
pub extern "js" fn Node::all(
  self : Node,
  selector : String,
) -> FixedArray[Node] =
  #| (n,s)=>Array.from(n.querySelectorAll(s))

///|
pub extern "js" fn Node::closest(self : Node, selector : String) -> Node =
  #| (n,s)=>n?.closest?.(s)

///|
pub extern "js" fn Node::child(self : Node, key : String) -> Node =
  #| (n,k)=>n?.[k]

///|
pub extern "js" fn Node::str(self : Node, key : String) -> String =
  #| (n,k)=>String(n?.[k]??"")

///|
pub extern "js" fn Node::flag(self : Node, key : String) -> Bool =
  #| (n,k)=>!!n?.[k]

///|
pub extern "js" fn Node::number(self : Node, key : String) -> Double =
  #| (n,k)=>Number(n?.[k]??0)

///|
pub extern "js" fn Node::data(self : Node, key : String) -> String =
  #| (n,k)=>n?.dataset?.[k]??""

///|
pub extern "js" fn Node::put_data(
  self : Node,
  key : String,
  value : String,
) -> Unit =
  #| (n,k,v)=>{n.dataset[k]=v}

///|
pub extern "js" fn Node::style(
  self : Node,
  key : String,
  value : String,
) -> Unit =
  #| (n,k,v)=>{n.style.setProperty(k,v)}

///|
pub extern "js" fn Node::attr(
  self : Node,
  key : String,
  value : String,
) -> Unit =
  #| (n,k,v)=>n.setAttribute(k,v)

///|
pub extern "js" fn Node::toggle(self : Node, key : String, on : Bool) -> Unit =
  #| (n,k,v)=>{n.classList.toggle(k,v)}

///|
pub extern "js" fn Node::put(self : Node, key : String, value : String) -> Unit =
  #| (n,k,v)=>{n[k]=v}

///|
pub extern "js" fn Node::set_flag(
  self : Node,
  key : String,
  value : Bool,
) -> Unit =
  #| (n,k,v)=>{n[k]=v}

///|
pub extern "js" fn Node::set_number(
  self : Node,
  key : String,
  value : Double,
) -> Unit =
  #| (n,k,v)=>{n[k]=v}

///|
pub extern "js" fn Node::call(self : Node, key : String) -> Unit =
  #| (n,k)=>n?.[k]?.()

///|
pub extern "js" fn Node::insert(self : Node, key : String, item : Node) -> Unit =
  #| (n,k,v)=>n?.[k](v)

///|
pub extern "js" fn Node::scroll(self : Node, x : Double, y : Double) -> Unit =
  #| (n,x,y)=>n?.scrollTo(x,y)

///|
pub extern "js" fn Node::on(
  self : Node,
  name : String,
  cb : (Event) -> Unit,
) -> Unit =
  #| (n,k,f)=>n.addEventListener(k,f)

///|
pub extern "js" fn Node::rect(self : Node) -> Node =
  #| n=>n.getBoundingClientRect()

///|
pub extern "js" fn Event::target(self : Event) -> Node =
  #| e=>e.target

///|
pub extern "js" fn Event::number(self : Event, key : String) -> Double =
  #| (e,k)=>Number(e[k]??0)

///|
pub extern "js" fn Event::flag(self : Event, key : String) -> Bool =
  #| (e,k)=>!!e[k]

///|
pub extern "js" fn Event::str(self : Event, key : String) -> String =
  #| (e,k)=>String(e[k]??"")

///|
pub extern "js" fn Event::prevent(self : Event) -> Unit =
  #| e=>e.preventDefault()

///|
pub extern "js" fn Event::stop(self : Event) -> Unit =
  #| e=>e.stopPropagation()

///|
pub extern "js" fn on_document(key : String, cb : (Event) -> Unit) -> Unit =
  #| (k,f)=>document.addEventListener(k,f)

///|
pub extern "js" fn on_window(key : String, cb : (Event) -> Unit) -> Unit =
  #| (k,f)=>window.addEventListener(k,f)

///|
pub extern "js" fn resize(cb : () -> Unit) -> Observer =
  #| f=>new ResizeObserver(f)

///|
pub extern "js" fn Observer::observe(self : Observer, n : Node) -> Unit =
  #| (o,n)=>o.observe(n)

///|
pub extern "js" fn Observer::disconnect(self : Observer) -> Unit =
  #| o=>o.disconnect()

///|
pub extern "js" fn frame(cb : () -> Unit) -> Int32 =
  #| f=>requestAnimationFrame(f)

///|
pub extern "js" fn cancel_frame(id : Int32) -> Unit =
  #| id=>cancelAnimationFrame(id)

///|
pub extern "js" fn delay(cb : () -> Unit, time : Int32) -> Int32 =
  #| (f,t)=>setTimeout(f,t)

///|
pub extern "js" fn cancel_delay(id : Int32) -> Unit =
  #| id=>clearTimeout(id)
