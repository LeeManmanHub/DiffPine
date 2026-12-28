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
      const file = ['diff','log','conflict'].includes(req.action) ? req.path || '' : '';
      const kind = req.action === 'diff' ? req.kind : '';
      const revision = req.action === 'changed' || kind === 'history' ? req.oid : '';
      const key = req.action === 'syncPreview'
        ? [req.action, req.kind, req.remote, req.target].join('|')
        : [req.action, file, kind, revision].join('|');
      const ok = Object.hasOwn(replies, key);
      const data = ok ? replies[key] : '浏览器回归页只开放已录制的只读操作。';
      queueMicrotask(() => channel.dispatchEvent(new MessageEvent('message', {
        data: JSON.stringify({ id: req.id, ok, data })
      })));
    }
  };
})();
