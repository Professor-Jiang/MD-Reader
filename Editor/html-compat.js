import { Mark, Node, getSchema } from '@tiptap/core';
import DOMPurify from 'dompurify';
import { DOMParser as SchemaParser, DOMSerializer } from '@tiptap/pm/model';

const inlineTags = new Set(['u','span','font','kbd','sup','sub','mark','small','abbr','samp','var','bdi','bdo','time','cite','q','ins','del']);
const blockTags = new Set(['div','section','article','aside','main','header','footer','figure','figcaption','details','summary','center','table','p','ul','ol','li','pre','blockquote','h1','h2','h3','h4','h5','h6','hr']);
const voidTags = new Set(['img','br','hr','input','wbr','source']);
function fragment(src) {
  const opening = src.match(/^<([a-z][\w:-]*)\b[^>]*>/i);
  if (!opening) return null;
  const tag = opening[1].toLowerCase();
  if (voidTags.has(tag) || /\/>$/.test(opening[0])) return {tag,open:opening[0],close:'',inner:'',raw:opening[0]};
  const pattern = new RegExp('<\\/?' + tag + '\\b[^>]*>', 'gi'); pattern.lastIndex = opening[0].length;
  let depth=1,match;
  while ((match=pattern.exec(src))) {
    if (/^<\//.test(match[0])) depth--; else if (!/\/>$/.test(match[0])) depth++;
    if (!depth) return {tag,open:opening[0],close:match[0],inner:src.slice(opening[0].length,match.index),raw:src.slice(0,pattern.lastIndex)};
  }
  return null;
}
function safeAttributes(open) {
  const element = new DOMParser().parseFromString(open,'text/html').body.firstElementChild;
  const attrs={};
  if (!element) return attrs;
  if(element.getAttribute('title')) attrs.title=element.getAttribute('title');
  const style=document.createElement('span').style;
  for(const key of ['color','background-color','font-weight','font-style','text-decoration','vertical-align','text-align']) {
    const value=element.style.getPropertyValue(key);
    if(value && !/url\(|expression|[<>]/i.test(value)) style.setProperty(key,value);
  }
  const color=element.getAttribute('color'); if(color && !/url\(|[<>]/i.test(color)) style.color=color;
  if(style.cssText) attrs.style=style.cssText;
  return attrs;
}
export function htmlCompatibility(getExtensions) {
  let cachedSchema;
  const schema=()=>cachedSchema ||= getSchema(getExtensions());
  function normalizeHTMLMarks(node){
    const htmlMarks=(node.marks||[]).filter(mark=>mark.type==='htmlStyle');
    if(htmlMarks.length>1)node.marks=[...(node.marks||[]).filter(mark=>mark.type!=='htmlStyle'),{type:'htmlStyle',attrs:{layers:htmlMarks.flatMap(mark=>mark.attrs.layers||[mark.attrs])}}];
    node.content?.forEach(normalizeHTMLMarks);return node;
  }
  function parseHTML(html){const body=new DOMParser().parseFromString(html,'text/html').body;return normalizeHTMLMarks(SchemaParser.fromSchema(schema()).parse(body).toJSON());}
  function serializeHTML(content){const holder=document.createElement('div');const doc=schema().nodeFromJSON({type:'doc',content});holder.append(DOMSerializer.fromSchema(schema()).serializeFragment(doc.content,{document}));return holder.innerHTML;}
  const HTMLStyle = Mark.create({
    name:'htmlStyle', priority:1100, excludes:'', inclusive:false,
    addAttributes(){return {tag:{default:'span'},open:{default:'<span>'},close:{default:'</span>'},layers:{default:null}};},
    parseHTML(){return [...inlineTags].map(tag=>({tag,getAttrs:el=>({tag,open:el.outerHTML.match(/^<[^>]+>/)?.[0]||'<'+tag+'>',close:'</'+tag+'>'})}));},
    renderHTML({mark}){let output=0;for(const layer of [...(mark.attrs.layers||[mark.attrs])].reverse())output=[inlineTags.has(layer.tag)?layer.tag:'span',safeAttributes(layer.open),output];return output;},
    parseMarkdown(token,helpers){
      const layer={tag:token.tag,open:token.open,close:token.close};
      return helpers.parseInline(token.tokens||[]).map(node=>{
        const previous=(node.marks||[]).filter(mark=>mark.type==='htmlStyle');
        const layers=[layer,...previous.flatMap(mark=>mark.attrs.layers||[mark.attrs])];
        return {...node,marks:[...(node.marks||[]).filter(mark=>mark.type!=='htmlStyle'),{type:'htmlStyle',attrs:{layers}}]};
      });
    },
    renderMarkdown(node,helpers){const layers=node.attrs.layers||[node.attrs];return layers.map(layer=>layer.open).join('')+helpers.renderChildren(node)+[...layers].reverse().map(layer=>layer.close).join('');},
    markdownTokenizer:{
      name:'htmlStyle',level:'inline',start(src){const match=/<[a-z][\w:-]*\b/i.exec(src);return match?.index;},
      tokenize(src,_tokens,lexer){const part=fragment(src);if(!part||!part.close||blockTags.has(part.tag)||voidTags.has(part.tag)||['strong','em','b','i','code','s','strike','script','style','iframe','object','embed','form','textarea','button','html','body','head'].includes(part.tag)||(part.tag==='a'&&/\bhref\s*=/i.test(part.open)))return;return {type:'htmlStyle',...part,tokens:lexer.inlineTokens(part.inner)};},
    },
  });
  const HTMLBlock = Node.create({
    name:'preservedHTML',group:'block',content:'block+',isolating:true,defining:true,
    addAttributes(){return {raw:{default:''},original:{default:''},open:{default:''},close:{default:''}};},
    parseHTML(){return [{tag:'div[data-preserved-html]'}];},
    renderHTML({node}){return ['div',{...safeAttributes(node.attrs.open),'data-preserved-html':'true',class:'preserved-html'},0];},
    parseMarkdown(token,helpers){
      const part=fragment(token.raw);
      const wrap=part && !['table','pre','p','ul','ol','blockquote','h1','h2','h3','h4','h5','h6','hr','img'].includes(part.tag) && part.close && !token.raw.slice(part.raw.length).trim();
      const html=wrap?part.inner:token.raw;
      const clean=DOMPurify.sanitize(html,{FORBID_TAGS:['script','style','iframe','object','form','input','textarea','button']});
      const json=parseHTML(clean);
      const content=json.content?.length?json.content:[{type:'paragraph'}];
      return helpers.createNode('preservedHTML',{raw:token.raw,original:JSON.stringify(content),open:wrap?part.open:'',close:wrap?part.close:''},content);
    },
    renderMarkdown(node){
      if(JSON.stringify(node.content)===node.attrs.original)return node.attrs.raw;
      return node.attrs.open+serializeHTML(node.content)+node.attrs.close;
    },
    markdownTokenizer:{
      name:'preservedHTML',level:'block',start(src){return src.search(/^<(?:div|section|article|aside|main|header|footer|figure|figcaption|details|summary|center|table|p|ul|ol|li|pre|blockquote|h[1-6]|[\w]+-[\w-]+)\b/im);},
      tokenize(src){const part=fragment(src);if(!part||(!blockTags.has(part.tag)&&!part.tag.includes('-')))return;if(!part.close)return;return {type:'preservedHTML',raw:part.raw};},
    },
  });
  const RawInline = Node.create({
    name:'preservedInline',group:'inline',inline:true,atom:true,
    addAttributes(){return {raw:{default:''}};},
    parseHTML(){return [{tag:'span[data-preserved-inline]'}];},
    renderHTML({node}){return ['span',{'data-preserved-inline':'true'},node.attrs.raw];},
    addNodeView(){return ({node})=>{const dom=document.createElement('span');dom.className='preserved-inline';dom.contentEditable='false';dom.innerHTML=DOMPurify.sanitize(node.attrs.raw,{FORBID_TAGS:['style','input','textarea','button','form']});if(!dom.hasChildNodes())dom.textContent='〔HTML 注释〕';return {dom,ignoreMutation:()=>true};};},
    parseMarkdown(token,helpers){return helpers.createNode('preservedInline',{raw:token.raw});},
    renderMarkdown(node){return node.attrs.raw;},
    markdownTokenizer:{name:'preservedInline',level:'inline',start(src){const match=/<!--|<(?:img|br|wbr|script|style|iframe)\b/i.exec(src);return match?.index;},tokenize(src){const comment=src.match(/^<!--[\s\S]*?-->/);if(comment)return {type:'preservedInline',raw:comment[0]};const part=fragment(src);if(part&&['img','br','wbr','script','style','iframe'].includes(part.tag))return {type:'preservedInline',raw:part.raw};}},
  });
  const RawMarkdown = Node.create({
    name:'preservedMarkdown',group:'block',atom:true,
    addAttributes(){return {raw:{default:''},kind:{default:'特殊内容'}};},
    parseHTML(){return [{tag:'div[data-preserved-markdown]'}];},
    renderHTML({node}){return ['div',{'data-preserved-markdown':'true'},node.attrs.raw];},
    addNodeView(){return ({node,editor,getPos})=>{
      let current=node;const dom=document.createElement('div');dom.className='preserved-markdown';dom.contentEditable='false';
      const label=document.createElement('span'),pre=document.createElement('pre'),edit=document.createElement('button'),input=document.createElement('textarea');input.hidden=true;
      function update(){label.textContent=current.attrs.kind+' · 保留原格式';pre.textContent=current.attrs.raw;}
      function saveInput(){const pos=getPos();if(typeof pos==='number')editor.view.dispatch(editor.state.tr.setNodeMarkup(pos,undefined,{...current.attrs,raw:input.value}));}
      input.oninput=event=>{if(!event.isComposing)saveInput();};input.oncompositionend=saveInput;
      edit.textContent='编辑此段';edit.onclick=()=>{if(input.hidden){editor.options.onRequestEdit?.();input.value=current.attrs.raw;input.hidden=false;pre.hidden=true;edit.textContent='完成';input.focus();}else{editor.options.onRequestEdit?.();const pos=getPos();if(typeof pos==='number')editor.view.dispatch(editor.state.tr.setNodeMarkup(pos,undefined,{...current.attrs,raw:input.value}));input.hidden=true;pre.hidden=false;edit.textContent='编辑此段';}};
      dom.append(label,edit,pre,input);update();return {dom,stopEvent:()=>true,ignoreMutation:()=>true,update(node){if(node.type!==current.type)return false;current=node;update();return true;}};
    };},
    parseMarkdown(token,helpers){return helpers.createNode('preservedMarkdown',{raw:token.raw,kind:token.kind});},
    renderMarkdown(node){return node.attrs.raw;},
    markdownTokenizer:{name:'preservedMarkdown',level:'block',start(src){return src.search(/^(?:---[ \t]*\r?$|\$\$[ \t]*\r?$|\[\^[^\]]+\]:)/m);},tokenize(src){
      const yaml=src.match(/^---[ \t]*\r?\n[\s\S]*?\r?\n(?:---|\.\.\.)[ \t]*(?:\r?\n|$)/);if(yaml&&/^[\w\u0080-\uffff][^\n]*:/m.test(yaml[0]))return {type:'preservedMarkdown',raw:yaml[0],kind:'文档属性'};
      const math=src.match(/^\$\$[ \t]*\r?\n[\s\S]*?\r?\n\$\$[ \t]*(?:\r?\n|$)/);if(math)return {type:'preservedMarkdown',raw:math[0],kind:'公式'};
      const note=src.match(/^\[\^[^\]]+\]:[^\n]*(?:\n(?:[ \t]{2,}[^\n]*|(?=\n)))*/);if(note)return {type:'preservedMarkdown',raw:note[0],kind:'脚注定义'};
    }},
  });
  return [HTMLStyle,HTMLBlock,RawInline,RawMarkdown];
}
