import { enterParagraphAtBoundary } from './block-boundaries.js';
import { htmlCompatibility } from './html-compat.js';
import { LiveSyntax } from './live-syntax.js';
import { icons } from './icons.js';
import TaskList from '@tiptap/extension-task-list';
import TaskItem from '@tiptap/extension-task-item';
import { Editor, wrappingInputRule } from '@tiptap/core';
import StarterKit from '@tiptap/starter-kit';
import { Markdown } from '@tiptap/markdown';
import { TableKit } from '@tiptap/extension-table';
import Image from '@tiptap/extension-image';
import CodeBlockLowlight from '@tiptap/extension-code-block-lowlight';
import Placeholder from '@tiptap/extension-placeholder';
import { all, createLowlight } from 'lowlight';

// Limit automatic language detection to offered languages. Scanning every
// highlight.js grammar on each keystroke makes untagged code needlessly slow.
const languageNames = ['plaintext', 'javascript', 'typescript', 'python', 'swift', 'java', 'json', 'bash', 'sql', 'xml', 'css', 'go', 'rust', 'markdown'];
const lowlight = createLowlight(Object.fromEntries(languageNames.map(name => [name, all[name]])));
export const languages = [['plaintext','纯文本'],['javascript','JavaScript'],['typescript','TypeScript'],['python','Python'],['swift','Swift'],['java','Java'],['json','JSON'],['bash','Shell'],['sql','SQL'],['html','HTML'],['css','CSS'],['go','Go'],['rust','Rust'],['markdown','Markdown']];
const QuickTaskItem = TaskItem.extend({
  addInputRules() {
    return [...(this.parent?.() || []), wrappingInputRule({ find: /^\[\]$/, type: this.type, getAttributes: () => ({ checked: false }) })];
  },
});
let codeViewID = 0;
const CodeBlock = CodeBlockLowlight.extend({
  addNodeView() {
    return ({ node, editor, getPos }) => {
      let current = node;
      const dom = document.createElement('div'); dom.className = 'code-block';
      const controls = document.createElement('div'); controls.className = 'code-controls'; controls.contentEditable = 'false';
      const language = document.createElement('button'); language.className = 'code-language'; language.type = 'button';
      language.setAttribute('aria-label', '编辑代码语言'); language.title = '编辑语言，也可输入 ```java 后回车创建代码块';
      const updateLabel = () => { language.textContent = languages.find(([key]) => key === current.attrs.language)?.[1] || current.attrs.language || '自动检测'; language.dataset.language = current.attrs.language || ''; };
      updateLabel();
      const languageInput = document.createElement('input'); languageInput.className = 'code-language-input'; languageInput.type = 'text'; languageInput.hidden = true;
      languageInput.setAttribute('aria-label', '代码语言'); languageInput.placeholder = '例如 java'; languageInput.spellcheck = false;
      let editingLanguage = false;
      function finishLanguage(save) {
        if (!editingLanguage) return;
        editingLanguage = false;
        if (save) {
          const value = languageInput.value.trim().toLowerCase().replace(/[^a-z0-9_+.#-]/g, '');
          const pos = getPos();
          if (typeof pos === 'number' && value !== (current.attrs.language || '')) editor.view.dispatch(editor.state.tr.setNodeMarkup(pos, undefined, { ...current.attrs, language: value || null }));
        }
        languageInput.hidden = true; language.hidden = false;
      }
      language.onmousedown = event => event.preventDefault();
      language.onclick = () => {
        editor.options.onRequestEdit?.(); editingLanguage = true;
        languageInput.value = current.attrs.language || ''; language.hidden = true; languageInput.hidden = false;
        languageInput.focus(); languageInput.select();
      };
      languageInput.onkeydown = event => {
        if (event.isComposing) return;
        if (event.key === 'Enter' || event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); finishLanguage(event.key === 'Enter'); }
      };
      languageInput.onblur = () => finishLanguage(true);
      const copy = document.createElement('button'); copy.className = 'code-copy'; copy.innerHTML = icons.copy; copy.type = 'button'; copy.title = '复制代码'; copy.setAttribute('aria-label', '复制代码');
      copy.onmousedown = event => event.preventDefault();
      copy.onclick = () => editor.options.onCopyCode?.(current.textContent, copy);
      const theme = document.createElement('button'); theme.type = 'button'; theme.className = 'code-theme';
      function isDark() { const mode = document.body.dataset.codeTheme || 'system'; return mode === 'dark' || mode === 'system' && window.matchMedia?.('(prefers-color-scheme: dark)').matches; }
      function updateTheme() {
        const dark = !!isDark(); theme.innerHTML = dark ? icons.sun : icons.moon;
        theme.title = dark ? '切换代码块为浅色背景' : '切换代码块为深色背景'; theme.setAttribute('aria-label', theme.title); theme.setAttribute('aria-pressed', String(dark));
      }
      theme.onmousedown = event => event.preventDefault();
      theme.onclick = () => editor.options.onCodeThemeChange?.(isDark() ? 'light' : 'dark');
      document.addEventListener('code-theme-change', updateTheme); updateTheme();
      const left = document.createElement('div'); left.className = 'code-title';
      const insertBefore = document.createElement('button'); insertBefore.type = 'button'; insertBefore.className = 'code-insert-before';
      insertBefore.textContent = '上方插入正文'; insertBefore.title = '在代码块上方写文字（首行按 ↑ 也可退出）'; insertBefore.setAttribute('aria-label', '在代码块上方插入正文');
      insertBefore.onmousedown = event => event.preventDefault();
      insertBefore.onclick = () => {
        editor.options.onRequestEdit?.();
        const pos = getPos();
        if (typeof pos === 'number') enterParagraphAtBoundary(editor, editor.state.doc.resolve(pos).index(0));
      };
      const right = document.createElement('div'); right.className = 'code-actions'; right.append(insertBefore, theme, copy);
      controls.append(left, right);
      const pre = document.createElement('pre'); const contentDOM = document.createElement('code'); pre.append(contentDOM); dom.append(controls, pre);
      pre.id = 'code-content-' + (++codeViewID);
      let collapsed = false;
      const fold = document.createElement('button'); fold.type = 'button'; fold.className = 'code-collapse';
      fold.setAttribute('aria-controls', pre.id);
      const summary = document.createElement('span'); summary.className = 'code-fold-summary';
      function updateFold() {
        pre.hidden = collapsed; dom.classList.toggle('is-collapsed', collapsed);
        fold.innerHTML = collapsed ? icons.chevronRight : icons.chevronDown;
        fold.setAttribute('aria-expanded', String(!collapsed));
        fold.title = collapsed ? '展开代码' : '折叠代码'; fold.setAttribute('aria-label', fold.title);
        summary.hidden = !collapsed; summary.textContent = current.textContent.split('\n').length + ' 行';
      }
      fold.onmousedown = event => event.preventDefault();
      fold.onclick = () => {
        collapsed = !collapsed;
        // Keep keyboard focus out of hidden content, without modifying the note.
        if (collapsed) fold.focus();
        updateFold();
      };
      function revealSelection() {
        if (!collapsed || !editor.view.hasFocus()) return;
        const pos = getPos(), {from,to} = editor.state.selection;
        if (typeof pos === 'number' && from < pos + current.nodeSize && to > pos) { collapsed = false; updateFold(); }
      }
      left.append(fold, language, languageInput, summary); updateFold();
      editor.on('selectionUpdate', revealSelection); editor.on('focus', revealSelection);
      return { dom, contentDOM, destroy() { document.removeEventListener('code-theme-change', updateTheme); editor.off('selectionUpdate', revealSelection); editor.off('focus', revealSelection); }, update(updated) { if (updated.type !== current.type) return false; current = updated; updateLabel(); updateFold(); return true; }, stopEvent(event) { return controls.contains(event.target); }, ignoreMutation(mutation) { return mutation.type !== 'selection' && (controls.contains(mutation.target) || mutation.type === 'attributes' && (mutation.target === pre || mutation.target === dom)); } };
    };
  },
});
export function createEditor(options = {}) {
  const extensions = [];
  extensions.push(...htmlCompatibility(() => extensions), LiveSyntax, TaskList, QuickTaskItem.configure({ nested: true, HTMLAttributes: { 'data-type': 'taskItem' } }), StarterKit.configure({ codeBlock: false, link: { openOnClick: false, autolink: true } }), Markdown.configure({ markedOptions: { gfm: true }, indentation: { style: 'space', size: 2 } }), TableKit.configure({ table: { resizable: true, allowTableNodeSelection: true } }), Image.configure({ allowBase64: false }), CodeBlock.configure({ lowlight, defaultLanguage: null }), Placeholder.configure({ placeholder: '写下你的想法…' }));
  return new Editor({
    extensions,
    content: '', contentType: 'markdown', injectCSS: false,
    ...options,
  });
}
export function requiresSource(markdown, editor) {
  // Preserve syntax outside the document schema instead of dropping it on the next edit.
  const tokens = editor.markdown.instance.lexer(markdown);
  const hasHTML = value => Array.isArray(value) ? value.some(hasHTML) : value && typeof value === 'object' ? value.type === 'html' || Object.values(value).some(child => child && typeof child === 'object' && hasHTML(child)) : false;
  return (!editor.schema.marks.htmlStyle && hasHTML(tokens)) || (!editor.schema.nodes.preservedMarkdown && (/^---\s*\n/.test(markdown) || tokens.some(token => token.type !== 'code' && (/^\[\^[^\]]+\]:/m.test(token.raw) || /^\s*\$\$/m.test(token.raw)))));
}
export function markdownBlocks(editor, markdown) {
  const tokens = editor.markdown.instance.lexer(markdown);
  let line = 1;
  return tokens.filter(token => {
    token.startLine = line;
    line += (token.raw.match(/\n/g) || []).length;
    return token.type !== 'space';
  });
}
