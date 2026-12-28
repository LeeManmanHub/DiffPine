/** DOM 与 WebView2 的薄适配层。Git 业务和状态由 MoonBit 处理。@author liy */
(() => {
  'use strict';
  const byId = id => document.getElementById(id);
  const body = document.body;
  const dialog = byId('dialog');
  const callbacks = new Map();
  const webview = window.chrome?.webview;
  let counter = 0;
  let notifyTimer;
  let handler;
  let activated;
  let composing = false;
  let initialized = false;
  const prefix = 'zhilan:';

  function load(key) {
    try { return localStorage.getItem(prefix + key) || ''; }
    catch { return ''; }
  }

  function save(key, text) {
    try { localStorage.setItem(prefix + key, text); }
    catch { note('本地设置存储空间不足，部分偏好未保存。', true); }
  }

  function note(text, error) {
    const toast = byId('toast');
    clearTimeout(notifyTimer);
    if (dialog.open) {
      let hint = dialog.querySelector('.dialog-note');
      if (!hint) {
        hint = document.createElement('div');
        hint.className = 'dialog-note';
        hint.setAttribute('role', 'alert');
        dialog.querySelector('.modal-head')?.after(hint);
      }
      hint.classList.toggle('success', !error);
      hint.textContent = text;
      return;
    }
    toast.textContent = text;
    toast.className = error ? 'error' : '';
    toast.hidden = false;
    if (error) { console.warn(text); }
    notifyTimer = setTimeout(() => { toast.hidden = true; }, error ? 10500 : 2850);
  }
  byId('toast').onclick = () => { byId('toast').hidden = true; };
  window.addEventListener('error', event => { note(event.message || '界面加载失败', true); });

  /** 每个本地请求与一个回调关联，返回数据不经过脚本拼接。 */
  function native(action, repo, token, params, callback) {
    if (!webview) { callback(false, '请从 ZhiLanGit.exe 打开枝览。'); return; }
    const id = ++counter;
    callbacks.set(id, callback);
    webview.postMessage(JSON.stringify({ ...JSON.parse(params), id, action, repo, token }));
  }
  webview?.addEventListener('message', event => {
    const message = JSON.parse(event.data);
    if (message.id === 0 && message.command === 'exit') {
      window.zhilanMerge?.command('exit');
      return;
    }
    const callback = callbacks.get(message.id);
    if (!callback) { return; }
    callbacks.delete(message.id);
    callback(message.ok, message.ok ? JSON.stringify(message.data) : String(message.data));
    initialized = true;
  });

  // 差异很长时，左右两栏共享水平滚动条。行号和区块操作固定在可见区域。
  // 推迟到下一帧再写入几何属性，避免同帧内触发 ResizeObserver 循环。
  let resizeFrame = 0;
  const diffSize = new ResizeObserver(() => {
    cancelAnimationFrame(resizeFrame);
    resizeFrame = requestAnimationFrame(adjustDiff);
  });
  let measured = 0;
  function adjustDiff() {
    const view = byId('diff-scroll');
    if (!view) { return; }
    if (view.classList.contains('united') && !view.classList.contains('wrap')) {
      view.style.setProperty('--view-width', view.clientWidth + 'px');
    }
    const bar = byId('split-scroll');
    if (!bar) { return; }
    if (!measured) {
      for (const fragment of view.querySelectorAll('.fragment')) { measured = Math.max(measured, fragment.offsetWidth); }
    }
    const code = view.querySelector('.code-line code');
    const extra = Math.max(0, measured - (code?.clientWidth || 0) + 3);
    bar.hidden = extra <= 0;
    bar.firstElementChild.style.width = (view.clientWidth + extra) + 'px';
    view.style.setProperty('--code-x', -bar.scrollLeft + 'px');
  }

  function connectDiff() {
    diffSize.disconnect();
    measured = 0;
    const view = byId('diff-scroll');
    if (!view) { return; }
    diffSize.observe(view);
    const bar = byId('split-scroll');
    if (bar) {
      bar.addEventListener('scroll', () => view.style.setProperty('--code-x', -bar.scrollLeft + 'px'));
      view.addEventListener('wheel', event => {
        if (!bar.hidden && (event.shiftKey || Math.abs(event.deltaX) > Math.abs(event.deltaY))) {
          event.preventDefault();
          bar.scrollLeft += event.deltaX || event.deltaY;
        }
      }, { passive: false });
    }
    adjustDiff();
  }

  /** 局部刷新后保留输入焦点、光标和不同面板各自的滚动位置。 */
  function put(id, html) {
    const region = byId(id);
    const focus = document.activeElement;
    const preserve = focus?.id && region.contains(focus);
    const selection = preserve && 'selectionStart' in focus ? [focus.selectionStart, focus.selectionEnd] : null;
    const positions = Array.from(region.querySelectorAll('[data-keep]'), node => [node.id, node.scrollLeft, node.scrollTop]);
    // 输入路径时只更新标题和结果列表。保留原输入节点，让输入法、撤销栈和选区不被中断。
    const finder = preserve && focus.matches('input[type=search]') ? focus.closest('.finder') : null;
    let keptInput = false;
    if (finder && finder.parentElement === region) {
      const update = document.createElement('template');
      update.innerHTML = html;
      const fresh = update.content.querySelector('.finder');
      const input = fresh?.querySelector('input');
      if (input?.id === focus.id && input.value === focus.value) {
        const title = fresh.previousElementSibling;
        while (finder.previousSibling) { finder.previousSibling.remove(); }
        while (finder.nextSibling) { finder.nextSibling.remove(); }
        if (title) { finder.before(title); }
        fresh.remove();
        finder.after(update.content);
        keptInput = true;
      }
    }
    if (!keptInput) { region.innerHTML = html; }
    if (id === 'review') { connectDiff(); }
    if (preserve && !keptInput) {
      const replacement = byId(focus.id);
      replacement?.focus({ preventScroll: true });
      if (selection && replacement?.setSelectionRange) { replacement.setSelectionRange(...selection); }
    }
    for (const [key, left, top] of positions) { byId(key)?.scrollTo(left, top); }
  }

  function moveBlock(direction) {
    const view = byId('diff-scroll');
    if (!view) { return; }
    const offsets = Array.from(view.querySelectorAll('.hunk'), item => item.offsetTop);
    const next = direction === 'next'
      ? offsets.find(top => top > view.scrollTop + 3)
      : offsets.reverse().find(top => top < view.scrollTop - 3);
    if (next != null) { view.scrollTo({ top: next, behavior: 'smooth' }); }
  }

  function effect(name, text) {
    switch (name) {
      case 'theme': document.documentElement.dataset.theme = text; break;
      case 'page': body.dataset.page = text; break;
      case 'accent': document.documentElement.dataset.accent = text; break;
      case 'density': body.dataset.density = text; break;
      case 'busy':
        body.classList.toggle('busy', Boolean(text));
        if (byId('message')) { byId('message').readOnly = Boolean(text); }
        break;
      case 'toast': note(text, false); break;
      case 'error': note(text, true); break;
      case 'focus': byId(text)?.focus(); break;
      case 'reset': byId(text)?.scrollTo(0, 0); break;
      case 'font':
        body.style.setProperty('--code-size', Math.min(20, Math.max(11, Number(text) || 13)) + 'px');
        measured = 0;
        adjustDiff();
        break;
      case 'dialog':
        if (!text) {
          if (dialog.open) { dialog.close(); }
        } else {
          dialog.dataset.mode = text;
          if (!dialog.open) { dialog.showModal(); }
          if (text === 'open') { dialog.querySelector('input')?.focus(); }
          if (text === 'branches') { byId('branch-filter')?.focus(); }
          if (text === 'branch-form') { byId('local-name')?.focus(); }
          if (text === 'plan') { dialog.querySelector('[data-action=sync-back], [data-action=branch-back]')?.focus(); }
          if (text === 'confirm') { dialog.querySelector('.modal-foot [data-action=dismiss]')?.focus(); }
        }
        break;
      case 'reveal': {
        const item = document.querySelector(text === 'file' ? '.file.active' : '.log-item.active');
        item?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
        break;
      }
      case 'plan-file':
        for (const row of dialog.querySelectorAll('[data-action=plan-file]')) {
          row.classList.toggle('active', row.dataset.value === text);
        }
        break;
      case 'block': moveBlock(text); break;
    }
  }

  function send(key, value = '') {
    if (handler) { handler(key, value); }
  }

  // 第一次选中会重绘文件树，浏览器可能不再发出 dblclick，按路径识别连续点击。
  let lastSelection = null;
  document.addEventListener('click', event => {
    const target = event.target.closest('button[data-action]');
    const previous = lastSelection;
    lastSelection = null;
    if (target?.dataset.unmerged && !target.disabled) {
      const path = target.dataset.value;
      if ((previous && previous.path === path && event.timeStamp - previous.time < 450) ||
          (event.detail === 0 && target.closest('.row.active'))) {
        send('open-conflict', path);
        return;
      }
      lastSelection = { path, time: event.timeStamp };
    }
    if (target && !target.disabled) { send(target.dataset.action, target.dataset.value || ''); }
  });
  dialog.addEventListener('cancel', event => { event.preventDefault(); send('dismiss'); });
  dialog.addEventListener('click', event => {
    if (event.target !== dialog) { return; }
    const rect = dialog.getBoundingClientRect();
    if (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom) {
      send('dismiss');
    }
  });

  function inputChanged(target) {
    if (['message', 'filter', 'branch-filter', 'remote-target'].includes(target.id)) { send(target.id, target.value); }
    if (target.id === 'log-input' && !target.value) { send('search-log'); }
  }
  document.addEventListener('compositionstart', () => { composing = true; });
  document.addEventListener('compositionend', event => { composing = false; inputChanged(event.target); });
  document.addEventListener('input', event => {
    if (!event.isComposing && !composing) { inputChanged(event.target); }
  });
  document.addEventListener('change', event => {
    if (['scope', 'remote-name'].includes(event.target.id)) { send(event.target.id, event.target.value); }
    if (event.target.id === 'sync-track') { send('sync-track', event.target.checked ? '1' : ''); }
  });
  window.addEventListener('focus', () => {
    clearTimeout(activated);
    if (!initialized || dialog.open || body.dataset.page === 'welcome') { return; }
    activated = setTimeout(() => { if (document.hasFocus()) { send('activate'); } }, 300);
  });

  /** 输入法组词、提交输入框和弹窗不会触发单键浏览命令。 */
  document.addEventListener('keydown', event => {
    if (composing || event.isComposing || event.keyCode === 229 || event.altKey) { return; }
    const key = event.key.toLowerCase();
    const target = event.target;
    const editing = target.matches('input, textarea, select');
    let command = '';
    if (key === 'enter' && (target.id === 'path' || target.id === 'welcome-path')) { command = 'by-path'; }
    else if (dialog.open && key === 'enter' && target.id === 'local-name') {
      event.preventDefault();
      dialog.querySelector('[data-action=switch-confirm]')?.click();
      return;
    }
    else if (dialog.open) { return; }
    else if (event.ctrlKey && key === 'o') { command = 'open'; }
    else if (body.dataset.page === 'welcome') { return; }
    else if (!editing && event.ctrlKey && event.shiftKey && key === 'c') { command = 'copy-full'; }
    else if (!editing && event.ctrlKey && event.shiftKey && key === 'e') { command = 'reveal'; }
    else if (event.ctrlKey && key === 'b') { command = 'branches'; }
    else if (event.ctrlKey && key === 'p') {
      event.preventDefault();
      byId('filter')?.focus();
      byId('filter')?.select();
      return;
    } else if (key === 'enter' && target.id === 'log-input') { command = 'search-log'; }
    else if (event.ctrlKey && key === 'enter' && body.dataset.page !== 'history') { command = 'commit'; }
    else if (key === 'f5') { command = 'refresh'; }
    else if (key === 'escape' && editing) { target.blur(); return; }
    else if (!editing && !event.ctrlKey && !event.metaKey) {
      command = ({ j: 'next', k: 'prev', n: 'next-unseen', r: 'seen', '[': 'prev-block', ']': 'next-block',
        arrowdown: 'next', arrowup: 'prev' })[key] || '';
    }
    if (command) { event.preventDefault(); send(command); }
  });

  /** 树宽度独立于代码区，允许手动调宽以识别长 Java 包名。 */
  const grip = byId('grip');
  function resize(pixels, history = body.dataset.page === 'history') {
    const width = Math.max(history ? 190 : 220, Math.min(680, pixels));
    body.style.setProperty(history ? '--history-width' : '--sidebar', width + 'px');
    save(history ? 'history-width' : 'width', String(width));
  }
  if (Number(load('width'))) { resize(Number(load('width')), false); }
  if (Number(load('history-width'))) { resize(Number(load('history-width')), true); }
  grip.addEventListener('pointerdown', event => {
    if (event.button !== 0) { return; }
    grip.setPointerCapture(event.pointerId);
    body.classList.add('resizing');
  });
  grip.addEventListener('pointermove', event => {
    if (grip.hasPointerCapture(event.pointerId)) {
      resize(event.clientX - byId('sidebar').getBoundingClientRect().left);
    }
  });
  grip.addEventListener('lostpointercapture', () => { body.classList.remove('resizing'); });
  grip.addEventListener('dblclick', () => { resize(body.dataset.page === 'history' ? 280 : 332); });

  // 显示层统一以毫秒时间戳格式化日期。
  function parseTime(milliseconds) {
    const d = new Date(Number(milliseconds));
    if (Number.isNaN(d.valueOf())) { return ''; }
    const pair = n => String(n).padStart(2, '0');
    return d.getFullYear() + '-' + pair(d.getMonth() + 1) + '-' + pair(d.getDate()) + ' ' + pair(d.getHours()) + ':' + pair(d.getMinutes());
  }

  // 关窗信号没有仓库参数，也不经过 Git 请求队列。
  function editorState(kind) {
    webview?.postMessage(JSON.stringify({ id: 0, action: 'editorState', kind }));
  }
  window.zhilan = { editorState, bind: fn => { handler = fn; }, native, put, effect, load, save, parseTime };
})();
