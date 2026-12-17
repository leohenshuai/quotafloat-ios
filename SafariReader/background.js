browser.runtime.onMessage.addListener((msg,sender)=>{
 if(sender.id!==browser.runtime.id || sender.frameId!==0 || !sender.url)return;
 const u=new URL(sender.url);
 if(u.origin!=='https://chatgpt.com'||!/^\/settings\/usage\/?$/.test(u.pathname))return;
 if(msg.type==='reloadCheck')return browser.runtime.sendNativeMessage('com.leohenshuai.quotafloat',{type:'reloadCheck'});
 if(msg.type!=='quota'||!Array.isArray(msg.windows)||!msg.windows.length||msg.windows.length>2)return;
 const windows=msg.windows.map(({minutes,left,reset})=>({minutes,left,reset}));
 if(!windows.every(w=>[300,10080].includes(w.minutes)&&Number.isInteger(w.left)&&w.left>=0&&w.left<=100&&(w.reset===null||Number.isSafeInteger(w.reset))))return;
 return browser.runtime.sendNativeMessage('com.leohenshuai.quotafloat',{type:'quota',windows});
});
