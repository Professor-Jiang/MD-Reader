import {installAppearance} from './appearance.js';
import { createEditor, requiresSource, markdownBlocks } from './core.js';
import { mountBlockBoundaries, leaveCodeAtBoundary } from './block-boundaries.js';
import { mountInteractions } from './interactions.js';
import { icons } from './icons.js';
import { EditorState } from '@tiptap/pm/state';
import { closeHistory } from '@tiptap/pm/history';
import { Marked } from 'marked';
const previewMarkdown = new Marked({gfm:true});
import DOMPurify from 'dompurify';

let outlineTokens=[],lastActiveHeading=-1,outlineScheduled=false;
const session = '__SESSION__';
window.setCodeTheme = mode => {
  document.body.dataset.codeTheme = ['dark', 'light'].includes(mode) ? mode : 'system';
  document.dispatchEvent(new Event('code-theme-change'));
};
installAppearance('markdown');
const send = (type, value) => window.webkit?.messageHandlers.bridge.postMessage({ type, value, session });
const source = document.querySelector('#source');
const sourcePreview = document.querySelector('#source-preview');
let previewText = null;
function renderSourcePreview() {
  if (previewText === source.value) return;
  sourcePreview.innerHTML = DOMPurify.sanitize(previewMarkdown.parse(source.value), {ADD_TAGS:['kbd'],FORBID_TAGS:['style','input','textarea','button','form'],ADD_URI_SAFE_ATTR:[]});
  sourcePreview.querySelectorAll('img').forEach(image => {
    const path = image.getAttribute('src') || '';
    if (/^(?:[a-z][a-z0-9+.-]*:|\/\/)/i.test(path) && !/^(?:marknote:|data:image\/)/i.test(path)) image.removeAttribute('src');
  });
  previewText = source.value;
}
const editorElement = document.querySelector('#editor');
const status = document.querySelector('#status');
let nativeText = '', richText = '', editing = false, sourceMode = false, loading = false, composeDirty = false;
let pendingImages = new Map();
let imageID = 0;
let initialized = false;
let statusTimer;
function notify(text) { status.textContent = text; clearTimeout(statusTimer); statusTimer = setTimeout(() => { status.textContent = ''; }, 4000); }
const editor = createEditor({
  element: editorElement,
  editable: false,
  editorProps: {
    attributes: { 'aria-label': '笔记正文', role: 'textbox', 'aria-multiline': 'true', spellcheck: 'false' },
    handlePaste(view, event) {
      const image = [...(event.clipboardData?.items || [])].find(item => item.type.startsWith('image/'));
      if (image) { event.preventDefault(); upload(image.getAsFile()); return true; }
      return false;
    },
    handleDrop(view, event) {
      const files = [...(event.dataTransfer?.files || [])].filter(file => file.type.startsWith('image/'));
      if (!files.length) return false;
      event.preventDefault();
      const coords = view.posAtCoords({ left: event.clientX, top: event.clientY });
      if (coords) editor.commands.setTextSelection(coords.pos);
      files.forEach(upload); return true;
    },
    handleKeyDown(view, event) {
      if (event.isComposing || view.composing) return false;
      if (leaveCodeAtBoundary(editor, event)) return true;
      if (event.key === 'Enter' && !event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey && view.state.selection.empty && view.state.selection.$from.parent.type.name === 'paragraph') {
        const { $from } = view.state.selection;
        const fence = $from.parent.textContent.match(/^(?:```|~~~)([a-zA-Z0-9_+.-]*)[ \t]*$/);
        if (fence && $from.parentOffset === $from.parent.content.size) {
          event.preventDefault();
          editor.chain().deleteRange({ from: $from.start(), to: $from.end() }).setCodeBlock({ language: fence[1] || null }).run();
          return true;
        }
      }
      if (event.key === 'Escape') { setEditing(false); return true; }
      // Slash opens a real insert palette; typing continues in the same document.
      if (event.key === '/' && view.state.selection.$from.parent.type.name === 'paragraph' && view.state.selection.$from.parent.textContent === '') { showInsertMenu(); return true; }
      return false;
    },
  },
  onUpdate() {
    if (loading) return;
    if (editor.view.composing) { composeDirty = true; return; }
    publish();
  },
  onTransaction({ transaction }) {
    if (transaction.docChanged) {
      for (const pending of pendingImages.values()) {
        if (pending.bookmark) pending.bookmark = pending.bookmark.map(transaction.mapping);
      }
    }
  },
  onSelectionUpdate: updateToolbar,
  onFocus: () => document.body.classList.add('editor-focused'),
  onBlur: () => document.body.classList.remove('editor-focused'),
  onRequestEdit() { setEditing(true); },
  onCodeThemeChange(mode) { window.setCodeTheme(mode); send('codeTheme', mode); },
  onCopyCode(text, button) { send('copy', text); button.innerHTML = icons.check; button.setAttribute('aria-label', '已复制'); setTimeout(() => { button.innerHTML = icons.copy; button.setAttribute('aria-label', '复制代码'); }, 1500); },
});
editor.view.dom.addEventListener('compositionend', () => { setTimeout(() => { if (composeDirty) { composeDirty = false; publish(); } }, 0); });
editor.view.dom.addEventListener('pointerdown', event => {
  if (event.target.closest('.code-controls')) return;
  if (event.target.closest('a') && (!editing || event.metaKey)) return;
  if (!editing) setEditing(true);
}, true);
editor.view.dom.addEventListener('click', event => {
  const link = event.target.closest('a');
  if (link && (!editing || event.metaKey)) { event.preventDefault(); send('openLink', link.getAttribute('href')); }
});
function value() { return sourceMode ? source.value : editor.getMarkdown(); }
function publish() {
  const text = value();
  richText = text;
  if (nativeText !== text) { nativeText = text; send('change', text); }
  updateTOC(text); updateToolbar();
}
window.setFocusMode=enabled=>{
  document.body.classList.toggle('focus-mode',!!enabled);
  if(enabled) setEditing(false);
};
function reportActiveHeading(){
  outlineScheduled=false;const root=sourceMode?sourcePreview:editor.view.dom;const headings=[...root.querySelectorAll('h1,h2,h3,h4,h5,h6')];if(!headings.length)return;let index=0;for(let i=0;i<headings.length;i++){if(headings[i].getBoundingClientRect().top<=110)index=i;else break;}const line=outlineTokens[index]?.startLine;if(line!==undefined&&line!==lastActiveHeading){lastActiveHeading=line;send('activeHeading',line);}
}
window.addEventListener('scroll',()=>{if(!outlineScheduled){outlineScheduled=true;requestAnimationFrame(reportActiveHeading);}}, {passive:true});
function updateTOC(text) {
  const tokens = markdownBlocks(editor, text);
  outlineTokens=tokens.filter(token=>token.type==='heading');
  requestAnimationFrame(reportActiveHeading);
  send('toc', outlineTokens.map(token => ({ line: token.startLine, title: token.text, level: token.depth })));
}
function setEditing(edit, inform = true) {
  if (editing !== edit) {
    editing = edit;
    editor.setEditable(edit, false); source.readOnly = !edit;
  }
  document.body.classList.toggle('reading', !edit);
  document.body.dataset.mode = sourceMode ? 'source' : edit ? 'editing' : 'reading';
  if (inform) send('editing', edit);
  if (sourceMode) {
    source.hidden = !edit; sourcePreview.hidden = edit; editorElement.hidden = true;
    if (edit) { resizeSource(); requestAnimationFrame(resizeSource); }
    else renderSourcePreview();
  } else { sourcePreview.hidden = true; }
  updateToolbar();
}
function resizeSource() {
  if (source.hidden) return;
  source.style.height = 'auto'; source.style.height = Math.max(420, source.scrollHeight + 2) + 'px';
}
let sourceWidth = 0;
const sourceResize = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(entries => {
  const width = entries[0]?.contentRect.width || 0;
  if (width !== sourceWidth) { sourceWidth = width; requestAnimationFrame(resizeSource); }
});
sourceResize?.observe(document.querySelector('main'));
const toolbarResize = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(() => {
  document.documentElement.style.setProperty('--toolbar-height', document.querySelector('#toolbar').getBoundingClientRect().height + 'px');
});
toolbarResize?.observe(document.querySelector('#toolbar'));
window.addEventListener('resize', resizeSource);
function loadRich(text) {
  loading = true;
  editor.commands.setContent(text, { contentType: 'markdown', emitUpdate: false });
  editor.view.updateState(EditorState.create({ schema: editor.schema, doc: editor.state.doc, plugins: editor.state.plugins }));
  richText = text;
  loading = false;
}
function switchSource(next) {
  if (next === sourceMode) return;
  if (!next && requiresSource(source.value, editor)) { setEditing(false); return; }
  if (next) source.value = nativeText;
  else loadRich(source.value);
  sourceMode = next;
  source.hidden = !next; sourcePreview.hidden = true; editorElement.hidden = next;
  setEditing(editing, false);
  if (next) { resizeSource(); if (editing) source.focus(); }
  else if (editing) editor.commands.focus();
}
source.addEventListener('pointerdown', () => { if (!editing) setEditing(true); });
source.addEventListener('focus',()=>document.body.classList.add('editor-focused'));
source.addEventListener('blur',()=>document.body.classList.remove('editor-focused'));
source.addEventListener('input', event => { resizeSource(); if (!event.isComposing) publish(); });
source.addEventListener('compositionend', publish);
source.addEventListener('paste', event => {
  const item = [...(event.clipboardData?.items || [])].find(item => item.type.startsWith('image/'));
  if (item) { event.preventDefault(); upload(item.getAsFile()); }
});
source.addEventListener('keydown', event => {
  if (event.isComposing) return;
  if (event.key === 'Tab') { event.preventDefault(); replaceSource('  '); }
  if (event.key === 'Escape') { setEditing(false); source.blur(); }
});
function replaceSource(text, wrap = false) {
  const from = source.selectionStart, to = source.selectionEnd;
  source.setRangeText(wrap ? text + source.value.slice(from, to) + text : text, from, to, 'end');
  source.focus(); resizeSource(); publish();
}
function reserveImage() {
  const id = String(++imageID);
  pendingImages.set(id, sourceMode ? { start: source.selectionStart, end: source.selectionEnd, source: true } : { bookmark: editor.state.selection.getBookmark() });
  return id;
}
function upload(file) {
  if (!file) return;
  if (file.size > 30 * 1024 * 1024) { notify('请选择小于 30MB 的图片。'); return; }
  const requestID = reserveImage();
  const reader = new FileReader();
  reader.onload = () => { send('image', { data: reader.result.split(',')[1], ext: ({ 'image/jpeg': 'jpg', 'image/png': 'png', 'image/gif': 'gif', 'image/webp': 'webp', 'image/tiff': 'tiff', 'image/svg+xml': 'svg' })[file.type] || 'png', requestID }); };
  reader.onerror = () => { pendingImages.delete(requestID); notify('图片读取失败，请重试。'); };
  reader.readAsDataURL(file);
}
window.insertImage = (path, requestID) => {
  const pending = pendingImages.get(requestID);
  pendingImages.delete(requestID);
  setEditing(true);
  if (sourceMode) {
    if (pending?.source) source.setSelectionRange(Math.min(pending.start, source.value.length), Math.min(pending.end, source.value.length));
    replaceSource('\n![](' + path.replace(/ /g, '%20') + ')\n');
  } else {
    if (pending?.bookmark) { try { editor.view.dispatch(editor.state.tr.setSelection(pending.bookmark.resolve(editor.state.doc))); } catch {} }
    editor.chain().focus().setImage({ src: path }).run();
    publish();
  }
  notify('图片已保存到 attachments/');
};
window.imageCancelled = requestID => { pendingImages.delete(requestID); };
function updateToolbar() {
  if (!editor) return;
  const toolbar = document.querySelector('#toolbar');
  if (toolbar) {
    const label = document.querySelector('#paragraph-label');
    label.textContent = sourceMode ? 'Markdown' : editor.isActive('heading') ? '标题 ' + editor.getAttributes('heading').level : editor.isActive('codeBlock') ? '代码块' : editor.isActive('blockquote') ? '引用' : editor.isActive('taskList') ? '待办' : editor.isActive('bulletList') || editor.isActive('orderedList') ? '列表' : '正文';
    toolbar.querySelectorAll('[data-command]').forEach(button => {
      const kind = button.dataset.command;
      const active = !sourceMode && ({code:'codeBlock',list:'bulletList',task:'taskList'}[kind] ? editor.isActive({code:'codeBlock',list:'bulletList',task:'taskList'}[kind]) : ['bold','italic'].includes(kind) && editor.isActive(kind));
      button.classList.toggle('active', !!active);
      button.setAttribute('aria-pressed', String(!!active));
      if (kind === 'undo' || kind === 'redo') button.disabled = !sourceMode && !editor.can()[kind]();
    });
  }
  const viewToggle = document.querySelector('#source-view-toggle');
  viewToggle.hidden = !sourceMode;
  viewToggle.textContent = editing ? '预览文档' : '编辑文档';
  viewToggle.classList.toggle('edit-entry', !editing);
  viewToggle.title = editing ? '预览完整文档 · ⌘E' : '以 Markdown 源码编辑，保留原文格式 · ⌘E（也可双击正文）';
  document.querySelector('#table-tools').hidden = sourceMode || !editing || !editor.isActive('table');
}
window.command = kind => {
  if (kind === 'workflow') {
    if (!editing) setEditing(true);
    const content = JSON.stringify({title:'业务工作流',nodes:[{id:'start',title:'发起需求',description:'填写业务请求'},{id:'process',title:'处理任务',description:'执行并返回结果'}],edges:[{from:'start',to:'process'}]}, null, 2);
    editor.chain().focus().insertContent([{type:'codeBlock',attrs:{language:'workflow'},content:[{type:'text',text:content}]},{type:'paragraph'}]).run();
    return;
  }
  if (kind === 'source') { switchSource(!sourceMode); return; }
  if (sourceMode && !editing) { setEditing(true); source.focus(); }
  else if (!editing) setEditing(true);
  if (kind === 'image') { send('pickImage', reserveImage()); return; }
  if (sourceMode) {
    if (kind === 'undo' || kind === 'redo') { source.focus(); document.execCommand(kind); resizeSource(); publish(); return; }
    const inserts = { bold: '**', italic: '*', strike: '~~', code: '\n```\n\n```\n', table: '\n| 列 1 | 列 2 | 列 3 |\n| --- | --- | --- |\n|  |  |  |\n|  |  |  |\n', paragraph: '', h1: '# ', h2: '## ', h3: '### ', heading: '## ', list: '- ', ordered: '1. ', quote: '> ' };
    if (inserts[kind]) replaceSource(inserts[kind], ['bold', 'italic', 'strike'].includes(kind));
    return;
  }
  // Each explicit formatting choice is one undo step, separate from recent typing.
  if (kind !== 'undo' && kind !== 'redo') editor.view.dispatch(closeHistory(editor.state.tr));
  const chain = editor.chain().focus();
  const actions = { paragraph: () => chain.setParagraph(), h1: () => chain.setHeading({level:1}), h2: () => chain.setHeading({level:2}), h3: () => chain.setHeading({level:3}), bold: () => chain.toggleBold(), italic: () => chain.toggleItalic(), strike: () => chain.toggleStrike(), heading: () => chain.toggleHeading({ level: 2 }), list: () => chain.toggleBulletList(), ordered: () => chain.toggleOrderedList(), quote: () => chain.toggleBlockquote(), code: () => chain.toggleCodeBlock(), table: () => chain.insertTable({ rows: 3, cols: 3, withHeaderRow: true }), undo: () => chain.undo(), redo: () => chain.redo(), addRow: () => chain.addRowAfter(), addColumn: () => chain.addColumnAfter(), deleteRow: () => chain.deleteRow(), deleteColumn: () => chain.deleteColumn(), deleteTable: () => chain.deleteTable(), header: () => chain.toggleHeaderRow(), task: () => chain.toggleTaskList(), rule: () => chain.setHorizontalRule() };
  actions[kind]?.().run(); updateToolbar();
};
for (const button of document.querySelectorAll('#toolbar [data-command]')) {
  const kind = button.dataset.command;
  if (icons[kind]) button.insertAdjacentHTML('afterbegin', icons[kind]);
}
function beginSourceEdit() {
  const selected = window.getSelection()?.toString() || '';
  setEditing(true); source.focus();
  const offset = selected ? source.value.indexOf(selected) : -1;
  if (offset >= 0) source.setSelectionRange(offset, offset + selected.length);
}
document.querySelector('#source-view-toggle').onclick = () => { if(editing) setEditing(false); else beginSourceEdit(); };
sourcePreview.addEventListener('dblclick', event => {
  if(event.target.closest('a,button')) return;
  event.preventDefault(); beginSourceEdit();
});
sourcePreview.addEventListener('click', event => { const link = event.target.closest('a'); if(link) { event.preventDefault(); send('openLink', link.getAttribute('href')); } });
// Retain the document selection when clicking insertion and formatting controls.
document.querySelectorAll('[data-command]').forEach(button => {
  button.addEventListener('mousedown', event => event.preventDefault());
  button.addEventListener('click', () => { window.command(button.dataset.command); closeInsertMenu(); });
});
const menu = document.createElement('div');
menu.className = 'popover'; menu.hidden = true;
menu.setAttribute('role', 'menu'); menu.setAttribute('aria-label', '插入内容');
for (const [kind, text] of [['paragraph','正文'],['h1','标题 1'],['h2','标题 2'],['h3','标题 3'],['list','项目列表'],['ordered','有序列表（1、2、3…）'],['task','待办列表'],['table','表格'],['image','图片…'],['quote','引用'],['code','代码块'],['workflow','工作流卡片'],['rule','分割线']]) {
  const button = document.createElement('button'); button.dataset.command = kind; button.setAttribute('role', 'menuitem');
  button.innerHTML = (icons[kind] || icons.heading) + '<span>' + text + '</span>';
  button.addEventListener('mousedown', event => event.preventDefault());
  button.onclick = () => { closeInsertMenu(); window.command(kind); }; menu.append(button);
}
document.body.append(menu);
function positionMenu(target, left, top) {
  target.hidden = false;
  target.style.left = Math.max(8, Math.min(left, innerWidth - 184)) + 'px';
  target.style.top = Math.max(8, Math.min(top, innerHeight - target.offsetHeight - 12)) + 'px';
}
function showInsertMenu(anchor) {
  if (!editing) setEditing(true);
  const rect = anchor?.getBoundingClientRect ? anchor.getBoundingClientRect() : editor.view.coordsAtPos(editor.state.selection.from);
  positionMenu(menu, rect.left, rect.bottom + 6);
  menu.querySelectorAll('[data-command]').forEach(button => {
    const kind = button.dataset.command;
    const active = !sourceMode && (kind === 'paragraph' ? editor.isActive('paragraph') : /^h[123]$/.test(kind) ? editor.isActive('heading',{level:Number(kind[1])}) : kind === 'code' && editor.isActive('codeBlock'));
    button.setAttribute('aria-checked', String(!!active));
  });
}
const paragraphMenu = document.querySelector('#paragraph-menu');
paragraphMenu.addEventListener('mousedown', event => event.preventDefault());
paragraphMenu.addEventListener('click', () => { const open = menu.hidden; closeInsertMenu(); if(open) showInsertMenu(paragraphMenu); });
menu.addEventListener('keydown', event => {
  const buttons = [...menu.querySelectorAll('button')];
  const index = buttons.indexOf(document.activeElement);
  if(event.key === 'ArrowDown' || event.key === 'ArrowUp') { event.preventDefault(); buttons[(index + (event.key === 'ArrowDown' ? 1 : -1) + buttons.length) % buttons.length].focus(); }
  if(event.key === 'Escape') {event.preventDefault(); closeInsertMenu(); editor.commands.focus();}
});
function closeInsertMenu() { menu.hidden = true; }
document.addEventListener('mousedown', event => { if (!menu.contains(event.target) && !paragraphMenu.contains(event.target)) closeInsertMenu(); });
document.addEventListener('keydown', event => { if (event.key === 'Escape') closeInsertMenu(); });
function jump(line) {
  if (sourceMode && editing) {
    const offset = source.value.split('\n').slice(0, line - 1).join('\n').length + (line > 1 ? 1 : 0);
    source.focus(); source.setSelectionRange(offset, offset);
    const lineHeight = parseFloat(getComputedStyle(source).lineHeight) || 27;
    window.scrollTo({ top: source.offsetTop + (line - 1) * lineHeight - innerHeight / 3, behavior: 'smooth' }); return;
  }
  const tokens = markdownBlocks(editor, nativeText);
  let index = tokens.findLastIndex(token => token.startLine <= line);
  // Safari 16 does not require findLastIndex: it is supported by the bundled WebKit on macOS 13.
  index = Math.max(0, index);
  const blocks = [...(sourceMode && !editing ? sourcePreview : editor.view.dom).children];
  const node = blocks[Math.min(index, blocks.length - 1)];
  if (node) { node.scrollIntoView({ block: 'center', behavior: 'smooth' }); node.classList.add('search-hit'); setTimeout(() => node.classList.remove('search-hit'), 1600); }
}
window.configure = (text, edit, line) => {
  let preferPreview = false;
  if (text !== null && (!initialized || text !== nativeText)) {
    initialized = true;
    nativeText = text;
    if (requiresSource(text, editor)) {
      sourceMode = true; source.value = text; preferPreview = true;
      notify('当前为阅读预览；点击“编辑文档”或双击正文可编辑 Markdown 源码。');
    } else {
      if (sourceMode) { source.value = text; resizeSource(); }
      else loadRich(text);
    }
    updateTOC(text);
  }
  setEditing(preferPreview ? false : edit, false);
  if (preferPreview && edit) send('editing', false);
  if (line) requestAnimationFrame(() => jump(line));
};
const interactions = mountInteractions(editor, { command: kind => window.command(kind), requestEdit: () => setEditing(true), showInsert: showInsertMenu, isSource: () => sourceMode });
const boundaries = mountBlockBoundaries(editor, { requestEdit: () => setEditing(true), isSource: () => sourceMode });
editor.on('destroy', () => { sourceResize?.disconnect(); toolbarResize?.disconnect(); window.removeEventListener('resize', resizeSource); interactions.destroy(); boundaries.destroy(); });
// Used by local integration tests, never sends content to a remote service.
window.marknote = { editor, get activeHeading() { return lastActiveHeading; }, moveBlock: interactions.moveBlock, getMarkdown: () => value(), get sourceMode() { return sourceMode; }, switchSource };
setEditing(false, false);
send('ready', true);
