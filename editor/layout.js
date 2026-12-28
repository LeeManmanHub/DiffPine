/** 三栏工作区的静态控件。分支、路径与代码均由调用者作为纯文本绑定。@author liy */
const paths={
  back:'M14 5l-7 7 7 7', up:'M5 15l7-7 7 7',down:'M5 9l7 7 7-7',
  left:'M13 6l-6 6 6 6M7 12h13',right:'M11 6l6 6-6 6M4 12h13',
  close:'M6 6l12 12M6 18L18 6', tick:'M4 12l5 5L20 6',
  undo:'M9 5L3 11l6 6M4 11h8c6 0 8 3 8 8',redo:'M15 5l6 6-6 6m5-6h-8c-6 0-8 3-8 8',
  both:'M3 6l5 6-5 6M21 6l-5 6 5 6M12 4v16',
  search:'M16 16l5 5M10 3a7 7 0 1 1 0 14 7 7 0 1 1 0-14Z',
  compare:'M12 3v18M8 5H4a1 1 0 0 0-1 1v12a1 1 0 0 0 1 1h4M16 5h4a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1h-4',
  settings:'M3 6h5m4 0h9M3 12h11m4 0h3M3 18h4m4 0h10M8 4h4v4H8zM14 10h4v4h-4zM7 16h4v4H7z',
  sync:'M9 15l6-6M8 10l-3 3a4.2 4.2 0 0 0 6 6l3-3M10 8l3-3a4.2 4.2 0 1 1 6 6l-3 3',
  apply:'M4 12l5 5L20 6M3 6h6M3 9h3',smart:'M10 3l2.4 6.6L19 12l-6.6 2.4L10 21l-2.4-6.6L1 12l6.6-2.4zM19 2v6m-3-3h6',
  more:'M5 12h.2M12 12h.2M19 12h.2', file:'M5 3h9l5 5v13H5zM14 3v6h5M8 13h8M8 17h5',
  edit:'M5 16L17 4l3 3L8 19l-5 2zM14 7l3 3', branch:'M6 3v13m2-4q10 0 10-6M6 16a2.5 2.5 0 1 0 .1 0M18 2a2.5 2.5 0 1 0 .1 0'
};

export function icon(key) {
  return '<svg class="i" aria-hidden="true" viewBox="0 0 24 24"><path d="'+paths[key]+'" stroke-width="'+(key==='more'?3.8:1.8)+'"/></svg>';
}

export function button(cmd,key,label,hint,cls='') {
  return '<button type="button" data-merge="'+cmd+'" class="btn '+cls+(label?'':' square')+
    '" title="'+(hint||label)+'" aria-label="'+(label||hint)+'">'+(key?icon(key):'')+
    (label?'<span>'+label+'</span>':'')+'</button>';
}

function panel(name,label) {
  const middle=name==='result';
  const heading='<div class="mc-pane-label">'+icon(middle?'edit':'branch')+'<b>'+label+'</b></div>';
  return '<div class="mc-pane mc-'+name+'"><div class="mc-pane-head">'+heading+
    (middle?'<small id="mc-result-note">可编辑</small><small id="mc-encoding"></small>':
      '<span id="mc-'+name+'-label" class="truncate"></span>'+button('take-'+name,'','整份采用','整份替换，含非冲突内容','mc-whole'))+
    '</div><div class="mc-code" id="mc-'+name+'"></div></div>';
}

function lane(name,label) {
  return '<div class="mc-lane mc-'+name+'"><div class="mc-handle" role="separator" tabindex="0" aria-label="调整'+label+
    '栏宽度" aria-orientation="vertical" title="拖动调整宽度，双击恢复均分" data-resize="'+name+
    '"></div><div class="mc-controls" id="mc-'+name+'-lane"></div></div>';
}

function checkbox(key,title) {
  return '<label>'+title+'<input data-pref="'+key+'" aria-label="'+title+'" type="checkbox" role="switch"></label>';
}

function select(key,title,options) {
  return '<label>'+title+'<select data-pref="'+key+'" aria-label="'+title+'">'+options.map(n=>'<option value="'+n+'">'+n+'</option>').join('')+'</select></label>';
}

const settings='<div class="mc-pop scroll" id="mc-prefs" hidden><b>合并偏好</b>'+
  select('size','代码字号',[11,12,13,14,15,16,18,20])+select('tab','缩进宽度',[2,4,8])+
  checkbox('numbers','显示行号')+checkbox('wrap','自动换行')+checkbox('spaces','显示空格与制表符')+
  checkbox('syntax','语法高亮')+checkbox('words','突出行内差异')+checkbox('sync','联动滚动')+
  checkbox('advance','处理后跳到下个待办')+checkbox('auto','打开时合入非冲突改动')+
  '<small>自动合入从下次打开文件时生效。拖动分隔线可调整列宽。</small>'+
  button('reset-prefs','','恢复默认偏好','恢复默认偏好和三栏宽度')+'</div>';

// 搜索面板横跨工作区，防止只有当前编辑器向下移动。
const findBar=(id,label)=>'<div class="mc-search-slot" id="mc-find-'+id+'" data-label="'+label+'"></div>';

export const layout =
  '<div class="mc-work"><div class="mc-top">'+
    button('leave','back','所有冲突','返回冲突列表 · Esc')+'<i></i><div class="mc-file">'+icon('file')+
    '<strong class="truncate" id="mc-filename"></strong><small class="truncate" id="mc-path"></small></div>'+
    '<span id="mc-count" role="status"></span><i></i>'+
    button('undo','undo','','撤销 · Ctrl+Z')+button('redo','redo','','重做 · Ctrl+Y')+
    button('search','search','','查找与替换 · Ctrl+F')+button('compare','compare','版本对比','比较任意两个版本','outlined')+
    button('settings','settings','','合并偏好')+'</div>'+
  '<div class="mc-tools"><div class="mc-jump">'+button('prev','up','','上一处 · Shift+F7')+
    '<button type="button" id="mc-index" data-merge="locate" title="定位到当前区块"></button>'+button('next','down','','下一处 · F7')+
    '</div>'+button('filter','','跳过已处理','仅在待处理区块之间跳转')+'<i></i>'+
    '<span id="mc-status" class="truncate"></span><span class="mc-fill"></span>'+
    button('bulk','apply','合入非冲突改动','合入所有尚未处理的非冲突改动')+
    button('smart','smart','简单合并','本块两侧改动不重叠时，尝试自动合并')+
    button('sync','sync','','联动滚动')+button('more','more','','更多合并操作')+'</div>'+
  findBar('left','查找本地')+findBar('result','查找结果')+findBar('right','查找传入')+
  '<div class="mc-split">'+panel('left','本地')+lane('left','本地')+panel('result','合并结果')+lane('right','传入')+panel('right','远端 / 传入')+
  '<div class="mc-map" role="group" aria-label="改动位置，点按跳转"></div></div>'+
  '<div class="mc-actions">'+button('left','right','采用本地','当前块使用本地版本 · Alt+←','mc-local')+
    button('lr','both','保留双方','当前块先本地，后传入')+button('right','left','采用传入','当前块使用传入版本 · Alt+→','mc-remote')+
    '<i></i>'+button('base','','采用祖先','当前块使用共同祖先')+button('manual','tick','确认手改','标记当前块已手动解决 · Alt+Enter','mc-confirm-edit')+
    button('reset','undo','','重置本块')+'<span class="mc-fill"></span><small id="mc-cursor"></small></div>'+
  '<div class="mc-bottom"><span id="mc-message" class="truncate" role="status"></span><span class="mc-fill"></span>'+
    button('save','','保存草稿并关闭','只保存本机草稿，不写仓库 · Ctrl+S','outlined')+
    button('apply','','应用结果','备份、写入并暂存 · Ctrl+Enter','primary')+'</div></div>'+
  settings+'<div id="mc-menu" class="mc-pop mc-menu scroll" hidden></div>'+
  '<div class="mc-compare" hidden><div class="mc-top">'+button('back','back','返回合并','关闭对比 · Esc')+
    '<b class="truncate" id="mc-compare-file"></b><span class="mc-fill"></span><small>只读对比</small></div>'+
    '<div class="mc-pickers"><select aria-label="对比左侧" id="mc-a"></select><select aria-label="对比右侧" id="mc-b"></select></div>'+
    findBar('a','查找左侧')+findBar('b','查找右侧')+'<div class="mc-comparison"></div></div>'+
  '<div class="mc-scrim" hidden><div class="mc-alert" role="alertdialog" aria-modal="true" aria-labelledby="mc-question" aria-describedby="mc-description">'+
    '<h3 id="mc-question"></h3><p id="mc-description"></p><div id="mc-options"></div></div></div>';
