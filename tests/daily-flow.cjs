/** 在演练远端上串联目录审阅、逐行暂存、临时保存与提交推送。@author liy */
'use strict';
const fs = require('node:fs');
const path = require('node:path');

module.exports = async function daily({w,get,git,repo,text,mode,check,click,fill,waitFor,remoteHead,original}) {
  const orders = 'web/src/views/orders/index.vue';
  const users = 'web/src/views/users/index.vue';
  const step = async (action, value) => {
    click(action, value);
    await waitFor(() => true);
    if (mode('problem')) { throw Error(text('dialog')); }
  };
  const readIndex = () => git('show', ':' + orders);
  const disk = () => fs.readFileSync(path.join(repo, orders), 'utf8');
  const [base, current] = [readIndex(), disk()];
  await step('read-dir','web/src/views');
  check(w.document.querySelectorAll('.feed details').length === 3 && !get('.feed [data-action=hunk]'),
    '目录连续预览同时展示部分暂存文件的两个版本，保持只读');
  await step('select',orders);
  get('[data-action=select][data-value="' + users + '"]').dispatchEvent(
    new w.MouseEvent('click',{ctrlKey:true,bubbles:true}));
  await waitFor(() => true);
  check(w.document.querySelectorAll('.feed details').length === 3, 'Ctrl 多选连续阅读');
  await step('select',orders);
  const pair = async () => {
    click('pick-line','-6');
    click('pick-line','+6');
    await step('apply-lines');
  };
  await pair();
  check(readIndex() === base.replace('ref(10)','ref(25)') && current === disk(), '仅暂存选择的替换行');
  await step('kind','index');
  await pair();
  check(readIndex() === base && current === disk(), '逐行取消暂存保留磁盘内容');
  fill('filter','views/orders');
  check(text('#range-warning').includes('2'), '筛选后指明不可见的暂存文件数');
  click('commit');
  check(text('dialog').includes('筛选范围外的 2') && text('dialog').includes(users), '提交确认列出完整范围');
  click('dismiss');
  await step('all-staged');
  await step('select',users);
  click('seen');
  fs.appendFileSync(path.join(repo,users),'\n<!-- 仅工作区修改 -->\n','utf8');
  await step('refresh');
  check(text('.mark-seen').trim() === '已审阅','工作区修改保留提交预览的已阅标记');
  click('settings');
  click('shortcuts');
  click('shortcut-set','seen');
  w.document.body.dispatchEvent(new w.KeyboardEvent('keydown',{key:'m',bubbles:true,cancelable:true}));
  check(mode('shortcuts') && JSON.parse(w.localStorage.getItem('zhilan:shortcuts')).seen === 'M','录入并保存自定义快捷键');
  click('shortcut-default');
  click('dismiss');
  await step('tab','work');
  const before = () => [git('status','--porcelain'),git('diff','--binary'),git('diff','--cached','--binary')].join('\n');
  const uncommitted = before();
  await step('shelves');
  get('#shelf-new').checked = true;
  fill('shelf-message','临时保存订单改动');
  click('shelf-save');
  await step('confirm');
  check(!git('status','--porcelain') && git('stash','list').includes('临时保存订单改动'),'收起全部本地改动及未跟踪文件');
  await step('shelves');
  await step('shelf-inspect');
  check(text('dialog').includes(users) && text('dialog').includes('审阅清单.md'), '恢复前核对文件列表');
  get('#restore-index').checked = true;
  await step('shelf-apply');
  check(uncommitted === before() && !!git('stash','list'), '精确还原工作区与暂存，保留临时保存记录');
  const old = git('rev-parse','HEAD');
  fill('message','核对订单后提交并推送');
  await step('commit-push');
  check(mode('confirm') && git('rev-parse','HEAD') === old, '点击提交并推送仍须确认提交范围');
  await step('confirm');
  const head = git('rev-parse','HEAD');
  check(mode('sync') && text('dialog').includes('已提交') && head !== old && remoteHead(original) === old,
    '先完成本地提交，远端等待确认');
  await step('sync-inspect');
  await step('confirm');
  check(remoteHead(original) === head && git('rev-parse','HEAD^') === old && disk() === current && !!git('diff'),
    '只推送一次提交并保留剩余工作区改动');
};
