import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {JSDOM} from 'jsdom';
const source=readFileSync(new URL('./appearance.js',import.meta.url),'utf8').replace('export function','function');
function environment(dark=false){
 const dom=new JSDOM('<html><body><textarea>未保存的草稿</textarea></body></html>',{runScripts:'outside-only'}),win=dom.window;
 const media={matches:dark,addEventListener(_,listener){this.listener=listener;}};
 win.matchMedia=()=>media;win.eval(source);return{dom,win,media};
}
test('system mode tracks OS appearance changes without touching draft or selection',()=>{
 const{dom,win,media}=environment(true);const input=win.document.querySelector('textarea');input.focus();input.setSelectionRange(2,4);
 win.installAppearance('json');assert.equal(win.document.body.dataset.appearance,'dark');
 media.matches=false;media.listener();assert.equal(win.document.body.dataset.appearance,'light');
 assert.equal(input.value,'未保存的草稿');assert.equal(input.selectionStart,2);assert.equal(input.selectionEnd,4);dom.window.close();
});
test('explicit light and dark override opposite OS appearance; reset resumes system tracking',()=>{
 const{dom,win,media}=environment(true);win.installAppearance('json');
 win.applyAppPreferences({appearance:'light',accent:'gray'});assert.equal(win.document.body.dataset.appearance,'light');assert.equal(win.document.documentElement.style.getPropertyValue('--accent'),'#6e7582');
 media.matches=false;win.applyAppPreferences({appearance:'dark',accent:'green'});media.listener();assert.equal(win.document.body.dataset.appearance,'dark');assert.equal(win.document.documentElement.style.getPropertyValue('--accent'),'#9ccbb0');
 win.applyAppPreferences({appearance:'system'});assert.equal(win.document.body.dataset.appearance,'light');dom.window.close();
});
test('document preferences apply bounded typography and independent code background without changing content',()=>{
 const{dom,win}=environment(false);let codeTheme;win.setCodeTheme=value=>codeTheme=value;win.installAppearance('markdown');
 win.applyAppPreferences({appearance:'dark',accent:'green',fontSize:18,contentWidth:1040,codeTheme:'light'});
 assert.equal(codeTheme,'light');assert.equal(win.document.documentElement.style.getPropertyValue('--body-size'),'18px');assert.equal(win.document.documentElement.style.getPropertyValue('--content-width'),'1040px');
 win.applyAppPreferences({fontSize:100,contentWidth:2000});assert.equal(win.document.documentElement.style.getPropertyValue('--body-size'),'20px');assert.equal(win.document.documentElement.style.getPropertyValue('--content-width'),'800px');
 assert.equal(win.document.querySelector('textarea').value,'未保存的草稿');dom.window.close();
});

test('sepia stays warm in dark OS mode and changing back restores the original palette without touching drafts',()=>{
 const{dom,win,media}=environment(true);win.installAppearance('json');
 win.applyAppPreferences({appearance:'sepia'});
 assert.equal(win.document.body.dataset.appearance,'light');
 assert.equal(win.document.documentElement.style.getPropertyValue('--paper'),'#f7f1e3');
 assert.equal(win.document.documentElement.style.getPropertyValue('--canvas'),'#efe8d8');
 media.listener();assert.equal(win.document.documentElement.style.getPropertyValue('--paper'),'#f7f1e3');
 win.applyAppPreferences({appearance:'system'});assert.equal(win.document.body.dataset.appearance,'dark');
 win.applyAppPreferences({appearance:'light'});assert.equal(win.document.documentElement.style.getPropertyValue('--paper'),'#ffffff');
 assert.equal(win.document.querySelector('textarea').value,'未保存的草稿');dom.window.close();
});
