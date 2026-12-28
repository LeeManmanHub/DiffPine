/** 三栏文本锚点与决策历史。区块划分和简单冲突建议来自 MoonBit。@author liy */
import { EditorState, StateEffect, StateField, Transaction } from '@codemirror/state';
import { history, invertedEffects, isolateHistory } from '@codemirror/commands';

export const pending = item => ['wait', 'edited', 'skipLeft', 'skipRight'].includes(item.status);
export const conflict = item => item.kind === 'conflict';
export const joined = (a, b) => a === b ? a : a + (a && b && !a.endsWith('\n') ? '\n' : '') + b;
export const titles = {
  wait: '待处理', edited: '手改待确认', skipLeft: '已忽略本地', skipRight: '已忽略传入',
  left: '保留本地', right: '保留传入', base: '保留祖先', same: '两侧一致', auto: '自动合入',
  manual: '手动解决', smart: '简单合并', lr: '先本地后传入', rl: '先传入后本地'
};

/** 每栏独立着色。某一侧被忽略或只有另一侧变动时，保留原文供对照。 */
export function toneFor(group,name) {
  const {status,kind}=group;
  const result=name==='result';
  if (!result && ((kind==='left' || kind==='right') && kind!==name)) { return 'mc-unchanged'; }
  if (!result && (status==='base' || name==='left' && ['right','skipLeft'].includes(status) ||
    name==='right' && ['left','skipRight'].includes(status))) { return 'mc-muted'; }
  if (status==='edited' && result) { return 'mc-edited'; }
  if (pending(group)) { return kind==='conflict'?'mc-wait':'mc-single'; }
  if (status==='manual' && !result) { return 'mc-reference'; }
  if (status==='base' && result) { return 'mc-reference'; }
  return 'mc-done';
}

export function changeLabel(g) {
  if (g.kind==='both') { return '相同改动'; }
  if (g.kind==='conflict') {
    if (!g.base) { return '双方新增'; }
    if (!g.left) { return '本地删除 · 传入修改'; }
    if (!g.right) { return '本地修改 · 传入删除'; }
    return '双方冲突';
  }
  const side=g.kind==='left'?'本地':'传入';
  return side+(!g.base?'新增':!g[g.kind]?'删除':'修改');
}

/** 共享段落不生成按钮。所有偏移按编辑器的 JavaScript 字符串下标计数。 */
export function assemble(pieces, auto) {
  let result = '', left = 0, right = 0;
  const groups = [];
  for (const p of pieces) {
    let value = p.base;
    if (p.kind !== 'same') {
      const combined = p.kind === 'both';
      const apply = auto && (p.kind === 'left' || p.kind === 'right');
      if (apply || combined) { value = p.kind === 'right' ? p.right : p.left; }
      groups.push({ index: groups.length, ...p, leftFrom: left, leftTo: left + p.left.length,
        rightFrom: right, rightTo: right + p.right.length, from: result.length, to: result.length + value.length,
        status: combined ? 'same' : apply ? 'auto' : 'wait' });
    }
    result += value;
    left += p.left.length;
    right += p.right.length;
  }
  return { result, value: { groups, full: false, confirmed: false } };
}

/** 跨越多个区块的自由编辑保留整份结果，防止后一次箭头操作覆盖手动编辑的相邻行。 */
function mapEdit(value, changes) {
  if (value.full) { return { ...value, confirmed: false }; }
  let full = false;
  const groups = value.groups.map(group => {
    let touched = false;
    changes.iterChangedRanges((a,b) => {
      if (a === b) {
        if (a >= group.from && (a < group.to || (a === group.to && (group.from === group.to || b === changes.length)))) { touched = true; }
      } else if (a < group.to && b > group.from || (group.from === group.to && a <= group.from && b >= group.to)) {
        touched = true;
        if (a < group.from || b > group.to) { full = true; }
      }
    });
    const from = changes.mapPos(group.from, -1);
    const to = changes.mapPos(group.to, touched ? 1 : -1);
    return { ...group, from, to: Math.max(from,to), status: touched ? 'edited' : group.status };
  });
  for (let i=1; i<groups.length; i++) {
    if (groups[i-1].to > groups[i].from) { full = true; }
  }
  return { groups, full, confirmed: false };
}

export const setDecision = StateEffect.define();
export const decisions = StateField.define({
  create() { return { groups: [], full: false, confirmed: false }; },
  update(value, tr) {
    const action = tr.effects.find(e => e.is(setDecision));
    if (action) { return action.value; }
    return tr.docChanged ? mapEdit(value,tr.changes) : value;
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

function resolution(group, mode) {
  switch(mode) {
    case 'left': case 'right': case 'base': return { text: group[mode], status:mode };
    case 'lr': return { text:joined(group.left, group.right), status:mode };
    case 'rl': return { text:joined(group.right,group.left), status:mode };
    case 'smart': return group.suggestion ? { text:group.suggestion, status:mode } : null;
    case 'manual': return { status:'manual' };
    case 'reset': return { text:group.base, status:'wait' };
    case 'apply': return ['left','right'].includes(group.kind) && group.status === 'wait'
      ? { text:group[group.kind], status:'auto' } : null;
    case 'skipLeft': case 'skipRight': {
      const opposite = mode === 'skipLeft' ? 'skipRight' : 'skipLeft';
      if (group.kind !== 'conflict' || group.status === opposite) { return { text:group.base, status:'base' }; }
      const kept = mode === 'skipLeft' ? 'right' : 'left';
      if (['lr','rl','smart',kept].includes(group.status)) { return { text:group[kept], status:kept }; }
      return { text:group.base, status:mode };
    }
    default: return null;
  }
}

export function choose(state, operation) {
  const current = state.field(decisions);
  if (current.full) { return null; }
  const changes = [];
  let shift = 0, changed = false;
  const groups = current.groups.map(group => {
    const choice = resolution(group,operation(group));
    const from = group.from + shift;
    if (!choice) { return shift ? { ...group, from, to:group.to+shift } : group; }
    const text = choice.text ?? state.sliceDoc(group.from,group.to);
    if (text !== state.sliceDoc(group.from,group.to)) {
      changes.push({from:group.from, to:group.to, insert:text});
    }
    changed = changed || choice.status !== group.status;
    shift += text.length - (group.to - group.from);
    return { ...group, from, to:from + text.length, status:choice.status };
  });
  return (changes.length || changed) ? transaction({groups,full:false,confirmed:false},changes) : null;
}

// 草稿仅保存结果和区间，重新打开时用当前 Git 对象还原两侧的源代码。
export function serialize(doc,state,active) {
  const value = state.field(decisions);
  return JSON.stringify({ schema:1, version:doc.version, result:state.doc.toString(), full:value.full, confirmed:value.confirmed,
    ranges:value.groups.map(g=>[g.from,g.to,g.status]),active });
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
  if (!doc.draft) { return null; }
  try {
    const d = JSON.parse(doc.draft);
    if (d.schema !== 1 || d.version !== doc.version || typeof d.result !== 'string' ||
        d.ranges?.length !== initial.value.groups.length || d.result.includes('\r')) { return null; }
    let last = 0;
    const groups = initial.value.groups.map((g,i)=>{
      const [from,to,status] = d.ranges[i];
      if (!Object.hasOwn(titles,status) || !Number.isInteger(from) || !Number.isInteger(to) ||
          (!d.full && (from<last || to<from || to>d.result.length))) { throw Error('草稿范围无效'); }
      last = to;
      return { ...g, from, to, status };
    });
    return { result:d.result, value:{groups,full:!!d.full,confirmed:!!d.confirmed},active:d.active };
  } catch { return null; }
}
