import { TextSelection } from '@tiptap/pm/state';
import { icons } from './icons.js';

export function moveBlock(editor, fromIndex, toIndex) {
  const nodes = [];
  editor.state.doc.forEach((node, pos) => nodes.push({ node, pos }));
  if (!nodes[fromIndex] || toIndex < 0 || toIndex > nodes.length || fromIndex === toIndex || fromIndex + 1 === toIndex) return false;
  const from = nodes[fromIndex]; const target = nodes[toIndex]?.pos ?? editor.state.doc.content.size;
  const tr = editor.state.tr.delete(from.pos, from.pos + from.node.nodeSize);
  const insertion = tr.mapping.map(target, -1);
  tr.insert(insertion, from.node);
  tr.setSelection(TextSelection.near(tr.doc.resolve(Math.min(insertion + 1, tr.doc.content.size))));
  editor.view.dispatch(tr.scrollIntoView()); return true;
}
export function mountInteractions(editor, { command, requestEdit, showInsert, isSource }) {
  const bubble = document.createElement('div'); bubble.id = 'selection-bubble'; bubble.hidden = true; bubble.setAttribute('role', 'toolbar'); bubble.setAttribute('aria-label', '选中文字格式');
  const format = document.createElement('div'); format.className = 'bubble-buttons';
  for (const [kind, label] of [['bold','加粗'],['italic','斜体'],['heading','标题'],['list','列表'],['quote','引用'],['link','链接']]) {
    const button = document.createElement('button'); button.innerHTML = icons[kind]; button.title = label; button.setAttribute('aria-label', label); button.dataset.bubbleCommand = kind;
    button.onmousedown = event => event.preventDefault();
    button.onclick = () => { if (kind === 'link') showLink(); else { command(kind); update(); } };
    format.append(button);
  }
  const form = document.createElement('form'); form.hidden = true; form.className = 'bubble-link';
  const input = document.createElement('input'); input.type = 'text'; input.placeholder = '粘贴链接地址'; input.setAttribute('aria-label', '链接地址');
  const apply = document.createElement('button'); apply.type = 'submit'; apply.innerHTML = icons.check; apply.setAttribute('aria-label', '应用链接'); form.append(input, apply);
  let linkSelection = null;
  function showLink() { linkSelection = editor.state.selection.getBookmark(); form.hidden = false; input.value = editor.getAttributes('link').href || ''; input.focus(); }
  form.onsubmit = event => {
    event.preventDefault(); const href = input.value.trim();
    if (/^(?:javascript|data|vbscript):/i.test(href)) { input.setCustomValidity('请输入有效链接'); input.reportValidity(); return; }
    input.setCustomValidity('');
    if (linkSelection) editor.view.dispatch(editor.state.tr.setSelection(linkSelection.resolve(editor.state.doc)));
    if (href) editor.chain().focus().setLink({ href }).run(); else editor.chain().focus().unsetLink().run();
    form.hidden = true; linkSelection = null; update();
  };
  bubble.append(format, form); document.body.append(bubble);
  const caret = document.createElement('div'); caret.id = 'writing-caret'; caret.hidden = true; caret.setAttribute('aria-hidden', 'true'); document.body.append(caret);
  const rail = document.createElement('div'); rail.id = 'block-rail'; rail.hidden = true;
  const plus = document.createElement('button'); plus.innerHTML = icons.plus; plus.title = '设置此段格式或插入内容'; plus.setAttribute('aria-label', '设置此段格式或插入内容');
  const grip = document.createElement('button'); grip.innerHTML = icons.drag; grip.title = '拖动段落'; grip.setAttribute('aria-label', '拖动段落'); grip.draggable = true;
  rail.append(plus, grip); document.body.append(rail);
  const indicator = document.createElement('div'); indicator.id = 'block-drop-indicator'; indicator.hidden = true; document.body.append(indicator);
  let hovered = null, drag = null, dropIndex = null;
  function topNodes() { const nodes = []; editor.state.doc.forEach((node, pos, index) => nodes.push({ node, pos, index, dom: editor.view.nodeDOM(pos) })); return nodes; }
  function hover(event) {
    if (drag || rail.contains(event.target)) return;
    if (isSource() || !editor.isEditable || event.buttons) { rail.hidden = true; return; }
    let dom = event.target.nodeType === 1 ? event.target : event.target.parentElement;
    while (dom && dom.parentElement !== editor.view.dom) dom = dom.parentElement;
    let block = null;
    if (dom) {
      const $pos = editor.state.doc.resolve(editor.view.posAtDOM(dom, 0));
      const index = $pos.index(0);
      if (index < editor.state.doc.childCount) block = { node: editor.state.doc.child(index), pos: $pos.depth ? $pos.before(1) : $pos.pos, index, dom };
    }
    if (!block) {
      // Keep the controls reachable while crossing the empty gutter to them.
      const rect = hovered?.dom.getBoundingClientRect();
      const top = parseFloat(rail.style.top);
      if (rect && !rail.hidden && event.clientX >= rect.left - 72 && event.clientX <= rect.left && event.clientY >= top && event.clientY <= top + 28) return;
      rail.hidden = true; return;
    }
    hovered = block;
    const rect = block.dom.getBoundingClientRect();
    // Never clamp a two-button rail into the text when the viewport gets narrow.
    // CSS reserves a gutter; if a block still has too little space, hide the rail.
    const compact = rect.left < 80;
    rail.classList.toggle('compact', compact);
    const width = compact ? 40 : 52, gap = compact ? 8 : 20, left = rect.left - width - gap;
    if (left < 8 || rect.top < 0) { rail.hidden = true; return; }
    rail.style.left = left + 'px';
    const lineHeight = parseFloat(getComputedStyle(block.dom).lineHeight) || 28;
    const header = block.dom.querySelector('.code-controls');
    const center = header ? (header.getBoundingClientRect().top + header.getBoundingClientRect().bottom) / 2 : rect.top + lineHeight / 2;
    rail.style.top = (center - 14) + 'px';
    rail.hidden = false;
  }
  plus.onmousedown = event => event.preventDefault();
  plus.onclick = () => {
    if (!hovered) return;
    requestEdit();
    // Choose the hovered block itself, rather than inserting an unexpected blank below it.
    const pos = Math.min(hovered.pos + 1, editor.state.doc.content.size);
    editor.view.dispatch(editor.state.tr.setSelection(TextSelection.near(editor.state.doc.resolve(pos))));
    showInsert(plus);
  };
  grip.ondragstart = event => {
    if (!hovered || !event.dataTransfer) { event.preventDefault(); return; }
    drag = { pos: hovered.pos, index: hovered.index, node: hovered.node, blocks: topNodes() };
    event.dataTransfer.setData('application/x-marknote-block', String(hovered.index)); event.dataTransfer.effectAllowed = 'move';
    event.dataTransfer.setData('text/plain', hovered.node.textContent);
    hovered.dom.classList.add('dragging-block'); bubble.hidden = true;
  };
  function dragOver(event) {
    if (!drag) return;
    event.preventDefault(); event.stopPropagation();
    const blocks = drag.blocks;
    let low = 0, high = blocks.length;
    while (low < high) {
      const middle = (low + high) >>> 1;
      const rect = blocks[middle].dom.getBoundingClientRect();
      if (event.clientY < rect.top + rect.height / 2) high = middle; else low = middle + 1;
    }
    dropIndex = low;
    const target = blocks[Math.min(dropIndex, blocks.length - 1)]?.dom.getBoundingClientRect();
    if (!target) return;
    indicator.hidden = false; indicator.style.left = target.left + 'px'; indicator.style.width = target.width + 'px'; indicator.style.top = (dropIndex === blocks.length ? target.bottom : target.top) + 'px';
  }
  function endDrag() { editor.view.dom.querySelectorAll('.dragging-block').forEach(el => el.classList.remove('dragging-block')); drag = null; dropIndex = null; indicator.hidden = true; }
  function drop(event) {
    if (!drag) return;
    event.preventDefault(); event.stopPropagation();
    const blocks = topNodes(); const fromIndex = blocks.findIndex(block => block.pos === drag.pos && block.node.eq(drag.node));
    if (fromIndex >= 0 && dropIndex !== null) moveBlock(editor, fromIndex, dropIndex);
    endDrag();
  }
  // A document edit during dragging changes the source node: abort rather than move stale data.
  const transaction = ({ transaction }) => { if (drag && transaction.docChanged) endDrag(); update(); };
  function update() {
    const showCaret = !isSource() && editor.isEditable && editor.view.hasFocus() && !editor.view.composing && editor.state.selection.empty;
    let caretVisible = false;
    if (showCaret) {
      const rect = editor.view.coordsAtPos(editor.state.selection.from);
      const height = rect.bottom - rect.top;
      if (height > 0) { caretVisible = true; caret.style.left = rect.left + 'px'; caret.style.top = rect.top + 'px'; caret.style.height = height + 'px'; }
    }
    caret.hidden = !caretVisible; document.body.classList.toggle('custom-caret', caretVisible);
    if (isSource() || !editor.isEditable || editor.view.composing || editor.state.selection.empty || editor.isActive('codeBlock') || editor.state.selection.node || drag) { if (form.hidden || !form.contains(document.activeElement)) bubble.hidden = true; return; }
    const { from, to } = editor.state.selection;
    if (!editor.state.doc.textBetween(from, to).trim()) { bubble.hidden = true; return; }
    bubble.hidden = false;
    const start = editor.view.coordsAtPos(from), end = editor.view.coordsAtPos(to);
    bubble.style.left = Math.max(8, Math.min((start.left + end.right) / 2 - bubble.offsetWidth / 2, innerWidth - bubble.offsetWidth - 8)) + 'px';
    bubble.style.top = Math.max(8, Math.min(start.top, end.top) - bubble.offsetHeight - 9) + 'px';
    format.querySelectorAll('[data-bubble-command]').forEach(button => button.classList.toggle('active', editor.isActive(button.dataset.bubbleCommand)));
  }
  function outside(event) { if (!bubble.contains(event.target) && !editor.view.dom.contains(event.target)) { bubble.hidden = true; form.hidden = true; } }
  function scroll() { rail.hidden = true; indicator.hidden = true; update(); }
  function leave() { if (!drag) rail.hidden = true; }
  function escape(event) { rail.hidden = true; if (event.key === 'Escape') { bubble.hidden = true; form.hidden = true; endDrag(); } }
  function focusChange() { queueMicrotask(() => { if (!editor.isDestroyed) update(); }); }
  function compositionStart() { caret.hidden = true; document.body.classList.remove('custom-caret'); bubble.hidden = true; }
  editor.view.dom.addEventListener('compositionstart', compositionStart); editor.view.dom.addEventListener('compositionend', focusChange);
  editor.on('focus', focusChange); editor.on('blur', focusChange);
  editor.on('selectionUpdate', update); editor.on('transaction', transaction);
  document.addEventListener('mouseleave', leave);
  document.addEventListener('mousemove', hover); document.addEventListener('mousedown', outside);
  document.addEventListener('dragover', dragOver, true); document.addEventListener('drop', drop, true); document.addEventListener('dragend', endDrag);
  document.addEventListener('keydown', escape); window.addEventListener('scroll', scroll, true);
  return { update, moveBlock: (from, to) => moveBlock(editor, from, to), destroy() { editor.view.dom.removeEventListener('compositionstart', compositionStart); editor.view.dom.removeEventListener('compositionend', focusChange); editor.off('focus', focusChange); editor.off('blur', focusChange); caret.remove(); document.body.classList.remove('custom-caret'); editor.off('selectionUpdate', update); editor.off('transaction', transaction); document.removeEventListener('mouseleave', leave); document.removeEventListener('mousemove', hover); document.removeEventListener('mousedown', outside); document.removeEventListener('dragover', dragOver, true); document.removeEventListener('drop', drop, true); document.removeEventListener('dragend', endDrag); document.removeEventListener('keydown', escape); window.removeEventListener('scroll', scroll, true); bubble.remove(); rail.remove(); indicator.remove(); } };
}
