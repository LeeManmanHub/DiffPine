/** 合并时的确认框、上下文菜单和只读双栏对比。@author liy */
import { compare } from './view.js';
import { button } from './layout.js';
import { pending } from './model.js';

export class Panels {
  constructor(owner) {
    this.owner=owner;
    this.node=owner.get;
    this.scrim=this.node('.mc-scrim');
    this.work=this.node('.mc-work');
    this.menu=this.node('#mc-menu');
    this.prefs=this.node('#mc-prefs');
    this.preview=this.node('.mc-compare');
    this.node('#mc-a').onchange=this.node('#mc-b').onchange=()=>this.drawPreview();
  }

  ask(title,detail,actions) {
    this.hidePopup();
    this.node('#mc-question').textContent=title;
    this.node('#mc-description').textContent=detail;
    const zone=this.node('#mc-options');
    zone.replaceChildren();
    const cancel=document.createElement('button');
    cancel.className='btn outlined';
    cancel.textContent='取消';
    cancel.onclick=()=>this.cancel();
    zone.append(cancel);
    for (const [label,css,run] of actions) {
      const btn=document.createElement('button');
      btn.className='btn '+css;
      btn.textContent=label;
      btn.onclick=()=>{ this.cancel(); run(); };
      zone.append(btn);
    }
    this.work.inert=true;
    this.scrim.hidden=false;
    cancel.focus();
  }

  cancel() {
    this.scrim.hidden=true;
    this.work.inert=false;
    this.node('#mc-options').replaceChildren();
    this.owner.view.focus();
  }

  hidePopup() { this.menu.hidden=true; this.prefs.hidden=true; }

  options() {
    const show=this.prefs.hidden;
    this.hidePopup();
    if (!show) { return; }
    for (const input of this.prefs.querySelectorAll('[data-pref]')) {
      const value=this.owner.prefs[input.dataset.pref];
      if (input.tagName==='SELECT') { input.value=String(value); }
      else { input.checked=!!value; }
    }
    this.prefs.hidden=false;
  }

  showMenu(event) {
    const again=!event && !this.menu.hidden;
    this.hidePopup();
    if (again) { return; }
    const items=[], current=this.owner.current, value=this.owner.value;
    const add=(name,title,key='')=>items.push(button(name,key,title,title));
    if (!value.full && current) {
      if (event) {
        add('left','采用本地','right'); add('right','采用传入','left');
        add('manual','确认手改','tick');add('base','采用祖先');add('reset','重置本块','undo');
      }
      add('lr','先本地，后传入','both');
      add('rl','先传入，后本地','both');
      if (current.suggestion) { add('smart','简单合并当前块','smart'); }
      items.push('<hr>');
      if (value.groups.some(g=>g.kind==='left' && g.status==='wait')) { add('bulk-left','合入本地非冲突改动'); }
      if (value.groups.some(g=>g.kind==='right' && g.status==='wait')) { add('bulk-right','合入传入非冲突改动'); }
      if (value.groups.some(g=>g.suggestion && pending(g) && g.status==='wait')) { add('bulk-smart','合并所有简单冲突','smart'); }
      if (value.groups.some(g=>g.status==='edited')) { add('bulk-edited','确认所有已手改区块','tick'); }
    }
    if (this.owner.doc.present) { add('working','载入工作区文件','file'); }
    add('restart','从共同祖先重新开始','undo');
    add('rebuild','重新合入非冲突改动','apply');
    this.menu.innerHTML=items.join('');
    this.menu.hidden=false;
    const rect=this.owner.root.getBoundingClientRect();
    const x=event ? event.clientX-rect.left : rect.width;
    const y=event ? event.clientY-rect.top : 93;
    this.menu.style.left=Math.max(6,Math.min(x,rect.width-this.menu.offsetWidth-10))+'px';
    this.menu.style.top=Math.max(6,Math.min(y,rect.height-this.menu.offsetHeight-8))+'px';
  }

  startPreview() {
    this.hidePopup();
    const {doc,view}=this.owner;
    this.entries=[
      {label:'本地 · '+(doc.leftExists?doc.leftName:'已删除'),text:doc.left},
      {label:'合并结果 · 当前编辑',text:view.state.doc.toString()},
      {label:'传入 · '+(doc.rightExists?doc.rightName:'已删除'),text:doc.right},
      {label:doc.baseExists?'共同祖先':'共同祖先 · 文件不存在',text:doc.ancestor}
    ];
    if (doc.present) { this.entries.push({label:'当前工作区文件',text:doc.working}); }
    this.node('#mc-compare-file').textContent=doc.path;
    for (const [i,id] of ['#mc-a','#mc-b'].entries()) {
      const select=this.node(id);
      select.replaceChildren();
      for (const [k,item] of this.entries.entries()) { select.add(new Option(item.label,String(k))); }
      select.value=String(i?1:0);
    }
    this.work.inert=true;
    this.preview.hidden=false;
    this.drawPreview();
    this.node('[data-merge="back"]').focus();
  }

  drawPreview() {
    this.comparison?.destroy();
    const target=this.node('.mc-comparison');
    target.replaceChildren();
    const [a,b]=['#mc-a','#mc-b'].map(id=>this.entries[Number(this.node(id).value)]);
    this.comparison=compare(target,this.owner,a,b);
  }

  closePreview() {
    this.comparison?.destroy();
    this.comparison=null; this.entries=null;
    this.node('.mc-comparison').replaceChildren();
    this.work.inert=false;
    this.preview.hidden=true;
    this.owner.view.focus();
  }

  escape() {
    if (!this.scrim.hidden) { this.cancel(); return true; }
    if (!this.prefs.hidden || !this.menu.hidden) { this.hidePopup(); return true; }
    if (!this.preview.hidden) { this.closePreview(); return true; }
    return false;
  }
}
