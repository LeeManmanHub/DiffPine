/** 用真实 CodeMirror 状态验证连续编辑、逐块选择、保存、撤销与重做。@author liy */
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { EditorState } from '@codemirror/state';
import { undo, redo } from '@codemirror/commands';
import { assemble, choose, decisionHistory, decisions, serialize, fromDraft, pending, transaction, prepare, toneFor, changeLabel } from './model.js';

const same = s => ({kind:'same',left:s,right:s,base:s});
const sample = [same('头部\n'), {kind:'left',base:'old\n',left:'本地\n',right:'old\n'},
  same('一\n'), {kind:'conflict',base:'旧\n',left:'本地第一行\n第二行\n',right:'对方🍎\n',suggestion:'合并\n'},
  same('二\n'), {kind:'conflict',base:'',left:'A\n',right:'B\n'},same('三\n'),
  {kind:'right',base:'end',left:'end',right:'尾部'}];
function model(initial = assemble(sample,true)) {
  let state = EditorState.create({doc:initial.result,extensions:decisionHistory(initial.value)});
  const dispatch = tr => { state = tr.state; };
  const update = spec => { if (spec) { dispatch(state.update(spec)); } };
  return {
    get text() { return state.doc.toString(); },
    get state() { return state; },
    get value() { return state.field(decisions); },
    group(i) { return state.field(decisions).groups[i]; },
    select(i,mode) { update(choose(state,g=>g.index === i || i === -1 ? mode : null)); },
    update,
    edit(from,to,insert) { update({changes:{from,to,insert},userEvent:'input.type'}); },
    undo() { assert.ok(undo({state,dispatch})); },
    redo() { assert.ok(redo({state,dispatch})); }
  };
}

test('同一位置插入、行数变化和保留顺序',()=>{
  const m=model();
  assert.equal(m.text,'头部\n本地\n一\n旧\n二\n三\n尾部');
  m.select(1,'left');
  m.select(2,'rl');
  assert.equal(m.text,'头部\n本地\n一\n本地第一行\n第二行\n二\nB\nA\n三\n尾部');
  assert.equal(m.value.groups.filter(pending).length,0);
  m.select(1,'right');
  m.select(2,'lr');
  assert.equal(m.text,'头部\n本地\n一\n对方🍎\n二\nA\nB\n三\n尾部');
});
test('一键合入仅触及尚未处理的单侧修改',()=>{
  const m=model(assemble(sample,false));
  m.select(0,'base');
  m.select(-1,'apply');
  assert.equal(m.text,'头部\nold\n一\n旧\n二\n三\n尾部');
  assert.equal(m.group(1).status,'wait');
  assert.equal(m.group(3).status,'auto');
  m.undo();
  assert.equal(m.group(0).status,'base');
  assert.equal(m.group(3).status,'wait');
});
test('手动输入、连续撤销、选择状态与重做一致',()=>{
  const m=model();
  m.select(1,'smart');
  const before=m.text;
  m.edit(m.group(1).from,m.group(1).from+2,'智能');
  assert.equal(m.group(1).status,'edited');
  m.select(1,'manual');
  m.undo();
  assert.equal(m.group(1).status,'edited');
  m.undo();
  assert.equal(m.text,before);
  assert.equal(m.group(1).status,'smart');
  m.undo();
  assert.equal(m.group(1).status,'wait');
  m.redo(); m.redo(); m.redo();
  assert.equal(m.group(1).status,'manual');
  assert.ok(m.text.includes('智能'));
});
test('空块可以键入和撤销，普通行中的编辑保留',()=>{
  const m=model();
  m.edit(0,0,'// 注释\n');
  const n=m.group(2).from;
  m.edit(n,n,'新行\n');
  assert.equal(m.group(2).status,'edited');
  assert.equal(m.group(2).to,n+3);
  m.select(2,'left');
  assert.ok(m.text.includes('二\nA\n三'));
  assert.ok(m.text.startsWith('// 注释'));
  m.undo();
  assert.ok(m.text.includes('新行'));
});
test('整段粘贴后停用旧区间，确认后再编辑需要重新确认',()=>{
  const m=model();
  m.edit(0,m.text.length,'从外部复制的整份代码');
  assert.ok(m.value.full);
  m.select(1,'left');
  assert.equal(m.text,'从外部复制的整份代码');
  m.update(transaction({...m.value,confirmed:true},[]));
  m.edit(0,0,'新');
  assert.equal(m.value.confirmed,false);
  m.undo(); m.undo(); m.undo();
  assert.equal(m.value.full,false);
});
test('草稿恢复文本与锚点，拒绝无效或过期草稿',()=>{
  const m=model();
  m.select(2,'rl');
  const initial=assemble(sample,true), doc={version:'v2'};
  doc.draft=serialize(doc,m.state,2);
  const restored=fromDraft(doc,initial);
  assert.deepEqual(restored.value,m.value);
  assert.equal(restored.result,m.text);
  assert.equal(restored.active,2);
  assert.equal(fromDraft({...doc,version:'v3'},initial),null);
  const stale=JSON.parse(doc.draft);
  stale.ranges[0][1]=99999;
  assert.equal(fromDraft({...doc,draft:JSON.stringify(stale)},initial),null);
});
test('忽略一侧后还能选另一侧，两侧均忽略则回到祖先',()=>{
  const m=model();
  m.select(1,'skipLeft');
  assert.ok(pending(m.group(1)));
  m.select(1,'skipRight');
  assert.equal(m.group(1).status,'base');
  m.select(1,'reset');
  assert.ok(pending(m.group(1)));
});
test('同一文件的末行不附加换行符',()=>{
  const m=model(assemble([{kind:'conflict',base:'old',left:'abc',right:'def'}],true));
  m.select(0,'lr');
  assert.equal(m.text,'abc\ndef');
  m.edit(m.text.length,m.text.length,'g');
  assert.equal(m.group(0).to,m.text.length);
  assert.equal(m.group(0).status,'edited');
});
test('先保留双方，再忽略一侧，留下另一侧的内容',()=>{
  const m=model();
  m.select(1,'lr');
  m.select(1,'skipLeft');
  assert.equal(m.group(1).status,'right');
  assert.equal(m.state.sliceDoc(m.group(1).from,m.group(1).to),m.group(1).right);
  m.select(1,'skipRight');
  assert.equal(m.group(1).status,'skipRight');
  assert.equal(m.state.sliceDoc(m.group(1).from,m.group(1).to),m.group(1).base);
});
test('队列预填只解决有建议的冲突并保留剩余待办',()=>{
  const doc={version:'sample',draft:prepare('sample',sample)};
  const initial=fromDraft(doc,assemble(sample,false));
  assert.equal(initial.active,2);
  assert.deepEqual(initial.value.groups.map(g=>g.status),['auto','smart','wait','auto']);
  const m=model(initial);
  m.select(2,'right');
  assert.equal(m.value.groups.filter(pending).length,0);
});
test('高亮区分单侧修改、未采用的内容与中间结果',()=>{
  const m=model();
  assert.equal(toneFor(m.group(0),'right'),'mc-unchanged');
  m.select(1,'right');
  assert.equal(toneFor(m.group(1),'left'),'mc-muted');
  assert.equal(toneFor(m.group(1),'result'),'mc-done');
  assert.equal(changeLabel(m.group(2)),'双方新增');
});

test('兼容 0.3.0 实际保存的草稿结构与 UTF-16 范围',()=>{
  const initial=assemble([{kind:'conflict',base:'甲',left:'乙',right:'丙'}],true);
  const old={schema:1,version:'旧版本',result:'保留🍐',full:false,confirmed:false,ranges:[[0,4,'manual']],active:0};
  const read=()=>fromDraft({version:old.version,draft:JSON.stringify(old)},initial);
  const restored=read();
  assert.equal(restored.result,'保留🍐');
  assert.equal(restored.value.groups[0].status,'manual');
  const m=model(restored);
  assert.deepEqual(JSON.parse(serialize({version:old.version},m.state,0)),old);
  old.ranges[0][2]='invalid';
  assert.equal(read(),null);
  old.ranges[0]=[-1,2,'manual'];
  assert.equal(read(),null);
  old.ranges[0]=[0,2,'manual'];
  old.result='含回车\r\n';
  assert.equal(read(),null);
});

test('整份手改后保存旧锚点并恢复，继续输入重新要求确认',()=>{
  const m=model();
  m.edit(0,m.text.length,'短');
  const raw=serialize({version:'v4'},m.state,0);
  const restored=fromDraft({version:'v4',draft:raw},assemble(sample,true));
  assert.equal(restored.value.full,true);
  const next=model(restored);
  next.update(transaction({...next.value,confirmed:true},[]));
  next.edit(1,1,'句');
  assert.equal(next.value.confirmed,false);
  assert.equal(next.text,'短句');
});
