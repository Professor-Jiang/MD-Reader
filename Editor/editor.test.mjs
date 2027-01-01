import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { JSDOM } from 'jsdom';
const html = await readFile('../Sources/MarkNote/Resources/editor.html', 'utf8');
const script = html.split('<script>')[1].split('</script>')[0];
const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
async function open(markdown = '', edit = true) {
  const messages = [];
  const dom = new JSDOM(html.replace(/<script>[\s\S]*?<\/script>/, ''), { url: 'https://local.test/folder/', pretendToBeVisual: true, runScripts: 'outside-only' });
  const w = dom.window;
  w.webkit = { messageHandlers: { bridge: { postMessage(message) { messages.push(message); } } } };
  w.HTMLElement.prototype.scrollIntoView = () => {};
  w.scrollTo = () => {};
  w.Range.prototype.getClientRects = () => [];
  w.Range.prototype.getBoundingClientRect = () => ({ left: 0, right: 0, top: 0, bottom: 0, width: 0, height: 0 });
  w.eval(script);
  await pause(5);
  w.configure(markdown, edit, 0);
  return { w, editor: w.marknote.editor, messages, close: () => { w.marknote.editor.destroy(); w.close(); } };
}
test('loads headings, fenced code, editable table and relative image without modifying source', async () => {
  const text = '# 标题\n\n```swift\nlet value = 42\n```\n\n| 名称 | 状态 |\n| --- | --- |\n| 笔记 | 完成 |\n\n![图片](../attachments/test.png)';
  const app = await open(text);
  try {
    assert.equal(app.w.document.querySelector('h1').textContent, '标题');
    assert.equal(app.w.document.querySelector('pre code').textContent, 'let value = 42');
    assert.equal(app.w.document.querySelector('.code-language').dataset.language, 'swift');
    assert.equal(app.w.document.querySelectorAll('table td').length, 2);
    assert.equal(app.w.document.querySelector('img').getAttribute('src'), '../attachments/test.png');
    assert.equal(app.messages.filter(m => m.type === 'change').length, 0);
    assert.ok(app.messages.some(m => m.type === 'toc' && m.value[0]?.title === '标题'));
  } finally { app.close(); }
});
test('continuous editing keeps DOM and selection across native saves; undo and redo work', async () => {
  const app = await open('hello');
  try {
    const element = app.editor.view.dom;
    app.editor.commands.setTextSelection(6);
    app.editor.commands.insertContent(' world');
    const selection = app.editor.state.selection.from;
    for (let i = 0; i < 20; i++) app.w.configure(null, true, 0);
    assert.equal(app.editor.view.dom, element);
    assert.equal(app.editor.state.selection.from, selection);
    assert.equal(app.editor.getText(), 'hello world');
    app.editor.commands.undo();
    assert.equal(app.editor.getText(), 'hello');
    app.editor.commands.redo();
    assert.equal(app.editor.getText(), 'hello world');
  } finally { app.close(); }
});
test('table toolbar inserts table, adds row and column, edits cells and serializes Markdown', async () => {
  const app = await open('');
  try {
    app.w.document.querySelector('[data-command="table"]').click();
    assert.equal(app.w.document.querySelectorAll('table tr').length, 3);
    assert.equal(app.w.document.querySelectorAll('table th').length, 3);
    app.w.command('addRow'); app.w.command('addColumn');
    assert.equal(app.w.document.querySelectorAll('table tr').length, 4);
    assert.equal(app.w.document.querySelector('table tr').children.length, 4);
    app.editor.commands.insertContent('可编辑单元格');
    const markdown = app.w.marknote.getMarkdown();
    assert.ok(markdown.includes('可编辑单元格'));
    assert.ok(markdown.includes('|'));
    assert.equal(app.w.document.querySelector('#table-tools').hidden, false);
    app.w.command('deleteTable');
    assert.equal(app.w.document.querySelector('table'), null);
  } finally { app.close(); }
});
test('code toolbar and language selection round-trip as fenced code with highlighted tokens', async () => {
  const app = await open('');
  try {
    app.w.command('code'); app.editor.commands.insertContent('const answer = 42');
    app.w.document.querySelector('.code-language').click();
    const language = app.w.document.querySelector('.code-language-input'); language.value = 'javascript'; language.dispatchEvent(new app.w.KeyboardEvent('keydown', {key:'Enter',bubbles:true,cancelable:true}));
    assert.match(app.w.marknote.getMarkdown(), /```javascript\nconst answer = 42/);
    assert.ok(app.w.document.querySelector('.hljs-keyword'));
    app.w.document.querySelector('.code-copy').click();
    assert.ok(app.messages.some(m => m.type === 'copy' && m.value === 'const answer = 42'));
  } finally { app.close(); }
});
test('image picker restores selection and stores only relative Markdown paths', async () => {
  const app = await open('before after');
  try {
    app.editor.commands.setTextSelection(8);
    app.w.command('image');
    const request = app.messages.findLast(m => m.type === 'pickImage');
    assert.ok(request);
    app.w.insertImage('../attachments/image.png', request.value);
    assert.equal(app.w.document.querySelector('img').getAttribute('src'), '../attachments/image.png');
    assert.match(app.w.marknote.getMarkdown(), /!\[\]\(\.\.\/attachments\/image\.png\)/);
  } finally { app.close(); }
});
test('Chinese composition does not publish intermediate text', async () => {
  const app = await open('');
  try {
    app.editor.view.dom.dispatchEvent(new app.w.CompositionEvent('compositionstart', { bubbles: true }));
    app.editor.commands.insertContent('你好');
    assert.equal(app.messages.filter(m => m.type === 'change').length, 0);
    app.editor.view.dom.dispatchEvent(new app.w.CompositionEvent('compositionend', { bubbles: true, data: '你好' }));
    await pause(50);
    assert.equal(app.messages.filter(m => m.type === 'change').at(-1).value, '你好');
  } finally { app.close(); }
});
test('frontmatter stays in an isolated preserved block while the document remains visually editable', async () => {
  const text='---\ntitle: 原文\n---\n\n# 标题\n\n自定义 <widget>内容</widget>';
  const app=await open(text);
  try {
    assert.equal(app.w.marknote.sourceMode,false);
    assert.equal(app.editor.isEditable,true);
    assert.equal(app.editor.state.doc.firstChild.type.name,'preservedMarkdown');
    assert.equal(app.editor.state.doc.firstChild.attrs.raw.trimEnd(),'---\ntitle: 原文\n---');
    assert.ok(app.w.document.querySelector('h1'));
    assert.equal(app.messages.filter(m=>m.type==='change').length,0);
  } finally {app.close();}
});
test('formatting uses selection and nested lists survive Markdown round-trip', async () => {
  const app = await open('- 父项\n  - 子项\n\n选择文字');
  try {
    assert.equal(app.w.document.querySelectorAll('ul ul').length, 1);
    const end = app.editor.state.doc.content.size - 1;
    app.editor.commands.setTextSelection({ from: end - 4, to: end });
    app.w.command('bold');
    assert.ok(app.w.marknote.getMarkdown().includes('**选择文字**'));
    assert.ok(app.w.document.querySelector('strong'));
  } finally { app.close(); }
});
test('Markdown shortcuts create headings and lists; Enter continues and exits the list', async () => {
  const app = await open('');
  try {
    function type(text) {
      for (const character of text) {
        const { from, to } = app.editor.state.selection;
        const handled = app.editor.view.someProp('handleTextInput', handler => handler(app.editor.view, from, to, character));
        if (!handled) app.editor.view.dispatch(app.editor.state.tr.insertText(character));
      }
    }
    type('# '); type('标题');
    assert.equal(app.editor.isActive('heading', { level: 1 }), true);
    app.editor.commands.keyboardShortcut('Enter');
    type('- '); type('第一项');
    assert.equal(app.editor.isActive('bulletList'), true);
    app.editor.commands.keyboardShortcut('Enter');
    assert.equal(app.w.document.querySelectorAll('li').length, 2);
    app.editor.commands.keyboardShortcut('Enter');
    assert.equal(app.editor.isActive('bulletList'), false);
  } finally { app.close(); }
});
test('HTML in a fenced code block stays code; inline HTML is visually editable', async () => {
  const app = await open('```html\n<div>Hello</div>\n```');
  try {
    assert.equal(app.w.marknote.sourceMode, false);
    assert.equal(app.w.document.querySelector('pre code').textContent, '<div>Hello</div>');
    app.w.configure('按 <kbd>⌘K</kbd> 搜索', true, 0);
    assert.equal(app.w.marknote.sourceMode, false);
    assert.equal(app.w.document.querySelector('kbd').textContent, '⌘K');
    assert.ok(app.editor.getMarkdown().includes('<kbd>⌘K</kbd>'));
  } finally { app.close(); }
});
test('pasted image is passed to the native attachment bridge and inserted at its bookmark', async () => {
  const app = await open('图片：');
  try {
    const file = new app.w.File([new Uint8Array([137,80,78,71])], 'pasted.png', { type: 'image/png' });
    const event = { preventDefault() {}, clipboardData: { items: [{ type: 'image/png', getAsFile: () => file }] } };
    const handled = app.editor.options.editorProps.handlePaste(app.editor.view, event);
    assert.equal(handled, true);
    await pause(20);
    const request = app.messages.findLast(message => message.type === 'image');
    assert.equal(request.value.ext, 'png');
    assert.equal(request.value.data, 'iVBORw==');
    app.w.insertImage('../attachments/paste.png', request.value.requestID);
    assert.ok(app.w.marknote.getMarkdown().includes('../attachments/paste.png'));
  } finally { app.close(); }
});
test('reading links use the native bridge and insertion tools remain visible before editing', async () => {
  const app = await open('[OpenAI](https://openai.com)', false);
  try {
    assert.ok(app.w.document.querySelector('#toolbar'));
    app.w.document.querySelector('a').dispatchEvent(new app.w.MouseEvent('click', { bubbles: true, cancelable: true }));
    assert.ok(app.messages.some(message => message.type === 'openLink' && message.value === 'https://openai.com'));
    assert.equal(app.editor.isEditable, false);
    app.w.command('table');
    assert.equal(app.editor.isEditable, true);
    assert.ok(app.w.document.querySelector('table'));
  } finally { app.close(); }
});
test('loading an external revision clears undo history from the previous revision', async () => {
  const app = await open('original');
  try {
    app.editor.commands.insertContent('edit ');
    app.w.configure('external version', true, 0);
    app.editor.commands.undo();
    assert.equal(app.editor.getText(), 'external version');
  } finally { app.close(); }
});
test('native commands preserve selection and keep image insertion and Markdown source reachable', async () => {
  const app = await open('写在这里');
  try {
    app.editor.commands.setTextSelection(3);
    app.w.command('image');
    assert.equal(app.editor.state.selection.from, 3);
    assert.ok(app.messages.some(message => message.type === 'pickImage'));
    app.w.command('source');
    assert.equal(app.w.marknote.sourceMode, true);
    assert.equal(app.w.document.querySelector('#source').value, '写在这里');
    app.w.command('source');
    assert.equal(app.w.marknote.sourceMode, false);
    assert.equal(app.editor.getText(), '写在这里');
  } finally { app.close(); }
});
function typeInto(app, text) {
  for (const character of text) {
    const { from, to } = app.editor.state.selection;
    const handled = app.editor.view.someProp('handleTextInput', handler => handler(app.editor.view, from, to, character));
    if (!handled) app.editor.view.dispatch(app.editor.state.tr.insertText(character));
  }
}
test('paragraph and code language use custom menus without any native select', async () => {
  const app = await open('内容');
  try {
    app.editor.commands.setTextSelection({from:1,to:3});
    app.w.document.querySelector('[data-bubble-command=heading]').click();
    assert.equal(app.editor.isActive('heading', { level: 2 }), true);
    app.w.command('code');
    app.w.document.querySelector('.code-language').click();
    const language = app.w.document.querySelector('.code-language-input'); language.value = 'python'; language.dispatchEvent(new app.w.KeyboardEvent('keydown', {key:'Enter',bubbles:true,cancelable:true}));
    assert.equal(app.w.document.querySelector('.code-language').textContent, 'Python');
    assert.equal(app.w.document.querySelectorAll('select').length, 0);
    assert.equal(app.w.document.querySelector('.code-copy').textContent, '');
  } finally { app.close(); }
});
test('selection bubble formats text and adds links without losing its selection', async () => {
  const app = await open('选择文字');
  try {
    app.editor.commands.setTextSelection({ from: 1, to: 5 });
    assert.equal(app.w.document.querySelector('#selection-bubble').hidden, false);
    app.w.document.querySelector('[data-bubble-command="bold"]').click();
    assert.ok(app.editor.getMarkdown().includes('**选择文字**'));
    app.w.document.querySelector('[data-bubble-command="link"]').click();
    const input = app.w.document.querySelector('.bubble-link input'); input.value = 'https://example.com';
    app.w.document.querySelector('.bubble-link').dispatchEvent(new app.w.Event('submit', { bubbles: true, cancelable: true }));
    assert.ok(app.editor.getMarkdown().includes('https://example.com'));
    app.editor.commands.setTextSelection(1);
    assert.equal(app.w.document.querySelector('#selection-bubble').hidden, true);
  } finally { app.close(); }
});
test('Markdown syntax decorations follow only the caret line and do not modify the document', async () => {
  const app = await open('# 标题\n\n**加粗**\n\n正文');
  try {
    app.editor.view.focus(); await pause(5);
    app.editor.commands.setTextSelection(2);
    assert.equal([...app.w.document.querySelectorAll('.syntax-marker')].map(el => el.textContent).join(''), '# ');
    let boldPos;
    app.editor.state.doc.descendants((node, pos) => { if (node.isText && node.text === '加粗') boldPos = pos; });
    app.editor.commands.setTextSelection(boldPos + 1);
    assert.equal([...app.w.document.querySelectorAll('.syntax-marker')].map(el => el.textContent).join(''), '****');
    app.editor.commands.setTextSelection(app.editor.state.doc.content.size - 1);
    assert.equal(app.w.document.querySelectorAll('.syntax-marker').length, 0);
    assert.equal(app.messages.filter(m => m.type === 'change').length, 0);
    assert.equal(app.editor.getMarkdown(), '# 标题\n\n**加粗**\n\n正文');
  } finally { app.close(); }
});
test('quick shortcuts transform quote, horizontal rule and [] task and persist checked state', async () => {
  const app = await open('');
  try {
    typeInto(app, '> '); assert.equal(app.editor.isActive('blockquote'), true);
    app.w.configure('', true, 0);
    typeInto(app, '---'); assert.ok(app.w.document.querySelector('hr'));
    app.w.configure('', true, 0);
    typeInto(app, '[]'); assert.equal(app.editor.isActive('taskList'), true);
    typeInto(app, '完成测试');
    const checkbox = app.w.document.querySelector('input[type=checkbox]'); assert.ok(checkbox);
    checkbox.click();
    assert.match(app.editor.getMarkdown(), /- \[x\] 完成测试/);
  } finally { app.close(); }
});
test('hover rail opens a block menu and HTML drag moves the entire block with undo', async () => {
  const app = await open('甲\n\n乙\n\n丙');
  try {
    const paragraphs = [...app.editor.view.dom.children];
    paragraphs.forEach((el, index) => { el.getBoundingClientRect = () => ({ left: 100, right: 700, top: 100 + index * 50, bottom: 140 + index * 50, width: 600, height: 40 }); });
    paragraphs[0].dispatchEvent(new app.w.MouseEvent('mousemove', { bubbles: true, clientX: 110, clientY: 110 }));
    assert.equal(app.w.document.querySelector('#block-rail').hidden, false);
    const grip = app.w.document.querySelector('#block-rail [draggable]');
    const start = new app.w.Event('dragstart', { bubbles: true, cancelable: true });
    const values = {}; Object.defineProperty(start, 'dataTransfer', { value: { setData(key, value) { values[key] = value; }, effectAllowed: '' } }); grip.dispatchEvent(start);
    app.w.document.dispatchEvent(new app.w.MouseEvent('dragover', { bubbles: true, cancelable: true, clientY: 500 }));
    app.w.document.dispatchEvent(new app.w.MouseEvent('drop', { bubbles: true, cancelable: true, clientY: 500 }));
    assert.equal(app.editor.getMarkdown(), '乙\n\n丙\n\n甲');
    assert.equal(values['application/x-marknote-block'], '0');
    app.editor.commands.undo(); assert.equal(app.editor.getMarkdown(), '甲\n\n乙\n\n丙');
    app.editor.view.dom.children[0].dispatchEvent(new app.w.MouseEvent('mousemove', { bubbles: true }));
    app.w.document.querySelector('#block-rail button').click();
    assert.equal(app.editor.state.doc.childCount, 3);
    assert.equal(app.w.document.querySelector('[aria-label="插入内容"]').hidden, false);
  } finally { app.close(); }
});
test('existing checked tasks import, toggle and round-trip without becoming ordinary list items', async () => {
  const app = await open('- [x] 已完成\n- [ ] 待处理');
  try {
    assert.equal(app.w.document.querySelectorAll('li[data-type=taskItem]').length, 2);
    const boxes = app.w.document.querySelectorAll('input[type=checkbox]');
    assert.equal(boxes[0].checked, true); assert.equal(boxes[1].checked, false);
    boxes[1].click(); assert.match(app.editor.getMarkdown(), /- \[x\] 待处理/);
  } finally { app.close(); }
});
test('code theme toggles all blocks and asks the native host to remember it without changing Markdown', async () => {
  const app = await open('```javascript\nconst a = 1\n```\n\n```python\nprint(1)\n```');
  try {
    const before = app.editor.getMarkdown();
    app.w.setCodeTheme('light');
    const buttons = app.w.document.querySelectorAll('.code-theme');
    buttons[0].click();
    assert.equal(app.w.document.body.dataset.codeTheme, 'dark');
    assert.ok([...buttons].every(button => button.getAttribute('aria-pressed') === 'true'));
    assert.ok(app.messages.some(m => m.type === 'codeTheme' && m.value === 'dark'));
    buttons[1].click();
    assert.equal(app.w.document.body.dataset.codeTheme, 'light');
    assert.ok([...buttons].every(button => button.getAttribute('aria-pressed') === 'false'));
    assert.equal(app.editor.getMarkdown(), before);
    assert.equal(app.messages.filter(m => m.type === 'change').length, 0);
  } finally { app.close(); }
});
function canvasGeometry(app, rects) {
  app.w.document.querySelector('#editor').getBoundingClientRect = () => ({ left: 100, right: 700, top: 50, bottom: 500, width: 600, height: 450 });
  [...app.editor.view.dom.children].forEach((element, index) => {
    const rect = rects[index] || { top: 400, bottom: 428 };
    element.getBoundingClientRect = () => ({ left: 100, right: 700, width: 600, height: rect.bottom - rect.top, ...rect });
  });
}
function clickCanvas(app, y) {
  app.w.document.querySelector('#editor').dispatchEvent(new app.w.MouseEvent('mousedown', { bubbles: true, cancelable: true, button: 0, clientX: 150, clientY: y }));
}
test('clicking blank space above a leading code block places ordinary text before it', async () => {
  const app = await open('```java\npublic class Demo {}\n```');
  try {
    assert.equal(app.messages.filter(m => m.type === 'change').length, 0);
    canvasGeometry(app, [{ top: 100, bottom: 250 }]);
    clickCanvas(app, 80);
    assert.equal(app.editor.state.doc.firstChild.type.name, 'paragraph');
    assert.equal(app.editor.isActive('codeBlock'), false);
    app.editor.commands.insertContent('代码说明');
    assert.match(app.editor.getMarkdown(), /^代码说明\n\n```java/);
    assert.equal(app.w.document.querySelector('pre code').textContent, 'public class Demo {}');
    const count = app.editor.state.doc.childCount;
    canvasGeometry(app, [{ top: 80, bottom: 108 }, { top: 130, bottom: 280 }]);
    clickCanvas(app, 60);
    assert.equal(app.editor.state.doc.childCount, count);
  } finally { app.close(); }
});
test('blank canvas after code creates a normal paragraph without modifying code', async () => {
  const app = await open('```swift\nlet x = 1\n```');
  try {
    canvasGeometry(app, [{ top: 100, bottom: 250 }]); clickCanvas(app, 300);
    assert.equal(app.editor.state.doc.lastChild.type.name, 'paragraph');
    app.editor.commands.insertContent('代码之后');
    assert.match(app.editor.getMarkdown(), /```\n\n代码之后$/);
    assert.equal(app.w.document.querySelector('pre code').textContent, 'let x = 1');
  } finally { app.close(); }
});
test('clicking the gap between two code blocks inserts text between them and undo preserves both', async () => {
  const app = await open('```js\nfirst()\n```\n\n```js\nsecond()\n```');
  try {
    const original = app.editor.getMarkdown();
    canvasGeometry(app, [{ top: 100, bottom: 180 }, { top: 220, bottom: 300 }]);
    clickCanvas(app, 200);
    assert.equal(app.editor.state.doc.child(1).type.name, 'paragraph');
    app.editor.commands.insertContent('中间说明');
    assert.equal(app.editor.state.doc.child(1).textContent, '中间说明');
    assert.equal(app.w.document.querySelectorAll('pre code')[0].textContent, 'first()');
    assert.equal(app.w.document.querySelectorAll('pre code')[1].textContent, 'second()');
    app.editor.commands.undo();
    assert.equal(app.editor.getMarkdown(), original);
  } finally { app.close(); }
});
test('typed fenced language followed by Enter creates an editable highlighted code block', async () => {
  const app = await open('');
  try {
    typeInto(app, '```java');
    assert.equal(app.editor.isActive('codeBlock'), false);
    app.editor.view.dom.dispatchEvent(new app.w.KeyboardEvent('keydown', { key:'Enter', keyCode:13, bubbles:true, cancelable:true }));
    assert.equal(app.editor.isActive('codeBlock'), true);
    assert.equal(app.editor.getAttributes('codeBlock').language, 'java');
    assert.equal(app.w.document.querySelector('.code-language').textContent, 'Java');
    app.editor.commands.insertContent('public class Demo {}');
    assert.match(app.editor.getMarkdown(), /^```java\npublic class Demo \{\}/);
    assert.ok(app.w.document.querySelector('.hljs-keyword'));
    assert.ok(app.w.document.querySelector('#toolbar'));
    assert.equal(app.w.document.querySelector('#block-type'), null);
    assert.equal(app.w.document.querySelector('#insert-toggle'), null);
  } finally { app.close(); }
});

test('block controls leave the text gutter clear and disappear when writing or leaving the row', async () => {
  const app = await open('正文');
  try {
    const paragraph = app.editor.view.dom.firstElementChild;
    paragraph.getBoundingClientRect = () => ({left:160,right:800,top:100,bottom:128,width:640,height:28});
    const rail = app.w.document.querySelector('#block-rail');
    assert.equal(rail.hidden, true);
    const hover = () => paragraph.dispatchEvent(new app.w.MouseEvent('mousemove', {bubbles:true,clientX:170,clientY:110}));
    hover(); assert.equal(rail.hidden, false);
    assert.equal(parseFloat(rail.style.left) + 52, 140);
    assert.equal(parseFloat(rail.style.top), 100);
    app.w.document.body.dispatchEvent(new app.w.MouseEvent('mousemove', {bubbles:true,clientX:150,clientY:110}));
    assert.equal(rail.hidden, false, 'controls stay reachable across the gutter');
    app.w.document.body.dispatchEvent(new app.w.MouseEvent('mousemove', {bubbles:true,clientX:150,clientY:180}));
    assert.equal(rail.hidden, true);
    hover(); paragraph.dispatchEvent(new app.w.KeyboardEvent('keydown', {bubbles:true,key:'a'}));
    assert.equal(rail.hidden, true, 'typing hides the controls');
    hover(); paragraph.dispatchEvent(new app.w.MouseEvent('mousemove', {bubbles:true,buttons:1,clientX:170,clientY:110}));
    assert.equal(rail.hidden, true, 'text selection does not reveal a drag target');
    hover(); app.w.document.dispatchEvent(new app.w.MouseEvent('mouseleave'));
    assert.equal(rail.hidden, true);
  } finally { app.close(); }
});

test('visible toolbar changes the current paragraph to a heading and code, preserving its text and selection', async () => {
  const app = await open('输入中的文字');
  try {
    app.editor.commands.setTextSelection(4);
    const toolbar = app.w.document.querySelector('#toolbar');
    assert.equal(toolbar.hidden, false);
    app.w.document.querySelector('#paragraph-menu').click();
    const menu = app.w.document.querySelector('[aria-label="插入内容"]');
    assert.equal(menu.hidden, false);
    menu.querySelector('[data-command=h1]').click();
    assert.equal(app.editor.state.doc.firstChild.type.name, 'heading');
    assert.equal(app.editor.state.doc.firstChild.attrs.level, 1);
    assert.equal(app.editor.state.doc.firstChild.textContent, '输入中的文字');
    assert.equal(app.w.document.querySelector('#paragraph-label').textContent, '标题 1');
    toolbar.querySelector('[data-command=code]').click();
    assert.equal(app.editor.state.doc.firstChild.type.name, 'codeBlock');
    assert.equal(app.editor.state.doc.firstChild.textContent, '输入中的文字');
    app.w.document.querySelector('#paragraph-menu').click();
    menu.querySelector('[data-command=paragraph]').click();
    assert.equal(app.editor.state.doc.firstChild.type.name, 'paragraph');
    assert.equal(app.editor.state.doc.firstChild.textContent, '输入中的文字');
    toolbar.querySelector('[data-command=undo]').click();
    assert.equal(app.editor.state.doc.firstChild.type.name, 'codeBlock');
    toolbar.querySelector('[data-command=redo]').click();
    assert.equal(app.editor.state.doc.firstChild.type.name, 'paragraph');
  } finally { app.close(); }
});
test('left block menu formats the hovered paragraph rather than inserting a new empty block', async () => {
  const app = await open('第一段\n\n第二段');
  try {
    const paragraph = app.editor.view.dom.children[1];
    paragraph.getBoundingClientRect = () => ({left:100,right:700,top:100,bottom:128,width:600,height:28});
    paragraph.dispatchEvent(new app.w.MouseEvent('mousemove',{bubbles:true,clientX:110,clientY:110}));
    app.w.document.querySelector('#block-rail button').click();
    const menu = app.w.document.querySelector('[aria-label="插入内容"]');
    assert.equal(menu.hidden, false);
    assert.equal(app.editor.state.doc.childCount, 2);
    menu.querySelector('[data-command=h2]').click();
    assert.equal(app.editor.state.doc.firstChild.type.name, 'paragraph');
    assert.equal(app.editor.state.doc.child(1).type.name, 'heading');
    assert.equal(app.editor.state.doc.child(1).textContent, '第二段');
    app.w.document.querySelector('#paragraph-menu').click();
    menu.querySelector('[data-command=code]').click();
    assert.equal(app.editor.state.doc.child(1).type.name, 'codeBlock');
    assert.equal(app.editor.state.doc.child(1).textContent, '第二段');
    assert.equal(app.editor.state.doc.lastChild.type.name, 'paragraph');
    assert.equal(app.editor.state.doc.lastChild.textContent, '');
  } finally { app.close(); }
});

test('arrow up, left and backspace leave a leading code block without converting or deleting its contents', async () => {
  for (const contents of ['', 'public class Demo {}']) {
    for (const key of ['ArrowUp','ArrowLeft','Backspace']) {
      const app = await open('```java\n' + contents + '\n```');
      try {
        app.editor.commands.setTextSelection(1);
        const original = app.editor.state.doc.firstChild.toJSON();
        app.editor.view.dom.dispatchEvent(new app.w.KeyboardEvent('keydown',{key,bubbles:true,cancelable:true,keyCode:({ArrowUp:38,ArrowLeft:37,Backspace:8})[key]}));
        assert.equal(app.editor.isActive('codeBlock'), false, key);
        assert.equal(app.editor.state.doc.firstChild.type.name, 'paragraph');
        assert.deepEqual(app.editor.state.doc.child(1).toJSON(), original);
        typeInto(app,'上方说明');
        assert.equal(app.editor.state.doc.firstChild.textContent,'上方说明');
        assert.deepEqual(app.editor.state.doc.child(1).toJSON(), original);
      } finally { app.close(); }
    }
  }
});
test('arrow up from within the first code line reuses the preceding paragraph', async () => {
  const app = await open('说明\n\n```js\nfirst()\nsecond()\n```');
  try {
    const codePos = app.editor.state.doc.firstChild.nodeSize;
    app.editor.commands.setTextSelection(codePos + 4);
    const count = app.editor.state.doc.childCount;
    app.editor.view.dom.dispatchEvent(new app.w.KeyboardEvent('keydown',{key:'ArrowUp',keyCode:38,bubbles:true,cancelable:true}));
    assert.equal(app.editor.isActive('paragraph'),true);
    assert.equal(app.editor.state.selection.$from.parent.textContent,'说明');
    assert.equal(app.editor.state.doc.childCount,count);
    assert.equal(app.editor.state.doc.child(1).textContent,'first()\nsecond()');
  } finally { app.close(); }
});
test('code header offers a mouse action to insert text above and reuses that paragraph on repeated clicks', async () => {
  const app = await open('```java\nkeep()\n```');
  try {
    app.w.document.querySelector('.code-insert-before').click();
    assert.equal(app.editor.isActive('paragraph'),true);
    typeInto(app,'鼠标插入的说明');
    const count = app.editor.state.doc.childCount;
    app.w.document.querySelector('.code-insert-before').click();
    assert.equal(app.editor.state.doc.childCount,count);
    assert.equal(app.editor.state.doc.firstChild.textContent,'鼠标插入的说明');
    assert.equal(app.editor.state.doc.child(1).type.name,'codeBlock');
    assert.equal(app.editor.state.doc.child(1).textContent,'keep()');
  } finally { app.close(); }
});
test('arrow navigation in middle code lines stays in code and last line can exit below', async () => {
  const app = await open('```java\nfirst\nsecond\nthird\n```');
  try {
    app.editor.commands.setTextSelection(9);
    const original = app.editor.state.doc.firstChild.toJSON();
    app.editor.view.dom.dispatchEvent(new app.w.KeyboardEvent('keydown',{key:'ArrowUp',keyCode:38,bubbles:true,cancelable:true}));
    assert.equal(app.editor.isActive('codeBlock'),true);
    assert.deepEqual(app.editor.state.doc.firstChild.toJSON(),original);
    app.editor.commands.setTextSelection(1 + app.editor.state.doc.firstChild.content.size);
    app.editor.view.dom.dispatchEvent(new app.w.KeyboardEvent('keydown',{key:'ArrowDown',keyCode:40,bubbles:true,cancelable:true}));
    assert.equal(app.editor.isActive('paragraph'),true);
    assert.deepEqual(app.editor.state.doc.firstChild.toJSON(),original);
  } finally { app.close(); }
});

test('code folding is per block, keeps the header visible and never changes Markdown or saves', async () => {
  const app = await open('```java\nfirst();\nsecond();\n```\n\n```python\nprint(1)\n```');
  try {
    const before = app.editor.getMarkdown();
    const blocks = app.w.document.querySelectorAll('.code-block');
    const fold = blocks[0].querySelector('.code-collapse');
    assert.equal(fold.getAttribute('aria-expanded'),'true');
    fold.click();
    assert.equal(blocks[0].querySelector('pre').hidden,true);
    assert.equal(blocks[1].querySelector('pre').hidden,false);
    assert.equal(fold.getAttribute('aria-expanded'),'false');
    assert.equal(blocks[0].querySelector('.code-controls').hidden,false);
    assert.equal(blocks[0].querySelector('.code-fold-summary').textContent,'2 行');
    blocks[0].querySelector('.code-copy').click();
    assert.ok(app.messages.some(m => m.type === 'copy' && m.value === 'first();\nsecond();'));
    assert.equal(app.editor.getMarkdown(),before);
    assert.equal(app.messages.filter(m => m.type === 'change').length,0);
    fold.click();
    assert.equal(blocks[0].querySelector('pre').hidden,false);
    assert.equal(fold.getAttribute('aria-expanded'),'true');
    assert.equal(blocks[0].querySelector('pre code').textContent,'first();\nsecond();');
  } finally { app.close(); }
});
test('folded code can still insert text above without expanding or losing its language', async () => {
  const app = await open('```java\nkeep();\n```',false);
  try {
    app.w.document.querySelector('.code-collapse').click();
    app.w.document.querySelector('.code-insert-before').click();
    typeInto(app,'代码说明');
    assert.equal(app.editor.state.doc.firstChild.textContent,'代码说明');
    assert.equal(app.editor.state.doc.child(1).attrs.language,'java');
    assert.equal(app.editor.state.doc.child(1).textContent,'keep();');
    assert.equal(app.w.document.querySelector('pre').hidden,true);
  } finally { app.close(); }
});
test('returning the caret into folded code automatically reveals it for editing', async () => {
  const app = await open('说明\n\n```java\nkeep();\n```');
  try {
    app.w.document.querySelector('.code-collapse').click();
    assert.equal(app.w.document.querySelector('pre').hidden,true);
    const pos = app.editor.state.doc.firstChild.nodeSize + 1;
    app.editor.commands.setTextSelection(pos);
    app.editor.view.focus();
    await pause(30);
    assert.equal(app.w.document.querySelector('pre').hidden,false);
    typeInto(app,'new ');
    assert.equal(app.editor.state.doc.child(1).textContent,'new keep();');
  } finally { app.close(); }
});

test('explicit source preview opens the full document while preserving every source character', async () => {
  const text = '# 完整文档\n\n<u>说明</u>\n\n' + Array.from({length:80},(_,i)=>'## 章节 '+i+'\n\n章节内容 '+i).join('\n\n') + '\n\n文档最后一段';
  const app = await open(text);
  try {
    app.w.command('source'); app.w.document.querySelector('#source-view-toggle').click();
    const preview = app.w.document.querySelector('#source-preview');
    assert.equal(preview.hidden,false);
    assert.equal(app.w.document.querySelector('#source').hidden,true);
    assert.equal(preview.querySelector('h1').textContent,'完整文档');
    assert.equal(preview.querySelectorAll('h2').length,80);
    assert.equal(preview.lastElementChild.textContent,'文档最后一段');
    assert.equal(app.w.marknote.getMarkdown(),text);
    assert.equal(app.messages.filter(m=>m.type==='change').length,0);
    app.w.document.querySelector('#source-view-toggle').click();
    const source = app.w.document.querySelector('#source');
    assert.equal(source.hidden,false);
    assert.equal(source.value,text);
    Object.defineProperty(source,'scrollHeight',{configurable:true,get:()=>4000});
    app.w.dispatchEvent(new app.w.Event('resize'));
    assert.equal(source.style.height,'4002px');
    source.value += '\n新增末尾';
    source.dispatchEvent(new app.w.Event('input',{bubbles:true}));
    app.w.document.querySelector('#source-view-toggle').click();
    assert.equal(preview.hidden,false);
    assert.ok(preview.textContent.includes('新增末尾'));
    assert.equal(app.w.marknote.getMarkdown(),text+'\n新增末尾');
  } finally { app.close(); }
});
test('source preview sanitizes HTML without altering the original file text', async () => {
  const text = '# 标题\n\n<kbd>⌘K</kbd>\n\n<img src="x" onerror="alert(1)"><script>alert(1)</script>\n\n[危险链接](javascript:alert(1))\n\n最后内容';
  const app = await open(text);
  try {
    app.w.command('source'); app.w.document.querySelector('#source-view-toggle').click();
    const preview=app.w.document.querySelector('#source-preview');
    assert.equal(preview.querySelector('kbd').textContent,'⌘K');
    assert.equal(preview.querySelector('script,[onerror],a[href^="javascript:"]'),null);
    assert.ok(preview.textContent.includes('最后内容'));
    assert.equal(app.w.marknote.getMarkdown(),text);
    assert.equal(app.messages.filter(m=>m.type==='change').length,0);
  } finally { app.close(); }
});
test('initial explicit source mode sizes the complete document and follows window resizing', async () => {
  const app = await open('# 标题\n\n正文');
  try {
    const source=app.w.document.querySelector('#source');
    let height=2400;
    Object.defineProperty(source,'scrollHeight',{configurable:true,get:()=>height});
    app.w.command('source');
    assert.equal(source.hidden,false);
    assert.equal(source.style.height,'2402px');
    height=4500;
    app.w.dispatchEvent(new app.w.Event('resize'));
    assert.equal(source.style.height,'4502px');
    app.w.command('source');
    assert.equal(source.hidden,true);
    assert.equal(app.editor.getText(),'标题\n\n正文');
  } finally { app.close(); }
});

test('explicit source preview has an edit entry and edits publish without losing HTML', async () => {
  const text='# 文档\n\n<u>保留原始格式</u>\n\n原有正文';
  const app=await open(text);
  try {
    app.w.command('source'); app.w.document.querySelector('#source-view-toggle').click();
    const button=app.w.document.querySelector('#source-view-toggle');
    assert.equal(button.hidden,false);
    assert.equal(button.textContent,'编辑文档');
    assert.ok(button.classList.contains('edit-entry'));
    const preview=app.w.document.querySelector('#source-preview');
    preview.querySelector('p').dispatchEvent(new app.w.MouseEvent('dblclick',{bubbles:true,cancelable:true}));
    const source=app.w.document.querySelector('#source');
    assert.equal(source.hidden,false);
    assert.equal(source.readOnly,false);
    assert.equal(button.textContent,'预览文档');
    source.value += '\n\n新增内容';
    source.dispatchEvent(new app.w.Event('input',{bubbles:true}));
    assert.equal(app.messages.filter(m=>m.type==='change').at(-1).value,text+'\n\n新增内容');
    button.click();
    assert.equal(preview.hidden,false);
    assert.equal(preview.querySelector('u').textContent,'保留原始格式');
    assert.ok(preview.textContent.includes('新增内容'));
  } finally {app.close();}
});

test('HTML-styled Markdown opens directly as editable headings and paragraphs; typing keeps inline HTML', async () => {
  const text='# 工作文档\n\n正文 <u>下划线</u> 与 <span style="color:red">红色文字</span>。\n\n## 交付内容\n\n最后一段';
  const app=await open(text);
  try {
    assert.equal(app.w.marknote.sourceMode,false);
    assert.equal(app.w.document.querySelector('#source').hidden,true);
    assert.equal(app.editor.isEditable,true);
    assert.equal(app.w.document.querySelector('h1').textContent,'工作文档');
    assert.equal(app.w.document.querySelector('u').textContent,'下划线');
    assert.equal(app.w.document.querySelector('span[style]').style.color,'red');
    app.editor.commands.focus('end');typeInto(app,' 新增文字');
    const saved=app.messages.filter(m=>m.type==='change').at(-1).value;
    assert.ok(saved.includes('<u>下划线</u>'));
    assert.ok(saved.includes('<span style="color:red">红色文字</span>'));
    assert.ok(saved.includes('最后一段 新增文字'));
    app.w.configure('临时重载',true,0); app.w.configure(saved,true,0);
    assert.equal(app.w.marknote.sourceMode,false);
    assert.equal(app.w.document.querySelector('u').textContent,'下划线');
  } finally {app.close();}
});
test('HTML container contents can be edited directly while unrelated HTML keeps its original attributes', async () => {
  const raw='<div class="original" data-id="keep"><p>HTML 正文</p><p>第二段</p></div>';
  const app=await open('# 标题\n\n'+raw+'\n\n普通段落');
  try {
    assert.equal(app.w.marknote.sourceMode,false);
    assert.equal(app.editor.state.doc.child(1).type.name,'preservedHTML');
    app.editor.commands.focus('end');typeInto(app,' 编辑');
    assert.ok(app.editor.getMarkdown().includes(raw));
    const position=app.editor.state.doc.firstChild.nodeSize + 2;
    app.editor.commands.setTextSelection(position);typeInto(app,'可视化编辑 ');
    const saved=app.editor.getMarkdown();
    assert.ok(saved.includes('<div class="original" data-id="keep">'));
    assert.ok(saved.includes('可视化编辑 HTML 正文'));
    assert.ok(saved.includes('第二段'));
    assert.ok(saved.includes('普通段落 编辑'));
    app.w.configure('临时重载',true,0);app.w.configure(saved,true,0);
    assert.ok(app.editor.getText().includes('可视化编辑 HTML 正文'));
    assert.ok(app.editor.getText().includes('第二段'));
  } finally {app.close();}
});
test('metadata, math and footnote definitions survive rich editing elsewhere without switching the whole document to source', async () => {
  const text='---\ntitle: 保留\n---\n\n# 标题\n\n$$\nx^2+y^2\n$$\n\n[^note]: 脚注原文\n\n最后正文';
  const app=await open(text);
  try {
    assert.equal(app.w.marknote.sourceMode,false);
    assert.equal(app.w.document.querySelectorAll('.preserved-markdown').length,3);
    app.editor.commands.focus('end');typeInto(app,' 更新');
    const saved=app.editor.getMarkdown();
    assert.ok(saved.includes('title: 保留'));
    assert.ok(saved.includes('$$\nx^2+y^2\n$$'));
    assert.ok(saved.includes('[^note]: 脚注原文'));
    assert.ok(saved.includes('最后正文 更新'));
    const block=app.w.document.querySelector('.preserved-markdown');
    block.querySelector('button').click();
    const input=block.querySelector('textarea');input.value='---\ntitle: 修改\n---';input.dispatchEvent(new app.w.Event('input',{bubbles:true}));
    assert.ok(app.messages.filter(m=>m.type==='change').at(-1).value.includes('title: 修改'));
  } finally {app.close();}
});

test('HTML tables remain visually editable and all rows survive serialization and reload', async () => {
  const raw='<table class="original-table"><tr><th>项目</th><th>说明</th></tr><tr><td>第一行</td><td>保留内容</td></tr></table>';
  const app=await open('# 标题\n\n'+raw+'\n\n结尾');
  try {
    assert.equal(app.w.marknote.sourceMode,false);
    assert.equal(app.w.document.querySelectorAll('.ProseMirror td').length,2);
    app.editor.commands.focus('end');typeInto(app,' 保留');
    assert.ok(app.editor.getMarkdown().includes(raw));
    let pos;
    app.editor.state.doc.descendants((node,position)=>{if(node.isText && node.text==='保留内容')pos=position;});
    assert.ok(typeof pos==='number');
    app.editor.commands.setTextSelection(pos);typeInto(app,'新增 ');
    const saved=app.editor.getMarkdown();
    app.w.configure('reload',true,0);app.w.configure(saved,true,0);
    assert.equal(app.w.document.querySelectorAll('.ProseMirror td').length,2);
    assert.ok(app.editor.getText().includes('新增 保留内容'));
    assert.ok(app.editor.getText().includes('结尾 保留'));
  } finally {app.close();}
});
test('nested inline HTML and inline images retain their source during ordinary text editing', async () => {
  const raw='<span style="color:red">外层 <span style="font-weight:bold">内层</span></span>';
  const app=await open('格式 '+raw+'，图片 <img src="attachments/test.png" width="120"> 结束');
  try {
    assert.equal(app.w.marknote.sourceMode,false);
    assert.ok(app.w.document.querySelector('.ProseMirror img'));
    app.editor.commands.focus('end');typeInto(app,' 新增');
    const saved=app.editor.getMarkdown();
    assert.ok(saved.includes('<span style="color:red">'));
    assert.ok(saved.includes('<span style="font-weight:bold">'));
    assert.ok(saved.includes('内层'));
    assert.ok(saved.includes('<img src="attachments/test.png" width="120">'));
    assert.ok(saved.includes('结束 新增'));
  } finally {app.close();}
});
