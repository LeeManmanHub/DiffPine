/** 仅供回归测试的离线 WebMessage 播放器。无系统权限，不修改仓库。@author liy */
(() => {
  'use strict';
  const replies = window.testReplies;
  const channel = new EventTarget();
  const errors = [];
  window.addEventListener('error', event => errors.push(event.message));
  window.fixtureErrors = errors;
  window.chrome = window.chrome || {};
  if (window.chrome.webview) { throw new Error('测试页面不能注入原生宿主'); }
  window.chrome.webview = {
    addEventListener: channel.addEventListener.bind(channel),
    postMessage(raw) {
      const req = JSON.parse(raw);
      if (req.id === 0 && req.action === 'editorState') { return; }
      const file = ['rollbackPreview','diff','log','conflict','blame','pictures','scanDiff'].includes(req.action) ? req.path || '' : '';
      const kind = ['diff','blame','pictures','graph','scanDiff'].includes(req.action) || req.kind === 'folder' ? req.kind : '';
      const revision = ['changed','revisionInfo'].includes(req.action) || kind === 'history' ? req.oid : '';
      let key = [req.action, file, kind, revision].join('|');
      if (req.action === 'syncPreview') { key = [req.action, req.kind, req.remote, req.target].join('|'); }
      if (req.action === 'compare') { key = [req.action,req.source,req.target].join('|'); }
      if (req.action === 'diff' && req.source) { key += '|' + req.source; }
      if (req.action === 'pageDiff') { key = req.action + '|' + req.skip; }
      if (req.action === 'overview' && req.path.replaceAll('\\','/') === 'C:/Examples/订单文档') { key = 'overview|side'; }
      const ok = Object.hasOwn(replies, key);
      const data = ok ? replies[key] : '浏览器回归页只开放已录制的只读操作。';
      queueMicrotask(() => channel.dispatchEvent(new MessageEvent('message', {
        data: JSON.stringify({ id: req.id, ok, data })
      })));
    }
  };
})();
