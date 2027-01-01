import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parse as parseYAML} from 'yaml';
import {JSDOM} from 'jsdom';
import {analyzeJSON,transformJSON,encodeJSON,toYAML,toXML,jsonPath,generateTypes} from './json-core.js';

test('strict validation reports location, rejects comments/trailing commas and duplicate keys',()=>{
  assert.equal(analyzeJSON('{"name":"value"}').valid,true);
  const missing=analyzeJSON('{\n  "a": 1\n  "b": 2\n}');
  assert.equal(missing.valid,false);assert.equal(missing.errors[0].line,3);assert.match(missing.errors[0].message,/逗号/);
  for(const text of ['{"a":1,}','[1,]','{"a":/*x*/1}','{"a":1,"a":2}','{"x":"unterminated'])assert.equal(analyzeJSON(text).valid,false,text);
  assert.equal(analyzeJSON('   ').empty,true);
});
test('formatting, minifying and sorting preserve large integers, decimals, arrays and string spaces',()=>{
  const input='{"z":900719925474099312345,"a":{"z":1.0000000000000000001,"b":" a b "},"list":[2,1]}';
  const formatted=transformJSON(input,'format',4);assert.ok(formatted.includes('\n    "z"'));
  const compressed=transformJSON(formatted,'minify');assert.equal(compressed,input);
  const sorted=transformJSON(input,'sort',2);assert.ok(sorted.indexOf('"a"')<sorted.indexOf('"z"'));
  assert.ok(sorted.includes('900719925474099312345'));assert.ok(sorted.includes('1.0000000000000000001'));
  assert.ok(sorted.includes('" a b "'));assert.ok(sorted.includes('[\n    2,\n    1\n  ]'));
  const proto=transformJSON('{"__proto__":{"safe":true},"x":1}','sort');assert.ok(proto.includes('"__proto__"'));assert.equal({}.safe,undefined);
});
test('escape and unescape decode one layer without modifying Unicode or line breaks',()=>{
  const text='{"key":"你好\\n世界","url":"https://example.com"}\n';
  const escaped=transformJSON(text,'escape');assert.equal(transformJSON(escaped,'unescape'),text);
  assert.equal(transformJSON(escaped.slice(1,-1),'unescape'),text);
  assert.throws(()=>transformJSON('{"a":1}','unescape'));
});
test('statistics and JSONPath handle Unicode keys, quotes and array indices',()=>{
  const result=analyzeJSON('{"a":[1,true,null],"b":{"x":"你好"}}');
  assert.equal(result.nodes,7);assert.equal(result.bytes,Buffer.byteLength('{"a":[1,true,null],"b":{"x":"你好"}}'));
  assert.equal(jsonPath(['a.b','quote"',2]),'$["a.b"]["quote\\\""][2]');
});
test('YAML output is valid and preserves nested arrays, special keys and numeric precision',()=>{
  const source='{"true":[{"a":1},[],{}],"text":"line\\nnext","big":900719925474099312345,"date":"2026-10-26"}';
  const yaml=toYAML(analyzeJSON(source).value,4),result=parseYAML(yaml,{intAsBigInt:true});
  assert.equal(result.big,900719925474099312345n);assert.equal(result.date,'2026-10-26');assert.equal(result.text,'line\nnext');assert.equal(result.true[0].a,1n);assert.deepEqual(result.true.slice(1),[[],{}]);
});
test('XML preserves arbitrary property names and types, escapes text, rejects invalid control chars',()=>{
  const xml=toXML(analyzeJSON('{"a b":"<&\\\"","list":[null,true,2]}').value);
  const dom=new JSDOM('',{contentType:'text/html'});const parsed=new dom.window.DOMParser().parseFromString(xml,'application/xml');
  assert.equal(parsed.querySelector('parsererror'),null);assert.equal(parsed.querySelector('property').getAttribute('name'),'a b');assert.equal(parsed.querySelector('string').textContent,'<&"');assert.equal(parsed.querySelectorAll('item').length,3);
  assert.throws(()=>toXML(analyzeJSON('"\\u0000"').value),/XML 1.0/);dom.window.close();
});
test('TypeScript merges array objects into optional fields and supports unions and quoted keys',()=>{
  const value=analyzeJSON('{"items":[{"id":1,"user-name":"a"},{"id":2,"active":true}],"mixed":[1,"x",null]}').value;
  const code=generateTypes(value,'typescript','ApiResult');
  assert.match(code,/export interface ApiResult/);assert.match(code,/"user-name"\?: string/);assert.match(code,/active\?: boolean/);assert.match(code,/id: number/);assert.match(code,/mixed: \(number \| string \| null\)\[\]/);
});
test('Java entities handle reserved/invalid names, collision and big numeric types without dependencies',()=>{
  const value=analyzeJSON('{"class":true,"a-b":1,"a_b":2,"big":900719925474099312345,"price":0.1234567890123456789,"rows":[{"id":1}]}').value;
  const code=generateTypes(value,'java','Result');
  assert.match(code,/public class Result/);assert.match(code,/Boolean classValue/);assert.match(code,/Long a_b;/);assert.match(code,/Long a_b2;/);assert.match(code,/BigInteger big/);assert.match(code,/BigDecimal price/);assert.match(code,/public static class ResultRowsItem/);assert.ok(!code.includes('@JsonProperty'));
});
test('invalid conversion does not manufacture a result and top-level primitive JSON is supported',()=>{
  assert.throws(()=>transformJSON('{"a":','format'));for(const text of ['null','false','42','"text"','[]','{}']){const result=analyzeJSON(text);assert.equal(result.valid,true);assert.equal(encodeJSON(result.value,0),text);assert.ok(toYAML(result.value));assert.ok(toXML(result.value));assert.ok(generateTypes(result.value));}
});
