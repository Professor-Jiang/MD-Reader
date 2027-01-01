import { Extension } from '@tiptap/core';
import { Plugin, PluginKey } from '@tiptap/pm/state';
import { Decoration, DecorationSet } from '@tiptap/pm/view';

const key = new PluginKey('activeLineSyntax');
function marker(text, prefix = false) {
  const span = document.createElement('span'); span.className = 'syntax-marker' + (prefix ? ' syntax-prefix' : ''); span.textContent = text;
  span.contentEditable = 'false'; span.setAttribute('aria-hidden', 'true'); return span;
}
// Decorations expose Markdown punctuation on the caret's logical line without
// replacing the editable DOM, selection, document text or composition buffer.
export const LiveSyntax = Extension.create({
  name: 'liveSyntax',
  addProseMirrorPlugins() {
    const editor = this.editor;
    return [new Plugin({
      key,
      props: {
        decorations(state) {
          if (!editor.isEditable || !editor.view.hasFocus() || editor.view.composing || !state.selection.empty) return DecorationSet.empty;
          const { $from } = state.selection;
          const parent = $from.parent;
          if (!parent.isTextblock || parent.type.name === 'codeBlock') return DecorationSet.empty;
          const start = $from.start();
          let lineStart = start, lineEnd = start + parent.content.size;
          parent.forEach((node, offset) => { if (node.type.name === 'hardBreak') { if (start + offset < $from.pos) lineStart = start + offset + 1; else lineEnd = Math.min(lineEnd, start + offset); } });
          const widgets = [];
          const add = (pos, text, side, prefix = false) => widgets.push(Decoration.widget(pos, () => marker(text, prefix), { side, key: `${pos}:${text}:${side}`, ignoreSelection: true }));
          let prefix = parent.type.name === 'heading' ? '#'.repeat(parent.attrs.level) + ' ' : '';
          for (let depth = 1; depth < $from.depth; depth++) {
            const ancestor = $from.node(depth);
            if (ancestor.type.name === 'blockquote') prefix = '> ' + prefix;
            if (ancestor.type.name === 'listItem' && $from.index(depth) === 0) {
              const list = $from.node(depth - 1); prefix = (list.type.name === 'orderedList' ? String((list.attrs.start || 1) + $from.index(depth - 1)) + '. ' : '- ') + prefix;
            }
            if (ancestor.type.name === 'taskItem' && $from.index(depth) === 0) prefix = (ancestor.attrs.checked ? '- [x] ' : '- [ ] ') + prefix;
          }
          if (prefix && lineStart === start) add(start, prefix, -10, parent.type.name === 'heading');
          const runs = [];
          parent.forEach((node, offset) => {
            if (!node.isText) return;
            const from = Math.max(start + offset, lineStart), to = Math.min(start + offset + node.nodeSize, lineEnd);
            if (from >= to) return;
            for (const mark of node.marks) {
              const open = { bold: '**', italic: '*', strike: '~~', code: '`', link: '[' }[mark.type.name];
              if (!open) continue;
              const close = mark.type.name === 'link' ? `](${mark.attrs.href})` : open;
              const existing = runs.find(run => run.type === mark.type.name && run.close === close && run.to === from);
              if (existing) existing.to = to; else runs.push({ type: mark.type.name, open, close, from, to });
            }
          });
          runs.forEach((run, index) => { add(run.from, run.open, -5 + index); add(run.to, run.close, 5 - index); });
          return DecorationSet.create(state.doc, widgets);
        },
        handleDOMEvents: {
          focus(view) { queueMicrotask(() => { if (!view.isDestroyed) view.dispatch(view.state.tr.setMeta(key, true)); }); return false; },
          blur(view) { queueMicrotask(() => { if (!view.isDestroyed) view.dispatch(view.state.tr.setMeta(key, false)); }); return false; },
          compositionend(view) { setTimeout(() => { if (!view.isDestroyed) view.dispatch(view.state.tr.setMeta(key, true)); }, 0); return false; },
        },
      },
    })];
  },
});
