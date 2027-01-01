import { TextSelection } from '@tiptap/pm/state';

function blocks(editor) {
  const result = [];
  editor.state.doc.forEach((node, pos) => result.push({ node, pos, dom: editor.view.nodeDOM(pos) }));
  return result;
}
export function enterParagraphAtBoundary(editor, index) {
  const nodes = blocks(editor);
  if (index < 0 || index > nodes.length) return false;
  const before = nodes[index - 1], after = nodes[index];
  let tr = editor.state.tr;
  let cursor;
  if (before?.node.type.name === 'paragraph') cursor = before.pos + before.node.nodeSize - 1;
  else if (after?.node.type.name === 'paragraph') cursor = after.pos + 1;
  else {
    const pos = after?.pos ?? editor.state.doc.content.size;
    tr.insert(pos, editor.schema.nodes.paragraph.create()); cursor = pos + 1;
  }
  tr.setSelection(TextSelection.create(tr.doc, cursor)).setStoredMarks([]);
  editor.view.dispatch(tr.scrollIntoView()); editor.view.focus();
  return true;
}
// Handle the document edge explicitly: a native contenteditable caret cannot
// travel into a paragraph that does not exist before the leading code node.
export function leaveCodeAtBoundary(editor, event) {
  if (event.isComposing || editor.view.composing || event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return false;
  const { empty, $from } = editor.state.selection;
  if (!empty || $from.depth !== 1 || $from.parent.type.name !== 'codeBlock') return false;
  const offset = $from.parentOffset, text = $from.parent.textContent;
  let before = false, after = false;
  if ((event.key === 'ArrowLeft' || event.key === 'Backspace') && offset === 0) before = true;
  if (event.key === 'ArrowUp' && !text.slice(0, offset).includes('\n')) {
    const first = editor.view.coordsAtPos($from.start()), current = editor.view.coordsAtPos($from.pos);
    before = Math.abs(first.top - current.top) < 2;
  }
  if (event.key === 'ArrowDown' && !text.slice(offset).includes('\n')) {
    const last = editor.view.coordsAtPos($from.end()), current = editor.view.coordsAtPos($from.pos);
    after = Math.abs(last.top - current.top) < 2;
  }
  if (!before && !after) return false;
  event.preventDefault();
  return enterParagraphAtBoundary(editor, $from.index(0) + (after ? 1 : 0));
}
export function mountBlockBoundaries(editor, { requestEdit, isSource }) {
  const container = document.querySelector('#editor');
  const main = document.querySelector('main');
  function mouseDown(event) {
    if (event.button !== 0 || event.shiftKey || event.metaKey || event.ctrlKey || event.altKey || editor.view.composing || isSource()) return;
    // Intercept only blank canvas, never text, code, controls, or drag handles.
    if (![editor.view.dom, container, main, document.body].includes(event.target)) return;
    const bounds = container.getBoundingClientRect();
    const toolbarBottom = document.querySelector('#toolbar')?.getBoundingClientRect().bottom || 0;
    if (event.clientX < bounds.left || event.clientX > bounds.right || event.clientY < Math.max(toolbarBottom, bounds.top - 24) || event.clientY > bounds.bottom + 24) return;
    const nodes = blocks(editor);
    if (!nodes.length) return;
    const rectangles = nodes.map(block => block.dom.getBoundingClientRect());
    // Let ProseMirror place the caret when the click is on an existing line.
    if (rectangles.some(rect => event.clientY >= rect.top && event.clientY < rect.bottom)) return;
    let index = rectangles.findIndex(rect => event.clientY < rect.top);
    if (index < 0) index = nodes.length;
    event.preventDefault(); event.stopPropagation();
    requestEdit(); enterParagraphAtBoundary(editor, index);
  }
  document.addEventListener('mousedown', mouseDown, true);
  return { destroy() { document.removeEventListener('mousedown', mouseDown, true); } };
}
