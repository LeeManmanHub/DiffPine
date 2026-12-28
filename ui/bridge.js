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
    const callback = callbacks.get(message.id);
    if (!callback) { return; }
    callbacks.delete(message.id);
    callback(message.ok, message.ok ? JSON.stringify(message.data) : String(message.data));
    initialized = true;
  });

  /** 局部刷新后保留输入焦点、光标和不同面板各自的滚动位置。 */
  function put(id, html) {
    const region = byId(id);
    const focus = document.activeElement;
    const preserve = focus?.id && region.contains(focus);
    const selection = preserve && 'selectionStart' in focus ? [focus.selectionStart, focus.selectionEnd] : null;
    const positions = Array.from(region.querySelectorAll('[data-keep]'), node => [node.id, node.scrollLeft, node.scrollTop]);
    region.innerHTML = html;
    if (preserve) {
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
      case 'busy':
        body.classList.toggle('busy', Boolean(text));
        if (byId('message')) { byId('message').readOnly = Boolean(text); }
        break;
      case 'toast': note(text, false); break;
      case 'error': note(text, true); break;
      case 'focus': byId(text)?.focus(); break;
      case 'reset': byId(text)?.scrollTo(0, 0); break;
      case 'font': body.style.setProperty('--code-size', Math.min(20, Math.max(11, Number(text) || 13)) + 'px'); break;
      case 'dialog':
        if (!text) {
          if (dialog.open) { dialog.close(); }
        } else {
          dialog.dataset.mode = text;
          if (!dialog.open) { dialog.showModal(); }
          if (text === 'open') { dialog.querySelector('input')?.focus(); }
          if (text === 'confirm') { dialog.querySelector('.modal-foot [data-action=dismiss]')?.focus(); }
        }
        break;
      case 'reveal': {
        const item = document.querySelector(text === 'file' ? '.file.active' : '.log-item.active');
        item?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
        break;
      }
      case 'block': moveBlock(text); break;
    }
  }

  function send(key, value = '') {
    if (handler) { handler(key, value); }
  }

  document.addEventListener('click', event => {
    const target = event.target.closest('button[data-action]');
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
    if (target.id === 'message' || target.id === 'filter') { send(target.id, target.value); }
    if (target.id === 'log-input' && !target.value) { send('search-log'); }
  }
  document.addEventListener('compositionstart', () => { composing = true; });
  document.addEventListener('compositionend', event => { composing = false; inputChanged(event.target); });
  document.addEventListener('input', event => {
    if (!event.isComposing && !composing) { inputChanged(event.target); }
  });
  document.addEventListener('change', event => {
    if (event.target.id === 'scope') { send('scope', event.target.value); }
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
    else if (dialog.open) { return; }
    else if (event.ctrlKey && key === 'o') { command = 'open'; }
    else if (body.dataset.page === 'welcome') { return; }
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
  function resize(pixels) {
    const width = Math.max(220, Math.min(680, pixels));
    body.style.setProperty('--sidebar', width + 'px');
    save('width', String(width));
  }
  if (Number(load('width'))) { resize(Number(load('width'))); }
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
  grip.addEventListener('dblclick', () => { resize(332); });

  function date(input) {
    const d = new Date(input);
    if (Number.isNaN(d.valueOf())) { return input; }
    const pair = n => String(n).padStart(2, '0');
    return d.getFullYear() + '-' + pair(d.getMonth() + 1) + '-' + pair(d.getDate()) + ' ' + pair(d.getHours()) + ':' + pair(d.getMinutes());
  }

  window.zhilan = { bind: fn => { handler = fn; }, native, put, effect, load, save, date };
})();
