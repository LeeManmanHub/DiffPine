/** 只在新建样例中验证变更列表与真实 Git 索引、预览和提交的边界。@author liy */
'use strict';
const fs = require('node:fs');
const path = require('node:path');

module.exports = async function changelists({w,get,git,repo,text,mode,check,click,fill,waitFor,failures}) {
  const held = '暂不提交';
  const base = 'base/base.iml';
  const users = 'web/src/views/users/index.vue';
  const example = 'api/api.iml.example';
  const list = '说明 & <配置>';
  const listKey = 'zhilan:changelists:' + repo.replaceAll('\\','/').toLowerCase();
  const files = () => [...w.document.querySelectorAll('#file-scroll [data-action=select]')].map(e => e.dataset.value);
  const entry = file => get('[data-action="select"][data-value="'+file+'"]');
  const selected = file => entry(file)?.closest('.file')?.querySelector('.check.on');
  const state = () => [git('status','--porcelain','-z'),git('write-tree'),git('diff','--binary')].join('\n');
  const headFiles = () => git('-c','core.quotepath=false','diff','--no-renames','--name-only','HEAD^','HEAD');
  const step = async (key, value) => {
    click(key, value);
    await waitFor(() => true);
    if (mode('problem') || failures.length) { throw Error(key + ' ' + text('dialog') + failures.join(' ')); }
  };
  const menu = (file, folder = false) => {
    const target = folder ? get('[data-action="read-dir"][data-value="'+file+'"]') : entry(file);
    if (!target) { throw Error('未显示路径 ' + file); }
    target.dispatchEvent(new w.MouseEvent('contextmenu',{bubbles:true,cancelable:true,button:2,clientX:240,clientY:210}));
  };
  const switchList = async name => {
    await step('cl-manage');
    await step('cl-switch',name);
  };
  const original = state();
  const index = git('rev-parse',':'+base);
  const disk = fs.readFileSync(path.join(repo,base),'utf8');
  check(files().length===11 && selected(base) && !entry('out/local.iml'),'跟踪的模块配置保留，未跟踪产物仍归类');
  check(!get('#dock [data-value="index"]') && get('#composer [data-value="index"]'),'工作区内直接预览，侧栏不再分设提交预览');
  // 使用真实事件路由，拖放不从系统传入路径，选择和提交互相隔离。
  const heads = () => [...w.document.querySelectorAll('#cl-stack .cl-toggle')];
  const header = name => heads().find(e => e.dataset.value===name);
  const active = () => heads().filter(e=>e.getAttribute('aria-expanded')==='true').map(e=>e.dataset.value);
  // jsdom 没有布局或指针捕获。模拟捕获后事件目标固定在文件树，落点由坐标决定。
  const tree = get('#explorer');
  let captured = null;
  tree.setPointerCapture = id => { captured = id; };
  tree.hasPointerCapture = id => captured === id;
  tree.releasePointerCapture = () => { captured = null; };
  const drag = async (source, dest, end = 'drop') => {
    const target = header(dest);
    const emit = (node,type,x) => node.dispatchEvent(new w.MouseEvent(type,{
      bubbles:true,cancelable:true,buttons:type==='pointerup'?0:1,clientX:x,clientY:50
    }));
    const hit = w.document.elementFromPoint;
    w.document.elementFromPoint = x => x===200 ? target.querySelector('b') : source;
    if (source) { emit(source,'pointerdown',10); }
    emit(tree,'pointermove',end==='jitter'?12:200);
    const over = !!target.closest('.cl-over') && captured !== null;
    if (end==='cancel') { emit(tree,'pointercancel',200); }
    if (end==='escape') { tree.dispatchEvent(new w.KeyboardEvent('keydown',{key:'Escape',bubbles:true})); }
    if (end==='blur') { w.dispatchEvent(new w.Event('blur')); }
    emit(tree,'pointerup',end==='outside'?10:200);
    w.document.elementFromPoint = hit;
    if (captured !== null || get('.cl-drag-badge,.cl-over,.cl-dragging')) { throw Error('未结束拖动'); }
    await waitFor(()=>true);
    return over;
  };
  const doc = 'docs/使用说明.md';
  const todo = 'docs/审阅清单.md';
  check(heads().length===2 && active().length===1 && active()[0]==='' && header(held),'空列表保留标题和拖放入口');
  await step('cl-switch','');
  check(!active().length && get('#file-scroll').hidden,'再次点击展开标题可收起整个目录树');
  await step('cl-switch','');
  check(!get('#file-scroll').hidden && entry(doc).hasAttribute('data-cl-source') && !entry(doc).draggable,'使用窗口内指针移动，避免触发 Windows 原生拖放');
  check(!await drag(entry(doc),held,'jitter') && entry(doc),'轻微移动不认定为拖放');
  check(await drag(entry(doc),held,'outside') && entry(doc),'松手时重新判断落点，离开标题不能误移');
  check(await drag(entry(doc),held,'blur') && entry(doc),'窗口失焦清理拖动状态');
  check(!await drag(null,held) && !await drag(entry(doc),'') && entry(doc),'拒绝外部拖入及原列表内移动');
  check(await drag(entry(doc),held,'cancel') && entry(doc) && !get('.cl-over'),'取消拖动清除提示且不改变分组');
  await step('cl-batch');
  check(!get('#composer .commit') && !get('[data-action=cl-pick][aria-checked=true]'),'批量选择不会默认勾上部分暂存文件');
  await step('cl-pick-dir','docs');
  check(await drag(entry(doc),held,'escape') && entry(doc) && text('[data-action=cl-apply]').includes('2'),'Esc 只取消拖放，保留批量选择');
  await step('refresh');
  check(text('[data-action=cl-apply]').includes('2'),'目录批量选择可跨刷新保留');
  w.document.body.dispatchEvent(new w.KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
  check(selected(base) && !selected(doc) && !get('[data-action=cl-cancel]'),'Esc 结束批量模式，原提交选择保持不变');
  await step('cl-batch');
  await step('cl-pick',doc);
  await step('cl-pick',todo);
  await step('cl-apply');
  await step('cl-move',held);
  check(!entry(doc) && !entry(todo) && selected(base) && original===state(),'批量按钮移入两项，不触及已暂存配置');
  await step('cl-switch',held);
  check(active().length===1 && active()[0]===held && files().length===2,'点标题直接切换，只有目标组展开');
  await step('cl-batch');
  await step('cl-pick-dir','');
  check(await drag(entry(doc),'') && entry(todo) && entry(doc) && active()[0]==='','暂不提交也能整组拖回，移空后返回默认变更');
  fill('filter','使用说明');
  await waitFor(()=>true);
  await drag(get('[data-action=read-dir][data-value=docs]'),held);
  fill('filter','');
  await waitFor(()=>true);
  check(!entry(doc) && entry(todo),'拖目录只移入筛选命中的文件');
  await step('cl-switch',held);
  await drag(entry(doc),'');
  await step('select',doc);
  entry(todo).dispatchEvent(new w.MouseEvent('click',{bubbles:true,ctrlKey:true}));
  await waitFor(()=>true);
  await drag(entry(todo),held);
  check(!entry(doc) && !entry(todo) && selected(base),'Ctrl 多选后拖动一起移入，不混入提交勾选项');
  await step('cl-switch',held);
  await drag(get('[data-action=read-dir][data-value=docs]'),'');
  check(entry(doc) && entry(todo) && original===state(),'拖回整个目录后工作区和索引完全一致');
  menu(base);
  click('batch-file');
  fill('batch-name','之前建立的计划');
  await step('batch-add');
  fill('filter','api.iml');
  await waitFor(()=>true);
  menu('api/api.iml');
  click('cl-iml');
  check(mode('confirm') && text('dialog').includes('orders/orders.IML') && !text('dialog').includes(example),
    '批量收起给出筛选外路径，扩展名忽略大小写但不匹配近似名称');
  click('dismiss');
  check(entry('api/api.iml') && original===state(),'取消批量移动不改变列表、索引和工作区');
  menu('api/api.iml');
  click('cl-iml');
  await step('confirm');
  check(files().join()===example && text('.cl-bar').includes('暂不提交 4'),'只收起精确的四个 .iml，保留当前筛选');
  fill('filter','');
  await waitFor(()=>true);
  check(files().length===7 && text('#dock nav').includes('7') && original===state(),'收起四个路径同步更新计数，不改变 Git 或磁盘');
  await step('cl-switch',held);
  check(files().length===4 && !!get('.file.active') && !get('#explorer .check') && !get('#composer .commit'),
    '暂不提交可直接看差异，不能全选或提交');
  await step('select',base);
  check(text('#diff-scroll').includes('version="6"') && !get('[data-action=pick-line]'),'暂不提交可审阅部分暂存的工作区侧');
  await step('kind','index');
  check(text('#diff-scroll').includes('version="5"') && !text('#diff-scroll').includes('version="6"'),'暂存侧仍是原始版本');
  menu(base);
  await step('cl-return',base);
  await step('cl-switch','');
  check(entry(base) && !selected(base) && git('rev-parse',':'+base)===index,'移回默认需要重新勾选，保留暂存区');
  menu(base);
  await step('cl-file',base);
  await step('cl-move',held);
  await step('refresh');
  await step('open');
  await step('repository');
  check(!entry(base) && files().length===7 && original===state(),'刷新并重新打开仓库仍保留排除关系');
  await step('projects');
  check(text('#project-rows').includes('7 改动') && text('#project-rows').includes('4 暂不提交'),
    '多仓库工作台单独统计暂不提交文件');
  await step('dismiss');
  const branch = git('branch','--show-current');
  git('switch','-q','-c','feature/lists');
  await step('refresh');
  check(!entry(base) && text('.cl-bar').includes('暂不提交 4'),'同一工作树切分支保留本机分组');
  git('switch','-q',branch);
  await step('refresh');
  check(original===state() && files().length===7,'切回原分支勾选范围及部分暂存版本不变');
  await step('batches');
  await step('batch-open','0');
  check(text('dialog').includes('不在当前列表'),'已有提交计划提示已排除的文件');
  click('batch-preview');
  check(mode('batch-detail') && !get('[data-action=batch-confirm]'),'不允许用旧计划绕过排除规则');
  click('dismiss');
  fill('filter','使用说明');
  await waitFor(()=>true);
  menu('docs',true);
  click('cl-folder');
  fill('cl-name',list);
  await step('cl-create');
  fill('filter','');
  await waitFor(()=>true);
  check(!entry('docs/使用说明.md') && entry('docs/审阅清单.md'),'文件夹移动只处理筛选范围，保留同目录其他改动');
  menu(example);
  click('cl-file');
  await step('cl-move',list);
  await step('toggle-dir','');
  check(!entry(base) && !entry(example) && !entry('docs/使用说明.md') && selected(users),'默认全选排除其他列表和暂不提交');
  fill('message','test: 只提交当前变更列表');
  fill('filter','orders/index');
  await waitFor(()=>true);
  const beforePreview = get('#filter').value;
  await step('tab','index');
  check(get('body').dataset.page==='work' && get('#dock [data-value="work"]').getAttribute('aria-current')==='page' &&
    files().length===5 && !entry(base),'预览不会脱离工作区，展示包含筛选外的全部勾选项');
  await step('select',users);
  check(text('#diff-scroll').includes('客户与订单') && !text('#diff-scroll').includes('客户与最近订单'),'预览只用即将提交的暂存版本');
  click('file-menu');
  await step('menu-seen');
  await step('tab','work');
  check(get('#filter').value===beforePreview && get('#message').value==='test: 只提交当前变更列表','返回恢复筛选和提交草稿');
  fill('filter','');
  await waitFor(()=>true);
  await step('select',users);
  await step('kind','index');
  check(!!get('.reviewed-file') && !entry(users).querySelector('.seen'),'同版本共用已阅标记，未暂存侧仍待审');
  await step('commit');
  check(!text('.commit-list').includes(base) && !text('.commit-list').includes(example) && text('dialog').includes('将保留在暂存区'),
    '提交确认和遗漏提醒不混入其他列表');
  await step('confirm');
  check(!headFiles().includes('.iml') && !headFiles().includes('使用说明.md') && git('rev-parse',':'+base)===index &&
    fs.readFileSync(path.join(repo,base),'utf8')===disk && git('show','HEAD:'+base).includes('version="4"'),'真实提交保留排除项的 HEAD、索引及磁盘三个版本');
  check(entry(users) && !entry(users).querySelector('.seen') && !entry(users).textContent.includes('待复查'),
    '已阅的暂存版本提交后，剩余磁盘改动仍属尚未审阅');
  await step('tab','history');
  await step('revision-tools');
  await step('amend');
  check(get('#amend-index')?.disabled && text('dialog').includes('其他变更列表'),
    '修订最近提交时不能捎带排除路径的暂存内容');
  await step('dismiss');
  await step('tab','work');
  await switchList(list);
  check(files().length===2 && text('.cl-picker').includes(list) && !get('.cl-picker 配置'),'自定义列表名称安全显示，独立查看文件');
  await step('toggle-file',example);
  fill('message','test: 自定义列表提交');
  await step('commit');
  await step('confirm');
  check(headFiles()===example && git('rev-parse',':'+base)===index,'自定义列表只提交本组勾选项');
  await step('cl-manage');
  click('cl-edit',list);
  fill('cl-name','暂不提交');
  click('cl-rename');
  check(mode('cl-edit') && get('#cl-name'),'保留名称禁止重名');
  fill('cl-name','项目文档');
  await step('cl-rename');
  check(mode('cl-manage') && text('dialog').includes('项目文档'),'自定义列表可重命名');
  click('cl-edit','项目文档');
  click('cl-delete');
  await step('confirm');
  click('dismiss');
  check(entry('docs/使用说明.md') && !selected('docs/使用说明.md') && !entry(base),'删除列表只移回所属路径且不勾选');
  await step('toggle-dir','');
  await step('cl-manage');
  await step('cl-selected');
  await step('cl-move',held);
  check(files().length===0 && text('#review').includes('其他变更列表') && !text('#review').includes('工作区干净'),'批量移动勾选项后不会误报工作区干净');
  await step('cl-manage');
  click('cl-edit',held);
  click('cl-delete');
  await step('confirm');
  click('dismiss');
  check(entry(base) && !selected(base) && git('rev-parse',':'+base)===index && !fs.existsSync(path.join(repo,'.gitignore')),
    '全部移回默认不会改写索引或 .gitignore');
  const cleanHead = git('rev-parse','HEAD');
  const saved = w.localStorage.getItem(listKey);
  const before = state();
  await step('toggle-file',base);
  fill('message','test: 不应产生提交');
  await step('commit');
  w.localStorage.setItem(listKey,JSON.stringify({names:[held],paths:{[base]:held}}));
  await step('confirm');
  check(git('rev-parse','HEAD')===cleanHead && before===state() && text('#toast').includes('另一个窗口'),
    '确认期间另一窗口排除文件时拒绝过期提交');
  await step('refresh');
  check(!entry(base) && !get('[data-action=commit]:not(:disabled)'),'刷新后展示另一窗口的分组');
  w.localStorage.setItem(listKey,'{invalid');
  await step('refresh');
  check(get('[data-action=cl-reset]') && !get('[data-action=commit]:not(:disabled)'), '损坏记录不会意外纳入已暂存文件');
  w.localStorage.setItem(listKey,saved);
  await step('refresh');
  const generated = 'out/local.iml';
  await step('browse-new');
  click('toggle-file',generated);
  await step('confirm');
  await step('refresh');
  await step('tab','index');
  check(files().filter(path=>path===generated).length===1 && selected(generated),
    '产物页明确勾选的路径刷新后仍在提交预览里，且只出现一次');
  await step('toggle-file',generated);
  await step('tab','work');
  if (get('[data-action=back-changes]')) { await step('back-changes'); }
  check(!entry(generated) && state()===before,'取消手选产物只影响提交范围');
  git('add','--',generated);
  await step('refresh');
  menu(generated);
  await step('cl-file',generated);
  await step('cl-move',held);
  git('restore','--staged','--',generated);
  await step('refresh');
  await switchList(held);
  check(entry(generated) && !get('#explorer .check'),'外部取消暂存后已分组的未跟踪产物仍能从列表找回');
  menu(generated);
  await step('cl-return',generated);
  check(!entry(generated) && text('.untracked-link').includes('1') && state()===before,
    '移回后恢复原产物分类，样例内容和暂存区保持一致');
  check(failures.length===0,'没有未处理的界面错误');
};
