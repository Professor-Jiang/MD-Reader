import { parseTree, printParseErrorCode } from 'jsonc-parser';
import { parse, stringify, isLosslessNumber } from 'lossless-json';

const errorMessages={InvalidSymbol:'无效字符',InvalidNumberFormat:'数字格式错误',PropertyNameExpected:'缺少双引号包围的键名',ValueExpected:'缺少值',ColonExpected:'键名后缺少冒号',CommaExpected:'缺少逗号',CloseBraceExpected:'缺少右花括号 }',CloseBracketExpected:'缺少右方括号 ]',EndOfFileExpected:'JSON 结束后还有多余内容',InvalidCommentToken:'标准 JSON 不允许注释',UnexpectedEndOfComment:'注释未结束',UnexpectedEndOfString:'字符串缺少结束引号',UnexpectedEndOfNumber:'数字不完整',InvalidUnicode:'Unicode 转义错误',InvalidEscapeCharacter:'无效的转义字符',InvalidCharacter:'无效字符'};
export const encodeJSON=(value,indent=2)=>stringify(value,undefined,indent);
export function location(text,offset){const start=text.slice(0,Math.max(0,offset));const lines=start.split('\n');return {line:lines.length,column:lines.at(-1).length+1};}
export function analyzeJSON(text){
  const bytes=new TextEncoder().encode(text).length;
  if(!text.trim())return {valid:false,empty:true,errors:[],bytes,nodes:0};
  const issues=[];
  try {
    const ast=parseTree(text,issues,{allowTrailingComma:false,disallowComments:true,allowEmptyContent:false});
    const errors=issues.map(issue=>({offset:issue.offset,length:Math.max(1,issue.length),message:errorMessages[printParseErrorCode(issue.error)]||'JSON 格式错误',...location(text,issue.offset)}));
    if(errors.length)return {valid:false,errors,bytes,nodes:0};
    let nodes=0;
    function visit(node){
      if(!node)return;
      if(node.type==='object'){
        nodes++;const keys=new Set();
        for(const property of node.children||[]){const key=property.children?.[0];if(keys.has(key.value))errors.push({offset:key.offset,length:key.length,message:'重复的键 '+JSON.stringify(key.value)+'，请先修正以避免覆盖',...location(text,key.offset)});keys.add(key.value);visit(property.children?.[1]);}
      }else if(node.type==='array'){nodes++;node.children?.forEach(visit);}else nodes++;
    }
    visit(ast);
    if(errors.length)return {valid:false,errors,bytes,nodes:0};
    return {valid:true,errors:[],value:parse(text),bytes,nodes};
  }catch(error){return {valid:false,errors:[{offset:0,length:1,line:1,column:1,message:'无法解析 JSON：'+error.message}],bytes,nodes:0};}
}
export function sortKeys(value){
  if(Array.isArray(value))return value.map(sortKeys);
  if(value && typeof value==='object'&&!isLosslessNumber(value))return Object.fromEntries(Object.keys(value).sort().map(key=>[key,sortKeys(value[key])]));
  return value;
}
export function unescapeJSON(text){
  let value;
  try{value=JSON.parse(text);}catch{value=JSON.parse('"'+text.replace(/\r/g,'\\r').replace(/\n/g,'\\n')+'"');}
  if(typeof value!=='string')throw new Error('去转义需要 JSON 字符串或带反斜杠的文本');
  return value;
}
export const jsonPath=(segments)=>'$'+segments.map(key=>typeof key==='number'?'['+key+']':'['+JSON.stringify(key)+']').join('');
function scalar(value){return value===null||typeof value!=='object'||isLosslessNumber(value);}
function quoted(value){return JSON.stringify(value).replace(/[\u0085\u2028\u2029]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0'));}
function atom(value){return isLosslessNumber(value)?value.value:typeof value==='string'?quoted(value):String(value);}
export function toYAML(value,indent=2){
  function emit(value,depth){
    const pad=' '.repeat(depth*indent);
    if(scalar(value))return pad+atom(value);
    const items=Array.isArray(value)?value.map((v,i)=>[i,v]):Object.entries(value);
    if(!items.length)return pad+(Array.isArray(value)?'[]':'{}');
    return items.map(([key,item])=>{
      const prefix=pad+(Array.isArray(value)?'-':quoted(key)+':');
      if(scalar(item))return prefix+' '+atom(item);
      if(!Object.keys(item).length)return prefix+' '+(Array.isArray(item)?'[]':'{}');
      return prefix+'\n'+emit(item,depth+1);
    }).join('\n');
  }
  return emit(value,0)+'\n';
}
function xmlText(value){
  const text=String(value);
  for(const char of text){const cp=char.codePointAt(0);if((cp<32&&![9,10,13].includes(cp))||(cp>=0xd800&&cp<=0xdfff)||cp===0xfffe||cp===0xffff)throw new Error('XML 1.0 无法表示字符 U+'+cp.toString(16).toUpperCase().padStart(4,'0'));}
  return text.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;').replace(/'/g,'&apos;').replace(/\r/g,'&#13;');
}
export function toXML(value,indent=2){
  const tab=depth=>' '.repeat(depth*indent);
  function emit(value,depth){
    const pad=tab(depth);
    if(value===null)return pad+'<null/>';
    if(scalar(value)){const type=isLosslessNumber(value)?'number':typeof value;return pad+'<'+type+'>'+xmlText(isLosslessNumber(value)?value.value:value)+'</'+type+'>';}
    const array=Array.isArray(value),tag=array?'array':'object';
    const children=(array?value.map((v,i)=>[i,v]):Object.entries(value)).map(([key,item])=>tab(depth+1)+(array?'<item>':'<property name="'+xmlText(key).replace(/\n/g,'&#10;').replace(/\t/g,'&#9;')+'">')+'\n'+emit(item,depth+2)+'\n'+tab(depth+1)+(array?'</item>':'</property>')).join('\n');
    return pad+'<'+tag+'>'+ (children?'\n'+children+'\n'+pad:'')+'</'+tag+'>';
  }
  return '<?xml version="1.0" encoding="UTF-8"?>\n<json>\n'+emit(value,1)+'\n</json>\n';
}
function className(name){let result=String(name||'Root').split(/[^a-zA-Z0-9]+/).filter(Boolean).map(v=>v[0].toUpperCase()+v.slice(1)).join('')||'Root';if(!/^[A-Za-z]/.test(result))result='Root'+result;return result;}
const javaReserved=new Set('abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new package private protected public return short static strictfp super switch synchronized this throw throws transient try void volatile while true false null record var yield'.split(' '));
export function generateTypes(value,language='typescript',name='Root'){
  const definitions=[],used=new Set(),baseName=className(name),rootName=language==='java'&&['String','Object','List','Long','Boolean','BigInteger','BigDecimal'].includes(baseName)?baseName+'Entity':baseName;
  const allocate=hint=>{let base=className(hint),next=base,i=2;while(used.has(next))next=base+i++;used.add(next);return next;};
  function infer(samples,hint){
    const types=[];
    const add=type=>{if(!types.includes(type))types.push(type);};
    const objects=samples.filter(v=>v!==null&&typeof v==='object'&&!Array.isArray(v)&&!isLosslessNumber(v));
    if(objects.length){
      const type=allocate(hint),definition={name:type,fields:[]};definitions.push(definition);
      const keys=[...new Set(objects.flatMap(Object.keys))],fieldNames=new Set();
      for(const key of keys){
        const present=objects.filter(v=>Object.prototype.hasOwnProperty.call(v,key));
        const child=infer(present.map(v=>v[key]),type+className(key));
        let field=key.replace(/[^a-zA-Z0-9_$]/g,'_');if(!/^[A-Za-z_$]/.test(field))field='_'+field;if(javaReserved.has(field))field+='Value';
        let unique=field,suffix=2;while(fieldNames.has(unique))unique=field+suffix++;fieldNames.add(unique);
        definition.fields.push({key,field:unique,type:child,optional:present.length<objects.length});
      }
      add(type);
    }
    const arrays=samples.filter(Array.isArray);
    if(arrays.length){const items=arrays.flat();const element=items.length?infer(items,hint+'Item'):(language==='java'?'Object':'unknown');add(language==='java'?'List<'+element+'>':(element.includes(' | ')?'('+element+')':element)+'[]');}
    for(const sample of samples){
      if(sample===null){if(language!=='java')add('null');continue;}
      if(isLosslessNumber(sample)){
        if(language!=='java')add('number');
        else if(/[.eE]/.test(sample.value))add('BigDecimal');
        else {const number=BigInt(sample.value);add(number>=-9223372036854775808n&&number<=9223372036854775807n?'Long':'BigInteger');}
      }else if(typeof sample==='string')add(language==='java'?'String':'string');
      else if(typeof sample==='boolean')add(language==='java'?'Boolean':'boolean');
    }
    if(language==='java'){const significant=types.filter(v=>v!=='Object');if(significant.every(v=>['Long','BigInteger','BigDecimal'].includes(v))&&significant.length>1)return significant.includes('BigDecimal')?'BigDecimal':'BigInteger';return types.length===1?types[0]:'Object';}
    return types.join(' | ')||'unknown';
  }
  const root=infer([value],rootName);
  if(language==='java'){
    const render=(definition,nested)=>['  '.repeat(nested)+'public '+(nested?'static ':'')+'class '+definition.name+' {',...definition.fields.flatMap(field=>{
      const pad='  '.repeat(nested+1),lines=[];
      if(field.key!==field.field)lines.push(pad+'// JSON key: '+quoted(field.key));
      lines.push(pad+'public '+field.type+' '+field.field+';');return lines;
    }), '  '.repeat(nested)+'}'].join('\n');
    const main=definitions.find(v=>v.name===rootName);
    const imports='import java.util.List;\nimport java.math.BigInteger;\nimport java.math.BigDecimal;\n\n';
    if(main){const own=render(main,0);return imports+own.slice(0,-1)+(definitions.filter(v=>v!==main).map(v=>'\n'+render(v,1)+'\n').join(''))+'}\n';}
    const holder=allocate(rootName+'Entity');return imports+'public class '+holder+' {\n  public '+root+' value;\n'+definitions.map(v=>render(v,1)).join('\n\n')+'\n}\n';
  }
  const declarations=definitions.map(definition=>'export interface '+definition.name+' {\n'+definition.fields.map(field=>'  '+(/^[A-Za-z_$][\w$]*$/.test(field.key)?field.key:quoted(field.key))+(field.optional?'?':'')+': '+field.type+';').join('\n')+'\n}').join('\n\n');
  return (definitions.some(v=>v.name===rootName&&root===rootName)?'':'export type '+rootName+' = '+root+';\n\n')+declarations+'\n';
}
export function transformJSON(text,operation,indent=2){
  if(operation==='escape')return JSON.stringify(text);
  if(operation==='unescape')return unescapeJSON(text);
  const result=analyzeJSON(text);if(!result.valid)throw new Error(result.empty?'请先输入 JSON':result.errors[0].message);
  return encodeJSON(operation==='sort'?sortKeys(result.value):result.value,operation==='minify'?0:indent);
}
