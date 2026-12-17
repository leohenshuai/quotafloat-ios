// Generated prefix: identical quota parser as the app. No login page or credential access.
(() => {
 const allowed=()=>location.origin==='https://chatgpt.com' && /^\/settings\/usage\/?$/.test(location.pathname);
 let attempts=0, sent=false;
 const run=async()=>{
  if(!allowed()||sent)return;
  const windows=readQuota();
  if(!windows.length&&++attempts<24){setTimeout(run,1200);return;}
  if(!windows.length)return;
  sent=true;
  try {
    const result=await browser.runtime.sendMessage({type:'quota',windows});
    if(!allowed())return;
    if(result?.status==='off')return;
    if(result?.status!=='ok')throw Error();
    notice('已同步至余量窗 · '+windows.map(w=>(w.minutes===300?'5h ':'7天 ')+w.left+'%').join(' / '));
    if(result.auto===true)setTimeout(async()=>{
     if(!allowed()||document.visibilityState!=='visible'||!readQuota().length)return;
     try{const check=await browser.runtime.sendMessage({type:'reloadCheck'});if(check?.auto===true&&allowed()&&document.visibilityState==='visible')location.reload();}catch{}
    },600000);
  }catch{notice('余量窗同步失败，请检查扩展签名与共享权限');}
 };
 function notice(text){const n=document.createElement('div');n.textContent=text;n.style.cssText='position:fixed;bottom:65px;left:5%;right:5%;z-index:2147483647;background:#10202b;color:#85f7dc;padding:12px;border-radius:14px;text-align:center;pointer-events:none';document.body.appendChild(n);setTimeout(()=>n.remove(),5500);}
 setTimeout(run,1600);
})();
