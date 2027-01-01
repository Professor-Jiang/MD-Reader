// Shared native preferences, applied without reloading either editor or its draft.
export function installAppearance(kind){
  let preferences=window.marknotePreferences||{};
  const system=window.matchMedia?window.matchMedia('(prefers-color-scheme: dark)'):{matches:false,addEventListener(){}};
  function apply(){
    const sepia=preferences.appearance==='sepia';
    const dark=!sepia&&(preferences.appearance==='dark'||(preferences.appearance!=='light'&&system.matches));
    const root=document.documentElement;
    root.style.colorScheme=dark?'dark':'light';
    const palette=dark?{'--paper':'#1a1c24','--canvas':'#222530','--ink':'#dce0eb','--muted':'#949aaa','--line':'#343846','--soft':'#242735','--selection':'#373c57','--selected':'#373c57','--code-bg':'#242735','--quote-line':'#4b5156','--quote-ink':'#a1a7ad'}:{'--paper':'#ffffff','--canvas':'#f7f8fa','--ink':'#30343b','--muted':'#8e94a0','--line':'#eceef4','--soft':'#f6f7fb','--selection':'#eef0fc','--selected':'#eef0fc','--code-bg':'#f7f8fa','--quote-line':'#d9dddf','--quote-ink':'#73777b'};
    if(sepia)Object.assign(palette,{'--paper':'#f7f1e3','--canvas':'#efe8d8','--ink':'#403d35','--muted':'#8f8979','--line':'#e2dac9','--soft':'#eee6d5','--code-bg':'#eee6d5','--quote-line':'#d2c8b3','--quote-ink':'#827b6c'});
    const accents={indigo:dark?'#abb4ff':'#5c66cf',green:dark?'#9ccbb0':'#477d5e',gray:dark?'#b5becd':'#6e7582'};
    palette['--accent']=accents[preferences.accent]||accents.indigo;
    if(preferences.accent==='green'){palette['--selection']=palette['--selected']=dark?'#30473c':'#eaf3ed';}
    if(preferences.accent==='gray'){palette['--selection']=palette['--selected']=dark?'#3a3e48':'#eef0f3';}
    for(const [key,value] of Object.entries(palette))root.style.setProperty(key,value);
    document.body.dataset.appearance=dark?'dark':'light';
    if(kind==='markdown'){
      root.style.setProperty('--body-size',Math.max(14,Math.min(20,Number(preferences.fontSize)||16))+'px');
      root.style.setProperty('--content-width',[640,800,1040,1440].includes(preferences.contentWidth)?preferences.contentWidth+'px':'none');
      if(window.setCodeTheme)window.setCodeTheme(preferences.codeTheme||'system');
    }
  }
  window.applyAppPreferences=value=>{preferences=value||{};window.marknotePreferences=preferences;apply();};
  system.addEventListener('change',apply);apply();
}
