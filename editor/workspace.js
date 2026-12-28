/** 三栏联动定位、可拖拽的列宽与逐块合入操作带。@author liy */
import { createPane, paint, measureWrap, position, locate } from './view.js';
import { pending, titles, changeLabel } from './model.js';
import { button } from './layout.js';

const clamp=(v,min,max)=>Math.min(max,Math.max(min,v));
const defaults={size:13,tab:4,wrap:false,spaces:false,syntax:true,numbers:true,words:true,advance:true,
  sync:true,auto:true,filter:true,left:32,right:32};

export function preferences(reset=false) {
  const prefs={...defaults};
  const global=Number(window.zhilan.load('font'));
  if (global>=11 && global<=20) { prefs.size=global; }
  if (!reset) {
    let saved={};
    try { saved=JSON.parse(window.zhilan.load('merge-prefs') || '{}') || {}; } catch { /* 旧配置使用默认值。 */ }
    for (const key of Object.keys(prefs)) {
      if (typeof saved[key]===typeof prefs[key]) { prefs[key]=saved[key]; }
    }
  }
  prefs.size=clamp(Math.round(prefs.size),11,20);
  prefs.line=prefs.size+9;
  if (![2,4,8].includes(prefs.tab)) { prefs.tab=4; }
  prefs.left=clamp(prefs.left,18,50);
  prefs.right=clamp(prefs.right,18,Math.min(50,80-prefs.left));
  return prefs;
}
export function persist(prefs) { window.zhilan.save('merge-prefs',JSON.stringify(prefs)); }

export class Workspace {
  constructor(root,opts,changed,command) {
    this.root=root;
    this.prefs=opts.prefs;
    this.panes={};
    this.connected=true;
    this.suppressed=new WeakMap();
    this.names=['left','result','right'];
    this.resize();
    for (const name of this.names) {
      const p=createPane(root.querySelector('#mc-'+name),{...opts,name},changed);
      this.panes[name]=p;
      const dom=p.view.scrollDOM;
      dom.addEventListener('scroll',()=>{
        if (!this.connected) { return; }
        const suppressed=this.suppressed.get(dom);
        if (this.prefs.sync && this.value && (!suppressed || Math.abs(dom.scrollTop-suppressed.top)>1 ||
            Math.abs(dom.scrollLeft-suppressed.left)>1)) { this.sync(p); }
        this.scheduleLanes();
      },{passive:true});
      p.view.contentDOM.addEventListener('contextmenu',e=>{
        if (!this.value || this.value.full) { return; }
        const pos=p.view.posAtCoords({x:e.clientX,y:e.clientY});
        if (pos==null || !p.view.state.selection.main.empty) { return; }
        const index=locate(this.value.groups,name,pos);
        if (index<0) { return; }
        e.preventDefault();
        command('context',index,e);
      });
    }
    this.view=this.panes.result.view;
    this.setupGrips();
    this.observer=new ResizeObserver(()=>this.scheduleLanes());
    this.observer.observe(root.querySelector('.mc-split'));
  }

  /** 只同步触发用户滚动的栏，忽略代码写入的 scroll 事件，避免在三栏间回跳。 */
  scroll(p,top,left) {
    const el=p.view.scrollDOM;
    el.scrollTop=top;
    if (left!==undefined) { el.scrollLeft=left; }
    this.suppressed.set(el,{top:el.scrollTop,left:el.scrollLeft});
  }

  sync(source) {
    const el=source.view.scrollDOM;
    for (const p of Object.values(this.panes)) {
      if (source===p) { continue; }
      let top=el.scrollTop;
      if (this.value.full) {
        const range=Math.max(1,el.scrollHeight-el.clientHeight);
        const dest=p.view.scrollDOM;
        top=top/range*Math.max(0,dest.scrollHeight-dest.clientHeight);
      }
      this.scroll(p,top,el.scrollLeft);
    }
  }

  setupGrips() {
    const grid=this.root.querySelector('.mc-split');
    for (const grip of grid.querySelectorAll('[data-resize]')) {
      const side=grip.dataset.resize;
      const sign=side==='left'?1:-1;
      const adjust=v=>{
        const other=this.prefs[side==='left'?'right':'left'];
        this.prefs[side]=clamp(v,18,Math.min(50,80-other));
        this.resize();
      };
      let start=0,base=0;
      grip.addEventListener('pointerdown',e=>{
        if (e.button!==0) { return; }
        start=e.clientX; base=this.prefs[side];
        grip.setPointerCapture(e.pointerId);
      });
      grip.addEventListener('pointermove',e=>{
        if (grip.hasPointerCapture(e.pointerId)) { adjust(base+sign*(e.clientX-start)*100/grid.clientWidth); }
      });
      grip.addEventListener('lostpointercapture',()=>persist(this.prefs));
      grip.addEventListener('dblclick',()=>{
        this.prefs.left=defaults.left; this.prefs.right=defaults.right;
        this.resize(); persist(this.prefs);
      });
      grip.addEventListener('keydown',e=>{
        if (['ArrowLeft','ArrowRight'].includes(e.key)) {
          e.preventDefault();
          adjust(this.prefs[side]+sign*(e.key==='ArrowRight'?2:-2));
          persist(this.prefs);
        }
      });
    }
  }

  resize() {
    const {size,left,right}=this.prefs;
    this.prefs.line=size+9;
    for (const [key,v] of Object.entries({size:size+'px',line:this.prefs.line+'px',left:left+'fr',right:right+'fr',center:(100-left-right)+'fr'})) {
      this.root.style.setProperty('--mc-'+key,v);
    }
    this.scheduleLanes();
  }

  configure() {
    this.resize();
    for (const p of Object.values(this.panes)) { p.settings(this.prefs); }
    persist(this.prefs);
  }

  refresh(value,active) {
    this.value=value; this.active=active;
    this.mapKey='';
    paint(this.panes,value,active,this.prefs);
    this.scheduleLanes();
  }

  reveal(index) {
    if (!this.value || this.value.full || !this.value.groups[index]) { return; }
    for (const p of Object.values(this.panes)) {
      const y=position(p,index,this.prefs);
      const el=p.view.scrollDOM;
      this.scroll(p,y-Math.min(140,el.clientHeight*0.3));
    }
    this.scheduleLanes();
  }

  scheduleLanes() {
    if (!this.connected || this.nextPaint) { return; }
    this.nextPaint=requestAnimationFrame(()=>{
      this.nextPaint=0;
      if (this.value && this.connected) {
        if (!this.value.full && measureWrap(this.panes,this.prefs)) {
          paint(this.panes,this.value,this.active,this.prefs);
          if (this.prefs.sync) { this.sync(this.panes.result); }
        }
        this.fillLanes();
      }
    });
  }

  /** 仅渲染可见区的箭头，大文件不会同时创建几千个按钮。 */
  fillLanes() {
    this.drawOverview();
    for (const name of ['left','right']) {
      const pane=this.panes[name], el=pane.view.scrollDOM;
      const lane=this.root.querySelector('#mc-'+name+'-lane');
      const local=name==='left',label=local?'本地':'传入';
      const skip=local?'skipLeft':'skipRight';
      let html='';
      if (!this.value.full) {
        const bottom=el.scrollTop+(el.clientHeight||900);
        const top=el.scrollTop-32;
        let index=0,limit=pane.rows.length;
        while (index<limit) {
          const mid=(index+limit)>>1;
          if (position(pane,mid,this.prefs)<top) { index=mid+1; }
          else { limit=mid; }
        }
        for (let i=index;i<pane.rows.length;i++) {
          const g=this.value.groups[i];
          const y=position(pane,i,this.prefs);
          if (y>bottom) { break; }
          if (g.kind==='both' || g.kind===(local?'right':'left')) { continue; }
          const chosen=g.status===name || ['auto','lr','rl','smart','same'].includes(g.status);
          const css=(this.active===i?' is-current':'')+(pending(g)?' is-pending':'');
          const accepted=button(name,chosen?'tick':local?'right':'left','','第 '+(i+1)+' 块采用'+label,chosen?'is-chosen':'');
          const ignored=button(g.status===skip?'reset':skip,g.status===skip?'undo':'close','',
            '第 '+(i+1)+' 块'+(g.status===skip?'恢复':'忽略')+label,'mc-ignore');
          html+='<div data-block="'+i+'" class="mc-arrow'+css+'" style="top:'+
            (y-el.scrollTop)+'px">'+(local?ignored+accepted:accepted+ignored)+'</div>';
        }
      }
      if (pane.lastArrows!==html) { lane.innerHTML=html; pane.lastArrows=html; }
    }
  }

  /** 把全文各块投影到右侧概览条。密集片段只显示同一位置最需要处理的一处。 */
  drawOverview() {
    const panel=this.root.querySelector('.mc-map');
    const pane=this.panes.result, height=panel.clientHeight;
    const content=pane.view.scrollDOM.scrollHeight;
    const key=[height,content,this.active,this.value.full].join('/');
    if (this.mapKey===key) { return; }
    this.mapKey=key;
    if (!height || !content || this.value.full) { panel.replaceChildren(); return; }
    const spots=new Map();
    for (const g of this.value.groups) {
      const row=pane.rows[g.index];
      const top=Math.floor(Math.max(0,Math.min(height-7,height*row.top/content))/6)*6;
      const rank=g.index===this.active?2:pending(g)?1:0;
      if (!spots.has(top) || spots.get(top).rank<rank) { spots.set(top,{g,rank}); }
    }
    const list=document.createDocumentFragment();
    for (const [top,{g,rank}] of spots) {
      const btn=document.createElement('button');
      btn.type='button'; btn.tabIndex=-1; btn.dataset.merge='locate'; btn.dataset.block=String(g.index);
      btn.className=rank===2?'current':rank===1?'waiting':'done';
      btn.style.top=top+'px';
      btn.title='第 '+(g.index+1)+' 块 · '+changeLabel(g)+' · '+titles[g.status];
      btn.setAttribute('aria-label',btn.title);
      list.append(btn);
    }
    panel.replaceChildren(list);
  }

  destroy() {
    this.connected=false;
    this.observer.disconnect();
    cancelAnimationFrame(this.nextPaint);
    for (const p of Object.values(this.panes)) { p.view.destroy(); }
  }
}
