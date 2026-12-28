/** CodeMirror 状态字段和撤销栈适配。区块决策与草稿由 MoonBit 实现。@author liy */
import { EditorState, StateEffect, StateField, Transaction } from '@codemirror/state';
import { history, invertedEffects, isolateHistory } from '@codemirror/commands';
import { assemble as build, restore, choosePatch, pending, draftText, mapEdit } from '../_build/js/release/build/merger/merger.js';
export { toneFor, changeLabel, pending, title } from '../_build/js/release/build/merger/merger.js';

export function assemble(pieces,auto) {
  return build(pieces.map(p=>p.suggestion==null?{...p,suggestion:''}:p),auto);
}

function mapChanges(value,changes) {
  const ranges=[];
  changes.iterChangedRanges((from,to)=>ranges.push([from,to]));
  return mapEdit(value,ranges,changes.length,(pos,assoc)=>changes.mapPos(pos,assoc));
}

export const setDecision = StateEffect.define();
export const decisions = StateField.define({
  create() { return { groups: [], full: false, confirmed: false }; },
  update(value, tr) {
    const action = tr.effects.find(e => e.is(setDecision));
    if (action) { return action.value; }
    return tr.docChanged ? mapChanges(value,tr.changes) : value;
  }
});

/** 使用编辑器的同一条撤销历史，文本输入、忽略、选边、整块替换均可恢复。 */
export function decisionHistory(initial) {
  return [decisions.init(() => initial), history({ newGroupDelay: 450 }),
    invertedEffects.of(tr => tr.docChanged || tr.effects.some(e => e.is(setDecision))
      ? [setDecision.of(tr.startState.field(decisions))] : [])];
}

export function transaction(value, changes, focus) {
  const spec = { effects: setDecision.of(value), changes,
    annotations: [isolateHistory.of('full'), Transaction.userEvent.of('merge.choice')] };
  if (focus !== undefined) { spec.selection = { anchor: focus }; }
  return spec;
}

export function choose(state,operation) {
  const value=state.field(decisions);
  if (value.full) { return null; }
  const patch=choosePatch(value,g=>operation(g)||'',(a,b)=>state.sliceDoc(a,b));
  return patch.changed?transaction(patch.value,patch.changes):null;
}

export function serialize(doc,state,active) {
  return draftText(doc.version,state.doc.toString(),state.field(decisions),active);
}

/** 复用单文件编辑器的同一套锚点计算，只处理 MoonBit 判定能安全拼接的简单区间。 */
export function prepare(version,pieces) {
  const initial=assemble(pieces,true);
  const state=EditorState.create({doc:initial.result,extensions:decisionHistory(initial.value)});
  const spec=choose(state,g=>g.kind==='conflict' && g.suggestion?'smart':null);
  const next=spec?state.update(spec).state:state;
  const groups=next.field(decisions).groups;
  const active=groups.findIndex(pending);
  return serialize({version},next,active<0?Math.max(0,groups.findIndex(g=>g.status==='smart')):active);
}

export function fromDraft(doc,initial) {
  return doc.draft ? restore(doc.version,doc.draft,initial) ?? null : null;
}
