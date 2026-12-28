/** CodeMirror 的原生对象只在此层创建。会话、合并和菜单由 MoonBit 管理。@author liy */
import { undo, redo, undoDepth, redoDepth } from '@codemirror/commands';
import { decisions, transaction, prepare } from './model.js';
import { createPane, compare, paint, position, measureWrap, searchPane } from './view.js';
import { openEditor } from '../_build/js/release/build/merger/merger.js';

function connect(data,initial,prefs,events) {
  const panes={};
  const options={...data,initial,prefs};
  let comparison;
  for (const name of ['left','result','right']) {
    const pane=createPane(document.getElementById('mc-'+name),{...options,name},(reason,key,u)=>{
      events.change(reason,key,u.view.hasFocus,reason==='change'?u.docChanged:u.selectionSet,u.state.selection.main.head);
    });
    panes[name]=pane;
    pane.view.contentDOM.addEventListener('contextmenu',event=>{
      if (!pane.view.state.selection.main.empty) { return; }
      const pos=pane.view.posAtCoords({x:event.clientX,y:event.clientY});
      if (pos!=null) { events.context(name,pos,event); }
    });
  }
  const view=panes.result.view;
  const value=()=>view.state.field(decisions);
  const original=view.state.doc;
  return {
    value, dirty:()=>value()!==initial.value || !original.eq(view.state.doc),
    content:()=>view.state.doc.toString(), size:()=>view.state.doc.length,
    cursor:()=>{
      const pos=view.state.selection.main.head,line=view.state.doc.lineAt(pos);
      return [line.number,pos-line.from+1];
    },
    depth:back=>(back?undoDepth:redoDepth)(view.state),
    travel:back=>(back?undo:redo)(view),
    patch:(next,changes,reset)=>view.dispatch(transaction(next,changes,reset?0:undefined)),
    slice:(a,b)=>view.state.sliceDoc(a,b),
    focus:(anchor,all)=>{
      if (anchor>=0) { view.dispatch({selection:all?{anchor,head:view.state.doc.length}:{anchor}}); }
      if (all || anchor<0) { view.focus(); }
    },
    scroll:name=>panes[name].view.scrollDOM,
    position:(name,i,raw)=>raw?panes[name].rows[i].top:position(panes[name],i,prefs),
    measure:()=>measureWrap(panes,prefs),
    paint:active=>paint(panes,value(),active,prefs),
    configure:()=>Object.values(panes).forEach(p=>p.settings(prefs)),
    compare:(node,a,b)=>{ comparison=compare(node,options,a,b); },
    closeCompare:()=>{ comparison?.destroy(); comparison=null; },
    search:(name,close)=>searchPane(panes[name],close),
    destroy:()=>Object.values(panes).forEach(p=>p.view.destroy())
  };
}

let current=null;
window.diffpineMerge={
  prepare,
  open(data,send) { current?.destroy(); current=openEditor(data,send,connect); },
  command(name) { current?.run(name); },
  data(kind) {
    if (!current) { throw Error('合并编辑器已关闭'); }
    return current.data(kind);
  },
  failure(message) { current?.failure(message); },
  destroy() { current?.destroy(); current=null; }
};
