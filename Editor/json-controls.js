// Small local SVG set: consistent 15px strokes, no font or network dependency.
const paths={
 format:'M4 3H2v6h2M20 3h2v6h-2M4 15H2v6h2M20 15h2v6h-2M8 6h8M8 12h8M8 18h8',
 minify:'m8 5 4 4 4-4M12 9V2m-4 17 4-4 4 4m-4-4v7M3 12h18',
 sort:'M4 5h10M4 10h7M4 15h4M17 4v16m-3-3 3 3 3-3',
 escape:'m8 6-6 6 6 6m8-12 6 6-6 6M10 20l4-16',
 unescape:'M8 6 2 12l6 6m8-12 6 6-6 6M9 12h6',
 folder:'M3 6h6l2 2h10v12H3ZM3 6V4h6l2 2',
 paste:'M9 5H5v16h14V5h-4M9 3h6v4H9Z',
 clear:'M4 6h16M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7m4-7v7',
 copy:'M9 9h12v12H9ZM15 9V3H3v12h6',
 export:'M12 16V3m-4 4 4-4 4 4M4 14v7h16v-7',
 expand:'M8 3H3v5m13-5h5v5M3 16v5h5m13-5v5h-5',
 tree:'M12 3v6M5 9h14M5 9v6m14-6v6M2 15h6v6H2Zm14 0h6v6h-6ZM9 1h6v4H9Z',
 convert:'M3 7h17m-4-4 4 4-4 4M21 17H4m4-4-4 4 4 4',
 collapse:'m6 8 6-5 6 5M6 16l6 5 6-5M4 12h16',
 down:'m6 9 6 6 6-6',
 preview:'M8 4H4v16h4m8-16h4v16h-4M10 9l-3 3 3 3m4-6 3 3-3 3'
};
export function icon(name){const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 24 24');svg.setAttribute('aria-hidden','true');const path=document.createElementNS(svg.namespaceURI,'path');path.setAttribute('d',paths[name]||paths.preview);svg.append(path);return svg;}
export function decorateButton(button,name){if(button&&!button.querySelector('svg'))button.prepend(icon(name));}
export function installControls(){
 for(const [selector,name] of [['[data-action=format]','format'],['[data-action=minify]','minify'],['[data-action=sort]','sort'],['[data-action=escape]','escape'],['[data-action=unescape]','unescape'],['#open-file','folder'],['#paste','paste'],['#clear','clear'],['#copy-output','copy'],['#export-output','export'],['#focus-tree','expand'],['#tree-tab','tree'],['#convert-tab','convert'],['#collapse-tree','collapse']])decorateButton(document.querySelector(selector),name);
 let currentMenu=null,currentTrigger=null;
 function close(restore=false){currentMenu?.remove();if(currentTrigger){currentTrigger.setAttribute('aria-expanded','false');if(restore)currentTrigger.focus();}currentMenu=null;currentTrigger=null;}
 for(const select of document.querySelectorAll('select')){
   select.classList.add('select-source');select.tabIndex=-1;select.setAttribute('aria-hidden','true');
   const trigger=document.createElement('button');trigger.type='button';trigger.className='menu-trigger';trigger.id=select.id+'-menu';trigger.setAttribute('aria-haspopup','listbox');trigger.setAttribute('aria-expanded','false');trigger.title=select.getAttribute('aria-label')||'';select.after(trigger);
   function sync(){const label=select.selectedOptions[0]?.textContent||'';trigger.replaceChildren(document.createTextNode(label));const arrow=icon('down');arrow.classList.add('chevron');trigger.append(arrow);trigger.setAttribute('aria-label',(select.getAttribute('aria-label')||'')+'：'+label);}
   select.addEventListener('change',sync);sync();
   function open(){
     if(currentTrigger===trigger){close();return;}close();
     const menu=document.createElement('div');menu.className='popover';menu.id=select.id+'-options';menu.setAttribute('role','listbox');menu.setAttribute('aria-label',trigger.title);trigger.setAttribute('aria-controls',menu.id);trigger.setAttribute('aria-expanded','true');currentMenu=menu;currentTrigger=trigger;
     for(const option of select.options){const button=document.createElement('button');button.type='button';button.textContent=option.textContent;button.setAttribute('role','option');button.setAttribute('aria-selected',String(select.value===option.value));button.onclick=()=>{select.value=option.value;select.dispatchEvent(new Event('change',{bubbles:true}));sync();close(true);};menu.append(button);}
     document.body.append(menu);const rect=trigger.getBoundingClientRect();menu.style.left=Math.max(8,Math.min(rect.left,innerWidth-menu.offsetWidth-8))+'px';menu.style.top=(rect.bottom+menu.offsetHeight+8<innerHeight?rect.bottom+5:Math.max(8,rect.top-menu.offsetHeight-5))+'px';
     (menu.querySelector('[aria-selected=true]')||menu.firstElementChild)?.focus();
     menu.onkeydown=event=>{const buttons=[...menu.querySelectorAll('button')],index=buttons.indexOf(document.activeElement);if(['ArrowDown','ArrowUp','Home','End'].includes(event.key)){event.preventDefault();buttons[event.key==='Home'?0:event.key==='End'?buttons.length-1:(index+(event.key==='ArrowDown'?1:-1)+buttons.length)%buttons.length].focus();}};
   }
   trigger.onclick=event=>{event.preventDefault();open();};trigger.onkeydown=event=>{if(event.key==='ArrowDown'){event.preventDefault();open();}};
 }
 document.addEventListener('pointerdown',event=>{if(currentMenu&&!currentMenu.contains(event.target)&&!currentTrigger.contains(event.target))close();});
 document.addEventListener('keydown',event=>{if(event.key==='Escape'&&currentMenu){event.preventDefault();close(true);}else if(event.key==='Tab')close();});
 window.addEventListener('resize',()=>close());
}
