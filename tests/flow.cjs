/** 用发布版 HTML、DOM 适配层、MoonBit 程序和临时本机宿主验证完整的事件链。@author liy */
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawn, execFileSync } = require('node:child_process');
const { createInterface } = require('node:readline');
const { setTimeout: pause } = require('node:timers/promises');
const [modulePath, dir, ui, scenario] = process.argv.slice(2);
const { JSDOM } = require(modulePath);
const repo = path.join(dir, 'sample');
const git = (...args) => execFileSync('git.exe', ['-C', repo, ...args], {
  windowsHide: true, encoding: 'utf8', env: { ...process.env, GIT_ALLOW_PROTOCOL: 'file' }
}).trim();
const file = name => fs.readFileSync(path.join(ui, name), 'utf8');
const dom = new JSDOM(file('index.html'), {
  url: 'https://app.zhilan.test/index.html', runScripts: 'outside-only', pretendToBeVisual: true
});
const w = dom.window;
const channel = new w.EventTarget();
const failures = [];
let count = 0;
let pending = 0;

// 只替代无法在虚拟 DOM 中运行的窗口接口，按钮、输入事件和消息保持原样。
w.ResizeObserver = class { observe() {} disconnect() {} };
w.HTMLElement.prototype.scrollIntoView = function () {};
w.HTMLElement.prototype.scrollTo = function () {};
w.Range.prototype.getClientRects = function () { return []; };
w.Range.prototype.getBoundingClientRect = function () { return new w.DOMRect(0,0,1,20); };
w.document.elementFromPoint = function () { return null; };
w.HTMLDialogElement.prototype.showModal = function () { this.open = true; };
w.HTMLDialogElement.prototype.close = function () { this.open = false; };
w.TextEncoder = TextEncoder;
w.TextDecoder = TextDecoder;
w.addEventListener('error', e => failures.push(e.message));
const host = spawn(path.join(dir, 'flow.exe'), scenario === 'changelists' ? [scenario] : [],
  { windowsHide: true, stdio: ['pipe', 'pipe', 'inherit'] });
host.on('error', error => failures.push(error.message));
w.chrome = { webview: {
  addEventListener: channel.addEventListener.bind(channel),
  postMessage(raw) {
    const state = JSON.parse(raw);
    if (state.id === 0 && state.action === 'editorState') { w.editorState = state.kind; return; }
    pending++;
    host.stdin.write(raw + '\n');
  }
} };
createInterface({ input: host.stdout }).on('line', data => {
  pending--;
  const reply = JSON.parse(data);
  if (!reply.ok) { failures.push(reply.data); }
  channel.dispatchEvent(new w.MessageEvent('message', { data }));
});

const get = selector => w.document.querySelector(selector);
const text = selector => get(selector)?.textContent || '';
const mode = name => get('dialog[open]')?.dataset.mode === name;
const branch = () => text('header .branch span');
function check(condition, title) {
  assert.ok(condition, title);
  console.log('ok', ++count, title);
}
function click(action, value) {
  const selector = (get('dialog[open]') ? 'dialog ' : '') + '[data-action="' + action + '"]' +
    (value === undefined ? '' : '[data-value="' + value + '"]');
  const element = get(selector);
  assert.ok(element && !element.disabled, '按钮不可用 ' + selector + ' ' + text('dialog'));
  element.click();
}
function fill(id, value) {
  const field = w.document.getElementById(id);
  assert.ok(field, '找不到输入框 ' + id);
  field.value = value;
  field.dispatchEvent(new w.Event('input', { bubbles: true }));
}
async function waitFor(test) {
  const deadline = Date.now() + 90000;
  while (pending || !test()) {
    if (failures.length || Date.now() > deadline || host.exitCode != null) {
      throw Error(JSON.stringify({ failures, pending, mode: text('dialog'), toast: text('#toast'), branch: branch() }));
    }
    await pause(15);
  }
}
async function dialog(action, name) {
  click(action);
  await waitFor(() => mode(name));
}
async function done(action) {
  click(action);
  await waitFor(() => !get('dialog[open]') && !get('body.busy'));
}
async function switchTo(target) {
  await dialog('branches', 'branches');
  click('branch-local', target);
  await done('switch-confirm');
  assert.equal(branch(), target);
}

async function test() {
  const original = 'feature/order-filter';
  const created = 'feature/日常练习';
  const remote = '.git/演练远端.git';
  const before = () => [git('status','--porcelain'), git('diff','--binary'), git('diff','--cached','--binary')];
  const initial = before();
  const remoteHead = ref => git('--git-dir=' + remote, 'rev-parse', 'refs/heads/' + ref);
  const local = git('rev-parse', 'HEAD');
  w.localStorage.setItem('zhilan:split', '1');
  w.eval(file('bridge.js'));
  w.eval(file('app.js'));
  await waitFor(() => branch() === original);
  if (scenario === 'changelists') {
    await require('./changelists-flow.cjs')({w,get,git,repo,text,mode,check,click,fill,waitFor,failures});
    console.log('PASS changelists flow:', count);
    return;
  }
  if (scenario === 'workbench') {
    await require('./workbench-flow.cjs')({ w,get,git,repo,text,mode,check,click,fill,waitFor,channel,failures,pause });
    console.log('PASS workbench flow:', count);
    return;
  }
  check(w.document.title === 'DiffPine' && text('.brand') === 'DiffPine' &&
    get('.brand .logo').getAttribute('src') === './diffpine.svg', '标题、品牌与图标使用 DiffPine');
  check(text('[data-action="push"] em') === '1', '打开样例并显示待推送数量');
  // 折叠导航只改变布局，不能清空编辑状态或切换分支。
  fill('message', '订单页初稿');
  click('toggle-dock');
  const dock = w.document.body.dataset.dock;
  check(['rail','wide'].includes(dock) && w.localStorage.getItem('zhilan:dock') === dock, '在本机记住侧栏宽度模式');
  click('toggle-dock');
  check(w.document.body.dataset.dock !== dock && branch() === original && get('#message').value === '订单页初稿', '连续切换导航保留分支与提交草稿');
  await dialog('push', 'sync');
  await dialog('sync-inspect', 'plan');
  check(text('.plan-head').includes('待推送提交1') && remoteHead(original) !== local, '推送预览未提前写入');
  click('plan-commit');
  await waitFor(() => mode('plan-review') && get('#sync-diff-scroll'));
  check(text('.plan-tree').includes('web/src/styles') && text('#sync-diff-scroll').includes('12px') &&
    !get('dialog [data-action=confirm]') && !get('dialog [data-action=hunk]'), '推送预览按目录只读审阅已提交的代码');
  check(!!get('#sync-diff-scroll.united') && w.localStorage.getItem('zhilan:split') === '1', '整份新增文件使用全宽且保留常用双栏偏好');
  click('plan-back');
  await done('confirm');
  check(remoteHead(original) === local && !get('[data-action="push"] em'), '确认后推送，计数归零');
  w.document.body.dispatchEvent(new w.KeyboardEvent('keydown', { key: 'b', ctrlKey: true, bubbles: true }));
  await waitFor(() => mode('branches'));
  check(text('.branch-list').includes('落后 1'), '快捷键显示分支跟踪差异');
  fill('branch-filter','订单');
  check(w.document.querySelectorAll('.branch-entry').length === 1, '按中文查找分支');
  click('branch-new');
  fill('local-name','main');
  click('switch-confirm');
  check(text('.dialog-note').includes('同名'), '新建分支阻止重名');
  fill('local-name',created);
  await done('switch-confirm');
  check(branch() === created && git('branch','--show-current') === created, '按输入框内容创建并切换分支');
  check(get('#message').value === '', '新分支拥有独立的提交草稿');
  fill('message','另一份草稿');
  await dialog('push','sync');
  check(get('#sync-track').checked && get('#remote-target').value === created, '首推默认选择同名分支和关联上游');
  await dialog('sync-inspect','plan');
  check(text('[data-action="confirm"]') === '发布新分支', '发布新分支显示独立确认');
  await done('confirm');
  check(git('rev-parse','--abbrev-ref','@{upstream}') === 'origin/' + created && remoteHead(created) === local, '首推成功并建立跟踪');
  await dialog('branches','branches');
  click('branch-pane','remote');
  await dialog('branch-fetch','branches');
  click('branch-remote','team/mobile');
  check(get('#local-name').value === 'team/mobile', '检出远端预填分支名');
  fill('local-name','review/mobile');
  await done('switch-confirm');
  check(branch() === 'review/mobile' && git('rev-parse','--abbrev-ref','@{upstream}') === 'origin/team/mobile', '远端检出允许自定义本地名称');
  await switchTo('main');
  check(text('[data-action="pull"] em') === '1', '切换到落后分支并刷新数量');
  await dialog('pull','sync');
  await dialog('sync-inspect','plan');
  const fileName = path.join(repo, 'docs', '协作.md');
  check(text('.plan-entry').includes('团队提交流程') && !fs.existsSync(fileName), '拉取预览只获取提交');
  click('plan-commit');
  await waitFor(() => mode('plan-review') && get('#sync-diff-scroll'));
  check(text('.plan-tree').includes('协作.md') && text('#sync-diff-scroll').includes('模拟同事') &&
    !fs.existsSync(fileName), '审阅远端文件时不提前写入工作区');
  click('plan-back');
  await done('confirm');
  check(fs.existsSync(fileName) && git('rev-parse','HEAD') === remoteHead('main') && !get('[data-action="pull"] em'), '确认快进拉取后可读取新文件');
  await switchTo(original);
  check(get('#message').value === '订单页初稿' && !fs.existsSync(fileName), '切回原分支还原对应草稿和代码');
  assert.deepEqual(before(), initial);
  check(failures.length === 0, '整个流程保留暂存、未暂存和未跟踪文件');
  await require('./daily-flow.cjs')({w,get,git,repo,text,mode,check,click,fill,waitFor,remoteHead,original});
  console.log('PASS flow:', count);
}
(scenario === 'merge' ? require('./merge-flow.cjs')({w,get,git,repo,text,mode,branch,check,click,fill,dialog,done,
  waitFor,file,failures,pause,channel}) : test()).catch(err => { console.error(err); process.exitCode = 1; }).finally(() => {
  host.stdin.end();
  w.close();
});
