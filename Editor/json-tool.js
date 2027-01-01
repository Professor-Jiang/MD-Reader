import {installAppearance} from './appearance.js';
import {icon,installControls,decorateButton} from './json-controls.js';
import {EditorState,Transaction} from '@codemirror/state';
import {EditorView,keymap,lineNumbers,highlightActiveLine,highlightActiveLineGutter,placeholder} from '@codemirror/view';
import {defaultKeymap,history,historyKeymap,indentWithTab,isolateHistory} from '@codemirror/commands';
import {json} from '@codemirror/lang-json';
import {bracketMatching,HighlightStyle,syntaxHighlighting} from '@codemirror/language';
import {lintGutter,setDiagnostics} from '@codemirror/lint';
import {tags} from '@lezer/highlight';
import {isLosslessNumber} from 'lossless-json';
import {analyzeJSON,encodeJSON,transformJSON,jsonPath,toYAML,toXML,generateTypes} from './json-core.js';

installAppearance('json');
const session='__JSON_SESSION__';
const send=(type,value)=>window.webkit?.messageHandlers.jsonBridge.postMessage({type,value,session});
const $=selector=>document.querySelector(selector);
let treeRootPath=[],treeDepth=1,searchResults=[],searchIndex=-1,searchTimer,searchGeneration=0;
const treeNodes=new Map();
let loading=false,analysis=analyzeJSON(''),timer,toastTimer,outputText='',outputValid=false,mode='tree',fileName='';
const theme=EditorView.theme({'&':{color:'var(--ink)',backgroundColor:'var(--paper)'},'.cm-cursor':{borderLeftColor:'var(--accent)'},'.cm-content':{caretColor:'var(--accent)'},'.cm-gutters':{backgroundColor:'var(--paper)'}});
const colors=HighlightStyle.define([{tag:tags.propertyName,color:'var(--json-key)'},{tag:tags.string,color:'var(--json-string)'},{tag:tags.number,color:'var(--json-number)'},{tag:[tags.bool,tags.null],color:'var(--json-bool)'},{tag:tags.punctuation,color:'var(--json-punctuation)'}]);
const input=new EditorView({parent:$('#input-editor'),state:EditorState.create({doc:'',extensions:[lineNumbers(),highlightActiveLine(),highlightActiveLineGutter(),history(),json(),bracketMatching(),lintGutter(),syntaxHighlighting(colors),theme,EditorView.lineWrapping,EditorView.contentAttributes.of({'aria-label':'JSON 编辑输入','spellcheck':'false'}),placeholder('粘贴 JSON，或拖入 .json 文件'),keymap.of([{key:'Mod-Shift-f',run:()=>{operate('format');return true;}},indentWithTab,...defaultKeymap,...historyKeymap]),EditorView.updateListener.of(update=>{
  if(!update.docChanged)return;
  if(!loading)send('change',input.state.doc.toString());
  $('#validation').textContent='正在校验…';outputValid=false;updateButtons();clearTimeout(timer);timer=setTimeout(refresh,160);
})]})});
const output=new EditorView({parent:$('#output-editor'),state:EditorState.create({doc:'',extensions:[lineNumbers(),json(),syntaxHighlighting(colors),theme,EditorView.lineWrapping,EditorView.editable.of(false),EditorState.readOnly.of(true),EditorView.contentAttributes.of({'aria-label':'转换结果'})]})});
function notify(message){$('#toast').textContent=message;clearTimeout(toastTimer);toastTimer=setTimeout(()=>$('#toast').textContent='',2600);}
function replaceInput(text,fromNative=false){
  if(text===input.state.doc.toString())return;
  loading=fromNative;
  input.dispatch({changes:{from:0,to:input.state.doc.length,insert:text},selection:{anchor:0},userEvent:'input',annotations:[isolateHistory.of('full'),Transaction.addToHistory.of(!fromNative)]});
  loading=false;refresh();
}
window.configureJSON=(text,name='')=>{fileName=name;$('#file-name').textContent=name;if(text!==input.state.doc.toString())replaceInput(text,true);else refresh();};
window.pasteJSON=text=>{const selection=input.state.selection.main;input.dispatch({changes:{from:selection.from,to:selection.to,insert:text},selection:{anchor:selection.from+text.length},userEvent:'input.paste'});input.focus();refresh();};
window.jsonNotice=notify;
function indent(){return Number($('#indent').value);}
function operate(action){
  try{const text=transformJSON(input.state.doc.toString(),action,indent());replaceInput(text);input.focus();notify(({format:'已格式化',minify:'已压缩',sort:'已递归排序',escape:'已转为 JSON 字符串',unescape:'已去除一层转义'})[action]);}
  catch(error){refresh();focusError();notify(error.message);}
}
function copy(text){
  if(window.webkit){send('copy',text);notify('已复制');}
  else navigator.clipboard.writeText(text).then(()=>notify('已复制')).catch(()=>notify('无法访问剪贴板，请选择后复制'));
}
function preview(value){if(isLosslessNumber(value))return value.value;if(typeof value==='string'){const text=JSON.stringify(value);return text.length>100?text.slice(0,100)+'…':text;}return String(value);}
function rowNode(key,value,path,depth){
  const complex=value!==null&&typeof value==='object'&&!isLosslessNumber(value),keys=complex?Object.keys(value):[];
  const container=document.createElement(complex?'details':'div');container.setAttribute('role','treeitem');container.setAttribute('aria-level',String(depth+1));
  const row=document.createElement(complex?'summary':'div');row.className='tree-row';
  const nodeID=JSON.stringify(path);treeNodes.set(nodeID,{container,row});
  const chevron=document.createElement('span');chevron.className='tree-chevron'+(complex?'':' leaf');chevron.setAttribute('aria-hidden','true');row.append(chevron);
  const label=document.createElement('button');label.className='tree-key';label.textContent=depth===0?'$':typeof key==='number'?'['+key+']':JSON.stringify(key);label.title='复制路径 '+jsonPath(path);label.onclick=event=>{event.preventDefault();event.stopPropagation();copy(jsonPath(path));};row.append(label);
  const description=document.createElement('span');description.className=complex?'tree-meta':'tree-value '+(value===null?'null':isLosslessNumber(value)?'number':typeof value);description.textContent=complex?(Array.isArray(value)?'Array':'Object')+' · '+keys.length+' 项':preview(value);row.append(description);
  const actions=document.createElement('span');actions.className='tree-actions';
  for(const [text,title,getText] of [['路径','复制 JSONPath',()=>jsonPath(path)],['值','复制当前节点完整值',()=>encodeJSON(value,indent())]]){const button=document.createElement('button');button.textContent=text;button.title=title;button.onclick=event=>{event.preventDefault();event.stopPropagation();copy(getText());};actions.append(button);}if(complex){const focus=document.createElement('button');focus.textContent='聚焦';focus.title='只查看此子树';focus.onclick=event=>{event.preventDefault();event.stopPropagation();$('#tree-search').value='';treeRootPath=path;rebuildTree();};actions.append(focus);}row.append(actions);container.append(row);
  if(complex){
    let count=0,rendered=false;const children=document.createElement('div');children.className='tree-children';children.setAttribute('role','group');container.append(children);
    function appendPage(target=count+100){children.querySelector('.more-nodes')?.remove();const end=Math.min(target,keys.length);for(;count<end;count++){const childKey=Array.isArray(value)?Number(keys[count]):keys[count];if(!treeNodes.has(JSON.stringify([...path,childKey])))children.append(rowNode(childKey,value[childKey],[...path,childKey],depth+1));}if(count<keys.length){const more=document.createElement('button');more.className='more-nodes';more.textContent='再显示 '+Math.min(100,keys.length-count)+' 项（剩余 '+(keys.length-count)+'）';more.onclick=()=>appendPage();children.append(more);}}
    container.addEventListener('toggle',()=>{container.setAttribute('aria-expanded',String(container.open));if(container.open&&!rendered){rendered=true;appendPage();}});
    treeNodes.get(nodeID).ensure=index=>{if(!rendered){rendered=true;appendPage();}if(index>=count){const key=Array.isArray(value)?Number(keys[index]):keys[index];if(!treeNodes.has(JSON.stringify([...path,key])))children.prepend(rowNode(key,value[key],[...path,key],depth+1));}};
    if(depth<treeDepth&&treeNodes.size<1000){container.open=true;rendered=true;appendPage();container.setAttribute('aria-expanded','true');}
  }
  return container;
}
function empty(message){const element=document.createElement('div');element.className='empty';const badge=document.createElement('div');badge.className='empty-icon';badge.append(icon('preview'));const title=document.createElement('strong');title.textContent=analysis.empty?'让结构一目了然':'等待修正 JSON';const detail=document.createElement('p');detail.textContent=message;element.append(badge,title,detail);return element;}
function updateButtons(){
  for(const button of document.querySelectorAll('[data-action]'))button.disabled=!input.state.doc.length;
  $('#copy-output').disabled=!outputValid;$('#export-output').disabled=!outputValid;
}
function refresh(){
  clearTimeout(timer);const text=input.state.doc.toString();analysis=analyzeJSON(text);
  const diagnostics=analysis.errors.map(error=>({from:Math.min(error.offset,text.length),to:Math.min(text.length,error.offset+error.length),severity:'error',message:error.message}));
  input.dispatch(setDiagnostics(input.state,diagnostics));
  const validation=$('#validation');validation.classList.toggle('invalid',!analysis.empty&&!analysis.valid);
  validation.textContent=analysis.empty?'等待输入 JSON':analysis.valid?'✓ JSON 有效':'第 '+analysis.errors[0].line+' 行，第 '+analysis.errors[0].column+' 列：'+analysis.errors[0].message;
  $('#statistics').textContent=text.length.toLocaleString()+' 字符 · '+(analysis.bytes/1024).toFixed(2)+' KB · '+analysis.nodes.toLocaleString()+' 节点';
  treeRootPath=[];updatePath([]);treeNodes.clear();const tree=$('#tree');tree.replaceChildren(analysis.valid?rowNode('$',analysis.value,[],0):empty(analysis.empty?'在左侧输入 JSON，结果会自动显示。':'修正左侧错误后，树形结果会自动更新。'));
  renderOutput();updateButtons();runSearch();
}
function renderOutput(){
  outputText='';outputValid=analysis.valid;
  const type=$('#conversion').value;$('#type-name').hidden=!['typescript','java'].includes(type);
  if(analysis.valid){try{outputText=mode==='tree'||type==='json'?encodeJSON(analysis.value,indent()):type==='yaml'?toYAML(analysis.value,indent()):type==='xml'?toXML(analysis.value,indent()):generateTypes(analysis.value,type,$('#type-name').value);}catch(error){outputValid=false;outputText='无法转换：'+error.message;}}
  if(output.state.doc.toString()!==outputText)output.dispatch({changes:{from:0,to:output.state.doc.length,insert:outputText}});
  updateButtons();
}
function focusError(){const error=analysis.errors[0];if(!error)return;const offset=Math.min(error.offset,input.state.doc.length);input.dispatch({selection:{anchor:offset},effects:EditorView.scrollIntoView(offset,{y:'center'})});input.focus();}
function setMode(next){mode=next;$('#tree').hidden=next!=='tree';$('#output-editor').hidden=next!=='convert';$('#conversion-options').hidden=next!=='convert';$('#tree-controls').hidden=next!=='tree';$('#tree-search-tools').hidden=next!=='tree';$('#tree-path').hidden=next!=='tree';for(const [selector,value] of [['#tree-tab','tree'],['#convert-tab','convert']]){$(selector).classList.toggle('active',value===next);$(selector).setAttribute('aria-selected',String(value===next));}renderOutput();}
for(const button of document.querySelectorAll('[data-action]'))button.onclick=()=>operate(button.dataset.action);
$('#tree-tab').onclick=()=>setMode('tree');$('#convert-tab').onclick=()=>setMode('convert');$('#indent').onchange=()=>{if(analysis.valid)renderOutput();};$('#conversion').onchange=()=>{refresh();renderOutput();};$('#type-name').oninput=renderOutput;
$('#copy-output').onclick=()=>{refresh();if(outputValid)copy(outputText);};
$('#export-output').onclick=()=>{refresh();if(!outputValid)return;const type=mode==='tree'?'json':$('#conversion').value;const ext=({typescript:'ts',java:'java',yaml:'yaml',xml:'xml',json:'json'})[type];const name=type==='java'?(outputText.match(/public class (\w+)/)?.[1]||'Root')+'.java':type==='typescript'?(outputText.match(/export (?:interface|type) (\w+)/)?.[1]||'Root')+'.ts':'result.'+ext;send('export',{text:outputText,name,ext});};
$('#open-file').onclick=()=>send('open',true);$('#paste').onclick=()=>send('paste',true);$('#clear').onclick=()=>replaceInput('');$('#validation').onclick=focusError;
document.addEventListener('dragover',event=>{if([...event.dataTransfer?.types||[]].includes('Files')){event.preventDefault();document.body.classList.add('dragging');}});
document.addEventListener('dragleave',event=>{if(!event.relatedTarget)document.body.classList.remove('dragging');});
document.addEventListener('drop',event=>{const file=[...(event.dataTransfer?.files||[])].find(file=>/\.json$/i.test(file.name));if(!file)return;event.preventDefault();event.stopPropagation();document.body.classList.remove('dragging');if(file.size>20*1024*1024){notify('请选择不超过 20 MB 的 JSON 文件');return;}file.arrayBuffer().then(buffer=>new TextDecoder('utf-8',{fatal:true}).decode(buffer)).then(text=>{fileName=file.name;send('fileName',file.name);$('#file-name').textContent=file.name;replaceInput(text.replace(/^\uFEFF/,''));}).catch(()=>notify('文件读取失败'));},true);

// Keep the split local to this editor; keyboard and pointer use the same bounded ratio.
const workspace=$('#workspace'),splitter=$('#splitter');
const layoutButton=document.createElement('button');
layoutButton.textContent='切换分栏'; layoutButton.title='切换左右或上下布局';
$('#focus-tree').before(layoutButton);
let stacked=false;
try { stacked=localStorage.getItem('marknote.json.layout')==='stacked'; } catch {}
function applyLayout(){
  workspace.classList.toggle('stacked',stacked);
  splitter.setAttribute('aria-orientation',stacked?'horizontal':'vertical');
  layoutButton.textContent=stacked?'左右分栏':'上下分栏';
  input.requestMeasure(); output.requestMeasure();
}
layoutButton.onclick=()=>{stacked=!stacked;applyLayout();try{localStorage.setItem('marknote.json.layout',stacked?'stacked':'side');}catch{}};
applyLayout();
let splitRatio=50;
try{const saved=Number(localStorage.getItem('marknote.json.split'));if(saved>=20&&saved<=80)splitRatio=saved;}catch{}
function resizeSplit(value){const width=workspace.clientWidth;const min=Math.min(40,Math.max(20,240/width*100));splitRatio=Math.max(min,Math.min(100-min,value));workspace.style.setProperty('--input-ratio',splitRatio+'%');splitter.setAttribute('aria-valuenow',String(Math.round(splitRatio)));input.requestMeasure();output.requestMeasure();}
function saveSplit(){try{localStorage.setItem('marknote.json.split',String(splitRatio));}catch{}}
resizeSplit(splitRatio);
splitter.onpointerdown=event=>{if(event.button!==0)return;event.preventDefault();splitter.setPointerCapture(event.pointerId);document.body.classList.add('resizing');};
splitter.onpointermove=event=>{if(!splitter.hasPointerCapture(event.pointerId))return;const rect=workspace.getBoundingClientRect();resizeSplit(stacked?(event.clientY-rect.top)/rect.height*100:(event.clientX-rect.left)/rect.width*100);};
function endSplit(){document.body.classList.remove('resizing');saveSplit();}
splitter.onpointerup=event=>{if(splitter.hasPointerCapture(event.pointerId))splitter.releasePointerCapture(event.pointerId);endSplit();};splitter.onlostpointercapture=endSplit;splitter.onpointercancel=endSplit;
splitter.ondblclick=()=>{resizeSplit(50);saveSplit();};splitter.onkeydown=event=>{if(['ArrowLeft','ArrowRight','Home'].includes(event.key)){event.preventDefault();resizeSplit(event.key==='Home'?50:splitRatio+(event.key==='ArrowLeft'?-2:2));saveSplit();}};
window.addEventListener('resize',()=>resizeSplit(splitRatio));
$('#focus-tree').onclick=()=>{const full=workspace.classList.toggle('focus-output');$('#focus-tree').textContent=full?'恢复分栏':'独占查看';$('#focus-tree').setAttribute('aria-pressed',String(full));decorateButton($('#focus-tree'),'expand');input.requestMeasure();output.requestMeasure();};
function updatePath(path){const nav=$('#tree-path');nav.replaceChildren();for(let i=0;i<=path.length;i++){const button=document.createElement('button');button.textContent=i===0?'$':typeof path[i-1]==='number'?'['+path[i-1]+']':String(path[i-1]);button.title=i===0?'返回根节点':'聚焦此层';button.onclick=()=>{$('#tree-search').value='';treeRootPath=path.slice(0,i);rebuildTree();};if(i)nav.append(document.createTextNode('›'));nav.append(button);}}
function rebuildTree(search=true){treeNodes.clear();let value=analysis.value;for(const key of treeRootPath)value=value[key];$('#tree').replaceChildren(analysis.valid?rowNode('$',value,treeRootPath,0):empty('请输入有效 JSON'));updatePath(treeRootPath);if(search)runSearch();}
$('#collapse-tree').onclick=()=>{$('#tree-search').value='';treeDepth=0;rebuildTree();};
$('#tree-depth').onchange=()=>{treeDepth=Number($('#tree-depth').value);rebuildTree();};
function revealMatch(path){
  if(treeRootPath.length){treeRootPath=[];rebuildTree(false);}
  updatePath(path);
  let value=analysis.value,prefix=[];
  for(const key of path){const parent=treeNodes.get(JSON.stringify(prefix));if(!parent)break;parent.container.open=true;parent.container.setAttribute('aria-expanded','true');const index=Object.keys(value).indexOf(String(key));parent.ensure?.(index);value=value[key];prefix.push(key);}
  return treeNodes.get(JSON.stringify(path));
}
function navigateMatch(delta=0){
  if(!searchResults.length)return;
  searchIndex=(searchIndex+delta+searchResults.length)%searchResults.length;
  document.querySelectorAll('.search-current').forEach(row=>row.classList.remove('search-current'));
  const node=revealMatch(searchResults[searchIndex]);if(node){node.row.classList.add('search-hit','search-current');node.row.scrollIntoView({block:'center',inline:'nearest'});}
  $('#search-count').textContent=(searchIndex+1)+' / '+searchResults.length;
}
async function runSearch(){
  const generation=++searchGeneration,query=$('#tree-search').value.trim().toLocaleLowerCase();searchResults=[];searchIndex=-1;
  document.querySelectorAll('.search-hit,.search-current').forEach(row=>row.classList.remove('search-hit','search-current'));
  $('#search-prev').disabled=true;$('#search-next').disabled=true;
  if(!query||!analysis.valid){$('#search-count').textContent='';return;}
  $('#search-count').textContent='搜索中…';
  const stack=[{value:analysis.value,path:[],key:'$'}],matches=[];let visited=0;
  while(stack.length){
    if(generation!==searchGeneration)return;
    const {value,path,key}=stack.pop();const complex=value!==null&&typeof value==='object'&&!isLosslessNumber(value);
    if(String(key).toLocaleLowerCase().includes(query)||(!complex&&String(isLosslessNumber(value)?value.value:value).toLocaleLowerCase().includes(query)))matches.push(path);
    if(complex){const keys=Object.keys(value);for(let i=keys.length-1;i>=0;i--){const child=Array.isArray(value)?Number(keys[i]):keys[i];stack.push({value:value[child],path:[...path,child],key:child});}}
    if(++visited%2000===0)await new Promise(resolve=>{const channel=new MessageChannel();channel.port1.onmessage=()=>{channel.port1.close();channel.port2.close();resolve();};channel.port2.postMessage(null);});
  }
  if(generation!==searchGeneration)return;
  searchResults=matches;searchIndex=0;$('#search-count').textContent=matches.length?'1 / '+matches.length:'无匹配';$('#search-prev').disabled=!matches.length;$('#search-next').disabled=!matches.length;
  if(matches.length)navigateMatch();
}
$('#tree-search').oninput=()=>{++searchGeneration;clearTimeout(searchTimer);searchTimer=setTimeout(runSearch,180);};
$('#search-prev').onclick=()=>navigateMatch(-1);$('#search-next').onclick=()=>navigateMatch(1);
$('#tree-search').onkeydown=event=>{if(event.key==='Enter'){event.preventDefault();navigateMatch(event.shiftKey?-1:1);}};

window.jsonTool={input,output,refresh,operate,setMode,runSearch,resizeSplit,get analysis(){return analysis;},get outputText(){return outputText;},destroy(){clearTimeout(timer);input.destroy();output.destroy();}};
installControls();refresh();send('ready',true);
