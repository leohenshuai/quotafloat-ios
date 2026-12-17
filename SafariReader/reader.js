const readQuota=()=>(() => {
 const unified=/^\/settings\/usage\/?$/.test(location.pathname);
 if(location.origin !== 'https://chatgpt.com' || (!unified && !/^\/codex\/(?:settings\/usage|cloud\/settings\/analytics)\/?$/.test(location.pathname))) return [];
 let visible=document.body.innerText.normalize('NFKC');
 if(unified){
  const start=visible.search(/^(?:套餐限额|套餐限額|Plan limits|Límites del plan)\s*$/im);
  if(start<0)return [];
  visible=visible.slice(start).split(/^(?:使用限额重置|使用限額重置|历史记录|用量历史记录|Usage resets?|Limit resets?|Usage history|Credit balance|Historial de uso)\s*$/im)[0];
 }
 const rows=visible.split(/\n+/).map(s=>s.trim()).filter(Boolean);
 const period=s=> /^(?:5\s*[- ]?\s*(?:hours?|hrs?|h|小时|小時|horas?)(?:\b|\s|限|用|额|配|使|$)|l[ií]mite de 5 horas)/i.test(s)?300:/^(?:weekly\b|每周|每週|一周|周限|週限|7\s*(?:天|days?)|l[ií]mite semanal)/i.test(s)?10080:0;
 function reset(s){
  const relative=s.match(/((?:\d+\s*(?:天|小时|分鐘|分钟|小時)\s*)+)[后後]重置/);
  if(relative)s='重置 '+relative[1].replace('小時','小时').replace('分鐘','分钟');
  const m=s.match(/(?:resets?(?:\s+(?:at|on|in))?|重置(?:时间|時間)?|se restablece(?: el| en)?)\s*[:：]?\s*(.+)/i);
  if(!m)return null;
  let x=m[1].trim().replace(/后重置$/,'');
  let duration=x.match(/^(?:(\d+)\s*(?:天|d(?:ays?)?)\s*)?(?:(\d+)\s*(?:小时|h(?:ours?)?)\s*)?(?:(\d+)\s*(?:分钟|m(?:in(?:utes?)?)?)\s*)?$/i);
  if(duration && x) return Math.floor(Date.now()/1000)+60*(1440*(+duration[1]||0)+60*(+duration[2]||0)+(+duration[3]||0));
  const t=x.match(/(\d{1,2}):(\d{2})\s*(am|pm)?$/i);if(!t||+t[2]>59||+t[1]>(t[3]?12:23))return null;
  const now=new Date(),d=new Date(now);let prefix=x.slice(0,t.index).trim().replace(/[,，]\s*$/,'').trim();
  if(prefix){
   let md=prefix.match(/^(\d{1,2})月\s*(\d{1,2})日?$/), en=prefix.match(/^([a-z]{3})[a-z]*\s+(\d{1,2})(?:,?\s+(\d{4}))?$/i);
   if(!md&&!en)return null;
   const month=md? +md[1]-1:'jan feb mar apr may jun jul aug sep oct nov dec'.split(' ').indexOf(en[1].toLowerCase());
   const day=+(md||en)[2];if(month<0||month>11||day<1||day>31)return null;
   d.setFullYear(en?.[3]?+en[3]:now.getFullYear(),month,day);if(d.getDate()!==day)return null;
  }
  d.setHours(t[3]?+t[1]%12+(/pm/i.test(t[3])?12:0):+t[1],+t[2],0,0);
  if(d<=now){if(!prefix)d.setDate(d.getDate()+1);else if(now.getMonth()===11&&d.getMonth()===0)d.setFullYear(now.getFullYear()+1);else return null;}
  return Math.floor(+d/1000);
 }
 const out=[];
 for(let i=0;i<rows.length;i++){
  const minutes=period(rows[i]);if(!minutes||/review|审查|審查|spark|额外|additional/i.test(rows[i]))continue;
  const block=[rows[i]];
  for(let j=i+1;j<Math.min(rows.length,i+7);j++){
   if(period(rows[j])||/^(?:code review|代码审查|credits|additional|spark|额外)/i.test(rows[j]))break;
   block.push(rows[j]);if(/reset|重置|restablece/i.test(rows[j])&&/\d/.test(rows[j])&&block.join(' ').includes('%'))break;
  }
  const text=block.join(' '), perc=[...text.matchAll(/(?:^|[^\d.,−-])(\d{1,3}(?:\.\d+)?)\s*%/g)];
  if(perc.length!==1||+perc[0][1]>100)continue;
  const left=/remaining|\bleft\b|剩余|剩餘|可用|restante/i.test(text),used=/\bused\b|已用|已使用|utilizado/i.test(text);
  if(left===used)continue;
  const ts=reset(text),now=Date.now()/1000;
  out.push({minutes,left:Math.floor(left?+perc[0][1]:100-perc[0][1]),reset:ts>now&&ts-now<=minutes*60+120?ts:null});
 }
 return out.filter(a=>out.filter(b=>a.minutes===b.minutes).length===1);
})();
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
