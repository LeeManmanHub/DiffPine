/** CodeMirror 三栏视图、代码高亮和按行对齐。仅合并结果可写。@author liy */
import { Compartment, EditorState, StateEffect, StateField } from '@codemirror/state';
import { BlockType, Decoration, EditorView, WidgetType, highlightWhitespace, keymap, lineNumbers, drawSelection, panels } from '@codemirror/view';
import { defaultKeymap, historyKeymap, indentWithTab } from '@codemirror/commands';
import { searchKeymap, search, openSearchPanel, closeSearchPanel } from '@codemirror/search';
import { HighlightStyle, bracketMatching, syntaxHighlighting, indentUnit } from '@codemirror/language';
import { tags as t } from '@lezer/highlight';
import { MergeView, presentableDiff } from '@codemirror/merge';
import { java } from '@codemirror/lang-java';
import { javascript } from '@codemirror/lang-javascript';
import { css } from '@codemirror/lang-css';
import { html } from '@codemirror/lang-html';
import { json } from '@codemirror/lang-json';
import { python } from '@codemirror/lang-python';
import { sql } from '@codemirror/lang-sql';
import { decisionHistory, decisions, toneFor } from './model.js';

const colors = HighlightStyle.define([
  {tag:[t.keyword,t.modifier,t.operatorKeyword],color:'var(--mc-keyword)'},
  {tag:[t.typeName,t.className,t.tagName,t.namespace],color:'var(--mc-type)'},
  {tag:[t.string,t.regexp,t.special(t.string)],color:'var(--mc-string)'},
  {tag:[t.number,t.bool,t.null,t.atom],color:'var(--mc-number)'},
  {tag:[t.function(t.variableName),t.function(t.propertyName),t.attributeName],color:'var(--mc-function)'},
  {tag:t.comment,color:'var(--mc-comment)'}
]);

function language(path) {
  switch (path.toLowerCase().split('.').pop()) {
    case 'js': case 'mjs': case 'cjs': case 'jsx': return javascript({jsx:true});
    case 'ts': case 'tsx': return javascript({typescript:true,jsx:path.endsWith('tsx')});
    case 'java': return java();
    case 'py': return python();
    case 'html': case 'xml': case 'vue': return html();
    case 'css': case 'scss': case 'less': return css();
    case 'json': return json();
    case 'sql': return sql();
    default: return [];
  }
}

function display(prefs) {
  return [prefs.numbers ? lineNumbers() : [], prefs.wrap ? EditorView.lineWrapping : [],
    prefs.spaces ? highlightWhitespace() : [], EditorState.tabSize.of(prefs.tab),
    indentUnit.of(' '.repeat(prefs.tab)), prefs.syntax ? syntaxHighlighting(colors) : []];
}

function common(path, readOnly, dark, label) {
  return [EditorState.readOnly.of(readOnly), EditorView.editable.of(!readOnly),
    EditorView.contentAttributes.of({'aria-label':label,'aria-readonly':String(readOnly),tabindex:'0',spellcheck:'false'}),
    EditorView.theme({}, {dark}), drawSelection(), language(path), bracketMatching(),
    EditorState.phrases.of({Find:'查找',Replace:'替换',next:'下一个',previous:'上一个',all:'全部',
      'match case':'区分大小写',regexp:'正则表达式','by word':'完整单词',replace:'替换',
      'replace all':'全部替换',close:'关闭','Go to line':'跳转到行',go:'跳转'}),
    search({top:true}), keymap.of([...searchKeymap,...(readOnly ? [] : [indentWithTab,...historyKeymap]),...defaultKeymap])];
}

const repaint = StateEffect.define();
const painted = StateField.define({
  create() { return Decoration.none; },
  update(value,tr) {
    const effect = tr.effects.find(e=>e.is(repaint));
    if (effect) { return effect.value; }
    return tr.docChanged ? value.map(tr.changes) : value;
  },
  provide: field => EditorView.decorations.from(field)
});

/** 以块级占位行填充缺失代码，内容不包含占位符，复制、搜索和保存均使用原文。 */
class Spacer extends WidgetType {
  constructor(height,empty,tone) { super(); this.height=height; this.empty=empty; this.tone=tone; }
  eq(other) { return this.height===other.height && this.empty===other.empty && this.tone===other.tone; }
  get estimatedHeight() { return this.height; }
  toDOM() {
    const el = document.createElement('div');
    el.className = 'mc-spacer ' + this.tone;
    el.style.height = this.height+'px';
    el.setAttribute('aria-hidden','true');
    if (this.empty) { el.textContent = '无内容'; }
    return el;
  }
}

export function createPane(parent,opts,change) {
  const {name,doc,initial,prefs,dark}=opts;
  const center=name==='result';
  const compartment=new Compartment();
  const title = {left:'本地代码，只读',right:'传入代码，只读',result:'合并结果，可编辑'}[name];
  const view=new EditorView({parent,doc:center ? initial.result : doc[name], extensions:[
    common(doc.path,!center,dark,title),compartment.of(display(prefs)),painted,
    panels({topContainer:document.getElementById('mc-find-'+name)}),
    center ? decisionHistory(initial.value) : [],
    EditorView.updateListener.of(u=>{
      if (u.geometryChanged || u.viewportChanged) { change('layout',name,u); }
      if (center && (u.docChanged || u.state.field(decisions)!==u.startState.field(decisions))) {
        change('change',name,u);
      } else if (u.selectionSet || u.focusChanged && u.view.hasFocus) {
        change('select',name,u);
      }
    })
  ]});
  return { name,view,rows:[],settings(p) {
    view.dispatch({effects:compartment.reconfigure(display(p))});
    view.requestMeasure();
  }};
}

export function searchPane(pane,close) {
  if (close) { return closeSearchPanel(pane.view); }
  return openSearchPanel(pane.view);
}

export function compare(parent,opts,a,b) {
  const side = (entry,key) => ({doc:entry.text,extensions:[common(opts.doc.path,true,opts.dark,entry.label),display(opts.prefs),
    panels({topContainer:document.getElementById('mc-find-'+key)})]});
  return new MergeView({parent,a:side(a,'a'),b:side(b,'b'),highlightChanges:true,gutter:true,
    diffConfig:{scanLimit:650,timeout:350},collapseUnchanged:{margin:5,minSize:14}});
}

export function bounds(group,name) {
  return name==='result' ? [group.from,group.to] : [group[name+'From'],group[name+'To']];
}

function changedWords(list,from,before,after,tone) {
  if (before===after || !after || !before || before.length+after.length>6000) { return; }
  const mark=Decoration.mark({class:'mc-word '+tone});
  for (const r of presentableDiff(before,after,{scanLimit:80})) {
    if (r.toB>r.fromB) { list.push(mark.range(from+r.fromB,from+r.toB)); }
  }
}

function howMany(doc,from,to) {
  if (from===to) { return 0; }
  return doc.lineAt(to-1).number-doc.lineAt(from).number+1;
}

/** 从可见行读取折行高度，排除上轮对齐插入的占位行，避免反复累计。 */
export function measureWrap(panes,prefs) {
  if (!prefs.wrap) { return false; }
  let changed=false;
  for (const pane of Object.values(panes)) {
    const view=pane.view;
    const signature=[view.scrollDOM.clientWidth,prefs.size,prefs.tab,prefs.numbers,view.contentDOM.clientWidth].join('/');
    if (pane.measuredDoc!==view.state.doc || pane.signature!==signature) {
      pane.measuredDoc=view.state.doc;
      pane.signature=signature;
      if (pane.extras?.size) { changed=true; }
      pane.extras=new Map();
    }
    for (const line of view.viewportLineBlocks) {
      const fragments=Array.isArray(line.type)?line.type:[line];
      for (const frag of fragments) {
        if (frag.type!==BlockType.Text) { continue; }
        const number=view.state.doc.lineAt(frag.from).number;
        const extra=Math.max(0,Math.round(frag.height/prefs.line)-1);
        if ((pane.extras.get(number)||0)!==extra) {
          changed=true;
          if (extra) { pane.extras.set(number,extra); }
          else { pane.extras.delete(number); }
        }
      }
    }
  }
  return changed;
}

/** 把块中缺失的行放在下一行开头。文件没有末尾换行时放在最后一行之后。 */
function pad(slot,next,count,empty,tone,prefs) {
  if (count<=0) { return; }
  const {doc,decos}=slot;
  const before=next<=doc.lines;
  const pos=before?doc.line(Math.max(1,next)).from:doc.length;
  const widget=new Spacer(count*prefs.line,empty,tone);
  decos.push(Decoration.widget({widget,block:true,side:before?-1:1}).range(pos));
}

function rowsIn(slot,first,count,prefs) {
  let rows=count;
  if (prefs.wrap && slot.p.measuredDoc===slot.doc && slot.p.extras?.size) {
    for (let n=first;n<first+count;n++) { rows+=slot.p.extras.get(n)||0; }
  }
  return rows;
}

/** 共享段落也可能因为列宽、制表符或手动插入而错位，按实际视觉行补齐。 */
function alignGap(slots,ends,prefs) {
  const counts=slots.map((s,k)=>Math.max(0,ends[k]-s.next));
  const longest=Math.max(...counts);
  if (!longest) { return 0; }
  if (prefs.wrap && counts.every(c=>c===longest)) {
    let gap=0;
    for (let i=0;i<longest;i++) {
      const counts=slots.map(s=>rowsIn(s,s.next+i,1,prefs));
      const height=Math.max(...counts);
      gap+=height;
      for (const [k,s] of slots.entries()) { pad(s,s.next+i+1,height-counts[k],false,'mc-gap',prefs); }
    }
    return gap;
  }
  const heights=slots.map((s,k)=>rowsIn(s,s.next,counts[k],prefs));
  const gap=Math.max(...heights);
  for (const [k,s] of slots.entries()) { pad(s,ends[k],gap-heights[k],false,'mc-gap',prefs); }
  return gap;
}

/** 根据三份文件的实际行号和换行高度构建同一纵坐标，不改变参与 Git 的文本。 */
export function paint(panes,value,active,prefs) {
  const slots=Object.values(panes).map(p=>({p,doc:p.view.state.doc,rows:[],decos:[],next:1}));
  let top=8;
  for (const g of value.groups) {
    const ranges=slots.map((slot)=>{
      const {p,doc}=slot;
      if (value.full && p.name==='result') { return null; }
      const [from,to]=bounds(g,p.name);
      const start=doc.lineAt(from).number;
      const lines=howMany(doc,from,to);
      return {from,to,lines,start,height:rowsIn(slot,start,lines,prefs)};
    });
    const max=Math.max(1,...ranges.map(r=>r?.height || 0));
    if (!value.full) { top+=alignGap(slots,ranges.map(r=>r.start),prefs)*prefs.line; }
    for (const [k,slot] of slots.entries()) {
      const {p,doc,rows,decos}=slot, range=ranges[k];
      if (!range) { continue; }
      const {from,to,lines,start,height}=range;
      const selected=!value.full && g.index===active;
      const tone=toneFor(g,p.name)+(selected?' mc-current':'');
      rows[g.index]={top,from,to,lines,span:max};
      if (lines>0) {
        const line=Decoration.line({class:'mc-block '+tone});
        for (let n=0;n<lines;n++) { decos.push(line.range(doc.line(start+n).from)); }
        if (prefs.words && to-from<=6000) {
          const text=p.name==='result' ? p.view.state.sliceDoc(from,to) : g[p.name];
          changedWords(decos,from,g.base,text,tone);
        }
      }
      slot.next=start+lines;
      if (!value.full) { pad(slot,slot.next,max-height,lines===0,tone,prefs); }
    }
    top+=max*prefs.line;
  }
  if (!value.full) { alignGap(slots,slots.map(s=>s.doc.lines+1),prefs); }
  for (const {p,rows,decos} of slots) {
    p.rows=rows;
    p.view.dispatch({effects:repaint.of(Decoration.set(decos,true))});
  }
}

export function position(pane,i,prefs) {
  const row=pane.rows[i];
  if (!row) { return 0; }
  if (!prefs.wrap) { return row.top; }
  const block=pane.view.lineBlockAt(row.from);
  const part=Array.isArray(block.type) ? block.type.find(b=>row.lines?b.type===BlockType.Text:b.widget?.empty) : null;
  return (part||block).top+pane.view.documentPadding.top;
}

/** 在任意栏点击一块即可定位；空行冲突由两侧操作带上的按钮定位。 */
export function locate(groups,name,pos) {
  return groups.findIndex(g=>{
    const [a,b]=bounds(g,name);
    return a<=pos && (pos<b || a===b && pos===a);
  });
}
