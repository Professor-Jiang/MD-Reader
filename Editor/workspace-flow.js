import { renderWorkflow } from './workflow.js';
const host = document.querySelector('#graph');
const title = document.querySelector('#title');
let dispose, draft;
const session = '__FLOW_SESSION__';
function send(type,value) { window.webkit?.messageHandlers?.flowBridge?.postMessage({session,type,value}); }
function mount(value) {
  dispose?.();
  draft = value || {title:'未命名工作流',nodes:[],edges:[]};
  title.value = draft.title || '';
  dispose = renderWorkflow(host,JSON.stringify(draft),json => {
    draft=JSON.parse(json); draft.title=title.value; send('change',JSON.stringify(draft,null,2));
  });
}
title.ondblclick = () => { title.readOnly=false; title.focus(); title.select(); };
title.onblur = () => { title.readOnly=true; };
title.onkeydown = event => { if(event.key==='Enter' || event.key==='Escape') title.blur(); };
title.oninput = () => { draft.title=title.value; send('change',JSON.stringify(draft,null,2)); };
window.configureFlow = text => { try { mount(JSON.parse(text)); } catch { mount(null); } };
document.querySelector('#back').onclick = () => send('back');
document.querySelector('#new').onclick = () => send('new');
document.querySelector('#open').onclick = () => send('open');
document.querySelector('#save').onclick = () => send('save',JSON.stringify({...draft,title:title.value},null,2));
document.querySelector('#export').onclick = () => send('export',JSON.stringify({...draft,title:title.value},null,2));
const more=document.querySelector('#more'), menu=document.querySelector('#moreMenu');
more.onclick=()=>{ menu.hidden=!menu.hidden; more.setAttribute('aria-expanded',String(!menu.hidden)); };
document.addEventListener('click',e=>{if(!menu.contains(e.target)&&e.target!==more){menu.hidden=true;more.setAttribute('aria-expanded','false');}});
menu.addEventListener('click',()=>{menu.hidden=true;more.setAttribute('aria-expanded','false');});
window.flowNotice = text => { document.querySelector('#status').textContent=text; };
mount(null); send('ready');
