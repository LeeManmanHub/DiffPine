/** 枝览 Git 三方合并控制器。仓库读写统一交给 MoonBit 与本机 Git 宿主。@author liy */
import { undo, redo, undoDepth, redoDepth } from '@codemirror/commands';
import { assemble, choose, decisions, transaction, serialize, fromDraft, titles, pending, prepare, changeLabel } from './model.js';
import { locate, searchPane } from './view.js';
import { Workspace, preferences, persist } from './workspace.js';
import { layout } from './layout.js';
import { Panels } from './dialogs.js';

const choices=['left','right','lr','rl','manual','skipLeft','skipRight','base','smart','reset'];

class MergeEditor {
  constructor(data,send) {
    Object.assign(this,data);
    this.send=send;
    this.prefs=preferences();
    this.active=0;
    this.root=document.getElementById('merge-root');
    this.root.innerHTML=layout;
    this.root.setAttribute('aria-label','三栏合并编辑器');
    this.get=selector=>this.root.querySelector(selector);
    this.control=name=>this.get('.mc-work [data-merge="'+name+'"]');
    const base=assemble(this.pieces,this.prefs.auto);
    const restored=fromDraft(this.doc,base);
    this.initial=restored||base;
    this.active=restored && this.initial.value.groups[restored.active] ? restored.active : this.first(this.initial.value);
    this.lastFocus='result';
    this.workspace=new Workspace(this.root,this,(...args)=>this.changed(...args),(...args)=>this.run(...args));
    this.view=this.workspace.view;
    this.panels=new Panels(this);
    this.setup();
    this.refresh();
    this.info(restored?'已恢复本机草稿':this.doc.draft?'草稿无法还原，可从原始版本重新合并。':
      this.doc.note || (this.doc.present && !this.doc.marked ? '工作区已有无标记版本，可在更多菜单载入。' : ''));
    this.revealFrame=requestAnimationFrame(()=>{ if (this.root.isConnected) { this.workspace.reveal(this.active); } });
  }

  get value() { return this.view.state.field(decisions); }
  get current() { return this.value.groups[this.active]; }
  get ready() { return this.value.full ? this.value.confirmed : !this.value.groups.some(pending); }
  get dirty() { return this.value!==this.initial.value || this.view.state.doc.toString()!==this.initial.result; }
  first(v) { return Math.max(0,v.groups.findIndex(pending)); }
  text(id,value) { const node=this.get('#mc-'+id); node.textContent=value; node.title=value; }

  setup() {
    const {doc}=this;
    const parts=doc.path.split('/');
    this.text('filename',parts.pop());
    this.text('path',parts.join('/'));
    this.text('encoding',(doc.bom?'UTF-8 BOM':'UTF-8')+' · '+doc.eol);
    for (const side of ['left','right']) {
      const exists=doc[side+'Exists'];
      const label=this.get('#mc-'+side+'-label');
      label.textContent=exists?doc[side+'Name']:'此侧已删除';
      label.title=doc[side+'Name']+' '+doc[side+'Id'];
      const btn=this.control('take-'+side);
      const name=side==='left'?'本地':'传入';
      btn.setAttribute('aria-label',exists?'整份采用'+name:'按'+name+'删除文件');
      if (!exists) { btn.textContent='按此删除'; btn.classList.add('danger-text'); }
    }
    this.get('.mc-right .mc-pane-label b').textContent=doc.remoteSource?'远端':'传入';
    this.root.onclick=e=>{
      const btn=e.target.closest('button[data-merge]');
      if (!btn || btn.disabled || !this.root.contains(btn)) { return; }
      const row=btn.closest('[data-block]');
      this.run(btn.dataset.merge,row ? Number(row.dataset.block) : null);
    };
    this.root.onpointerdown=e=>{
      if (!e.target.closest('.mc-pop,[data-merge="more"],[data-merge="settings"]')) { this.panels.hidePopup(); }
    };
    this.root.onchange=e=>{
      const key=e.target.dataset.pref;
      if (!key || !Object.hasOwn(this.prefs,key)) { return; }
      this.prefs[key]=e.target.tagName==='SELECT'?Number(e.target.value):e.target.checked;
      this.workspace.configure();
      this.refresh();
    };
    // 点击区块箭头后该按钮可能随滚动立即移出可视区。即使焦点回到了 body，也要保留 F7 等快捷键。
    this.keyHandler=e=>this.keys(e);
    document.addEventListener('keydown',this.keyHandler,true);
  }

  /** 快捷键只在编辑器弹窗中生效，不接管中文输入法的候选按键。 */
  keys(e) {
    if (!this.root.isConnected || e.isComposing || e.keyCode===229) { return; }
    const key=e.key.toLowerCase();
    if (this.sending) { e.preventDefault(); e.stopPropagation(); return; }
    if (key==='escape' && !e.target.closest?.('.cm-panel')) {
      e.preventDefault(); e.stopPropagation(); this.run('leave'); return;
    }
    if (!this.panels.scrim.hidden || !this.panels.preview.hidden || e.target.closest?.('input,select,textarea')) { return; }
    let cmd='';
    if (key==='f7') { cmd=e.shiftKey?'prev':'next'; }
    if (e.ctrlKey || e.metaKey) {
      cmd=({s:'save',enter:'apply',y:'redo',z:e.shiftKey?'redo':'undo',f:'search',h:'replace'})[key]||cmd;
    } else if (e.altKey) { cmd=({arrowleft:'left',arrowright:'right',enter:'manual'})[key]||cmd; }
    if (cmd) { e.preventDefault(); e.stopPropagation(); this.run(cmd); }
  }

  changed(reason,name,u) {
    if (!this.workspace || this.sending) { return; }
    if (reason==='layout') { this.workspace.scheduleLanes(); return; }
    if (u.view.hasFocus) { this.lastFocus=name; }
    if (reason==='change') {
      if (this.value.full) { this.active=0; }
      else if (u.docChanged && u.view.hasFocus) {
        const i=locate(this.value.groups,'result',u.state.selection.main.head);
        if (i>=0) { this.active=i; }
      }
      this.needsPaint=true;
      this.noticeDirty();
      this.hint='';
    } else if (u.selectionSet && !this.value.full) {
      const i=locate(this.value.groups,name,u.state.selection.main.head);
      if (i>=0 && this.active!==i) { this.active=i; this.needsPaint=true; }
    }
    if (!this.updateFrame) {
      this.updateFrame=requestAnimationFrame(()=>{
        this.updateFrame=0;
        if (!this.workspace.connected) { return; }
        if (this.needsPaint) { this.refresh(); }
        else { this.cursor(); }
      });
    }
  }

  noticeDirty() {
    const state=this.dirty?'dirty':'clean';
    if (this.editState!==state) {
      this.editState=state;
      window.zhilan.editorState(state);
    }
  }

  info(message='',error=false) {
    this.hint=message;
    const fallback=this.value.full ? (this.value.confirmed?'已确认整份手改，可以应用。':'编辑跨越区块边界，请确认整份结果，或撤销回到逐块选择。'):
      this.ready?'所有区块已处理，应用后只暂存这个文件。':'点击两侧箭头合入代码，也可以直接编辑中间栏。';
    this.text('message',message||fallback);
    this.get('#mc-message').classList.toggle('is-error',error);
  }

  cursor() {
    const state=this.view.state, pos=state.selection.main.head, line=state.doc.lineAt(pos);
    this.text('cursor','行 '+line.number+'　列 '+(pos-line.from+1));
  }

  refresh() {
    this.needsPaint=false;
    const v=this.value, g=this.current;
    const todo=v.groups.filter(pending).length;
    const smart=!!g?.suggestion && !v.full;
    const bulk=v.groups.filter(k=>['left','right'].includes(k.kind) && k.status==='wait').length;
    this.text('count',this.ready?'全部已处理':v.full?'整份待确认':todo+' 处待处理');
    this.get('#mc-count').classList.toggle('ok',this.ready);
    this.text('index',v.full?'整份':(this.active+1)+' / '+v.groups.length);
    this.text('status',v.full?'整份手改':g ? changeLabel(g)+' · '+titles[g.status]:'无改动');
    this.text('result-note',v.full?'整份手改':this.dirty?'编辑中':'可编辑');
    this.control('undo').disabled=!undoDepth(this.view.state);
    this.control('redo').disabled=!redoDepth(this.view.state);
    this.control('bulk').disabled=v.full || !bulk;
    this.control('smart').disabled=!smart || g.status==='smart';
    this.control('smart').classList.toggle('can-merge',smart && g.status!=='smart');
    for (const key of ['filter','sync']) {
      this.control(key).classList.toggle('active',this.prefs[key]);
      this.control(key).setAttribute('aria-pressed',String(this.prefs[key]));
    }
    this.control('filter').disabled=v.full;
    for (const key of ['next','prev','locate']) { this.control(key).disabled=v.full || !g; }
    for (const key of ['left','lr','right','reset','base']) { this.control(key).disabled=v.full || !g; }
    this.control('manual').disabled=v.full?v.confirmed:!g || g.status==='manual';
    this.caption('manual',v.full?'确认整份手改':'确认手改');
    this.caption('apply',this.remaining>1?'应用并继续':'应用结果');
    this.control('apply').disabled=!this.ready;
    this.control('apply').title=this.ready?'备份、写入并暂存 · Ctrl+Enter':'还有未确认的区块';
    this.workspace.refresh(v,this.active);
    this.cursor();
    this.info(this.hint||'');
  }

  caption(key,text) {
    const btn=this.control(key);
    btn.querySelector('span').textContent=text;
    btn.setAttribute('aria-label',text);
  }

  focusBlock() {
    if (this.value.full || !this.current) { return; }
    this.view.dispatch({selection:{anchor:this.current.from}});
    this.workspace.reveal(this.active);
    this.cursor();
  }

  go(dir,onlyPending=this.prefs.filter) {
    if (this.value.full) { return; }
    const list=this.value.groups, n=list.length;
    if (onlyPending && !list.some(pending)) { onlyPending=false; }
    for (let k=1;k<=n;k++) {
      const i=(this.active+dir*k+n)%n;
      if (!onlyPending || pending(list[i])) { this.active=i; break; }
    }
    this.refresh();
    this.focusBlock();
  }

  changeBlock(key) {
    const g=this.current;
    if (this.value.full) {
      if (key==='manual' && !this.value.confirmed) {
        this.panels.ask('确认整份手动修改','所有区块都将标为已处理。请特别检查两侧独有的修改。',[
          ['确认整份结果','primary',()=>this.execute(transaction({...this.value,confirmed:true},[]))]]);
      }
      return;
    }
    if (!g) { return; }
    const run=()=>{
      const spec=choose(this.view.state,item=>item.index===g.index?key:null);
      this.execute(spec);
      if (spec && this.prefs.advance && !pending(this.current) && this.value.groups.some(pending)) { this.go(1,true); }
    };
    if (key==='manual' && g.status!=='edited') {
      this.panels.ask('确认当前块内容','按中间栏当前内容标为已解决。未修改的冲突块会保留共同祖先版本。',[['确认当前块','primary',run]]);
    } else if (['edited','manual'].includes(g.status) && key!=='manual') {
      this.panels.ask('替换本块的手动修改','本块手改将被所选操作替换，可通过撤销恢复。',[['替换本块','primary',run]]);
    } else { run(); }
  }

  execute(spec) {
    if (!spec) { return; }
    this.view.dispatch(spec);
    this.refresh();
  }

  bulk(key) {
    if (this.value.full) { return; }
    const target=key.split('-')[1];
    const mode=g=>{
      if (target==='edited') { return g.status==='edited'?'manual':null; }
      if (g.status!=='wait') { return null; }
      if (target==='smart') { return g.suggestion?'smart':null; }
      return (!target || target===g.kind) && ['left','right'].includes(g.kind)?'apply':null;
    };
    const count=this.value.groups.filter(mode).length;
    if (!count) { return; }
    const run=()=>{
      this.execute(choose(this.view.state,mode));
      if (!this.ready && !pending(this.current)) { this.go(1,true); }
      this.info('已处理 '+count+' 处，可按 Ctrl+Z 撤销。');
    };
    if (target==='smart' || target==='edited') {
      this.panels.ask(target==='smart'?'合并所有简单冲突':'确认已手改的区块','将处理 '+count+' 处，请在应用文件前核对结果。',[['继续','primary',run]]);
    } else { run(); }
  }

  restart(key) {
    const disk=key==='working';
    const title=disk?'从磁盘载入当前文件':key==='rebuild'?'重新合入非冲突改动':'从共同祖先重新开始';
    const note=disk?'载入后请直接手改并确认整份结果。文件中的 Git 冲突标记需自行清理。':'所有区块选择将重置，仍可撤销。';
    this.panels.ask(title,note+' 当前操作不会写入工作区。',[[disk?'载入文件':'重新开始','primary',()=>{
      const target=disk?{value:{...this.value,full:true,confirmed:false},result:this.doc.working}:
        assemble(this.pieces,key==='rebuild');
      this.active=this.first(target.value);
      this.execute(transaction(target.value,{from:0,to:this.view.state.doc.length,insert:target.result},0));
      if (disk) { this.view.focus(); }
      else { this.workspace.reveal(this.active); }
    }]]);
  }

  sendWrite(action,arg='') {
    if (this.sending) { return; }
    this.sending=true;
    this.panels.work.inert=true;
    this.info(action==='merge-save'?'正在保存本机草稿…':'正在核对文件并暂存…');
    this.send(action,arg);
  }

  failure(text) {
    this.sending=false;
    this.exitAfter=false;
    this.panels.work.inert=false;
    this.info(text,true);
    this.panels.ask('未能完成操作',text+' 编辑内容仍在，可以继续修改或复制。',[
      ['选中合并结果','primary',()=>{
        this.view.dispatch({selection:{anchor:0,head:this.view.state.doc.length}});
        this.view.focus();
      }]]);
  }

  apply(kind) {
    if (kind==='manual' && !this.ready) { this.info('请先处理并确认剩余区块。',true); return; }
    const manual=kind==='manual';
    const remove=!manual && !this.doc[kind+'Exists'];
    const side=kind==='left'?'本地':'传入';
    const empty=manual && !this.view.state.doc.length;
    const title=remove?'确认删除此文件':manual?(empty?'将文件内容清空':'应用合并结果'):'整份采用'+side+'版本';
    const detail=remove?side+'一侧没有此文件，将删除工作区文件并暂存删除。':
      manual?(empty?'结果为空。将保留一个空文件并暂存。':'将写入中间栏内容，只暂存此文件。'):
      '将用'+side+'整份文件替换当前内容，另一侧的非冲突改动和中间栏手改也会被替换。';
    const act=mode=>()=>this.sendWrite('merge-apply',kind+'-'+mode);
    const actions=[];
    if (this.remaining>1 && !remove) { actions.push(['应用并返回列表','outlined',act('list')]); }
    const confirm=remove?'删除并暂存':this.remaining>1?'暂存并继续':'确认暂存';
    actions.push([confirm,remove||empty?'danger':'primary',act('next')]);
    this.panels.ask(title,this.doc.path+'\n\n'+detail+' 原文件会先备份，不会自动提交。',actions);
  }

  leave(exit=false) {
    if (exit) {
      this.panels.hidePopup();
      if (!this.panels.preview.hidden) { this.panels.closePreview(); }
      if (!this.panels.scrim.hidden) { this.panels.cancel(); }
    } else {
      if (this.panels.escape()) { return; }
      for (const p of Object.values(this.workspace.panes)) {
        if (searchPane(p,true)) { return; }
      }
    }
    const leave=()=>{ this.exitAfter=exit; this.send('merge-discard',''); };
    const save=()=>{ this.exitAfter=exit; this.sendWrite('merge-save'); };
    if (!this.dirty) { leave(); return; }
    this.panels.ask(exit?'退出枝览前保存合并草稿吗？':'保留未应用的修改吗？',
      '保存草稿后可在这台电脑上继续处理。放弃本次操作会保留原有草稿。',[
        [exit?'放弃并退出':'放弃本次修改','danger-text',leave],[exit?'保存并退出':'保存草稿','primary',save]]);
  }

  run(cmd,index,event) {
    if (this.sending || document.body.classList.contains('busy')) { return; }
    if (cmd==='leave' || cmd==='exit') { this.leave(cmd==='exit'); return; }
    if (!this.panels.scrim.hidden) { return; }
    if (cmd==='back') { this.panels.closePreview(); return; }
    if (!this.panels.preview.hidden) { return; }
    if (cmd==='settings') { this.panels.options(); return; }
    if (cmd==='more') { this.panels.showMenu(); return; }
    this.panels.hidePopup();
    if (Number.isInteger(index) && this.value.groups[index]) { this.active=index; this.refresh(); }
    if (choices.includes(cmd)) { this.changeBlock(cmd); return; }
    if (cmd.startsWith('bulk')) { this.bulk(cmd); return; }
    switch(cmd) {
      case 'context': this.panels.showMenu(event); break;
      case 'prev': case 'next': this.go(cmd==='next'?1:-1); break;
      case 'locate': this.focusBlock(); break;
      case 'sync': case 'filter':
        this.prefs[cmd]=!this.prefs[cmd]; persist(this.prefs); this.refresh();
        if (cmd==='sync' && this.prefs.sync) { this.workspace.sync(this.workspace.panes.result); }
        if (cmd==='filter' && this.prefs.filter && this.current && !pending(this.current) && !this.ready) { this.go(1,true); }
        break;
      case 'undo': case 'redo': {
        const before=this.value;
        const changed=(cmd==='undo'?undo:redo)(this.view);
        if (changed) {
          // 自动跳转后撤销，应回到被还原的原块，避免下一次键盘操作落到相邻冲突。
          const restored=this.value.groups.find(g=>before.groups[g.index]?.status!==g.status);
          if (!this.value.full && restored) { this.active=restored.index; }
          this.refresh();
          if (!this.value.full && restored) { this.workspace.reveal(this.active); }
        }
        break;
      }
      case 'search': case 'replace': {
        const name=cmd==='replace'?'result':this.lastFocus;
        for (const pane of Object.values(this.workspace.panes)) {
          if (pane.name!==name) { searchPane(pane,true); }
        }
        searchPane(this.workspace.panes[name]);
        if (cmd==='replace') { this.get('#mc-find-result input[name="replace"]')?.focus(); }
        break;
      }
      case 'compare': this.panels.startPreview(); break;
      case 'reset-prefs': Object.assign(this.prefs,preferences(true)); this.workspace.configure(); this.refresh(); break;
      case 'working': case 'restart': case 'rebuild': this.restart(cmd); break;
      case 'save': this.sendWrite('merge-save'); break;
      case 'apply': this.apply('manual'); break;
      case 'take-left': case 'take-right': this.apply(cmd.slice(5)); break;
    }
  }

  destroy() {
    document.removeEventListener('keydown',this.keyHandler,true);
    cancelAnimationFrame(this.updateFrame);
    cancelAnimationFrame(this.revealFrame);
    this.panels.comparison?.destroy();
    this.workspace.destroy();
    window.zhilan.editorState(this.exitAfter?'exit':'clean');
    this.root.replaceChildren();
  }
}

let current=null;
window.zhilanMerge={
  prepare,
  open(data,send) { current?.destroy(); current=new MergeEditor(data,send); },
  command(name) { current?.run(name); },
  data(kind) {
    if (!current) { throw Error('合并编辑器已关闭'); }
    return kind==='draft'?serialize(current.doc,current.view.state,current.active):current.view.state.doc.toString();
  },
  failure(message) { current?.failure(message); },
  destroy() { current?.destroy(); current=null; }
};
