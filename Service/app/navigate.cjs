// A new sandboxed browser for one turn. All network bytes are supplied by the
// Python HTTPS broker. The model can select control IDs, never executable code.
const {chromium} = require('../tools/playwright/driver/package');
const {createInterface} = require('node:readline');
const input = createInterface({input:process.stdin});
const waiting = new Map();
let seq=0;
function ask(packet) {
  const id=++seq;
  process.stdout.write(JSON.stringify({...packet,id})+'\n');
  return new Promise(resolve=>waiting.set(id,resolve));
}
input.on('line',s=>{
  const p=JSON.parse(s);
  if(waiting.has(p.id)){waiting.get(p.id)(p); waiting.delete(p.id);}
});
let browser;
input.on('close',async()=>{await browser?.close().catch(()=>{});process.exit(0)});
async function main() {
 const {url,executable}=await ask({kind:'start'});
 const origin=new URL(url).origin;
 browser=await chromium.launch({executablePath:executable,headless:true,chromiumSandbox:true,timeout:15000,
   args:['--disable-extensions','--disable-background-networking','--disable-sync','--disable-component-update',
     '--host-resolver-rules=MAP * ~NOTFOUND','--proxy-server=http://127.0.0.1:0','--proxy-bypass-list=<-loopback>',
     '--force-webrtc-ip-handling-policy=disable_non_proxied_udp']});
 const context=await browser.newContext({acceptDownloads:false,serviceWorkers:'block',permissions:[],viewport:{width:1280,height:850}});
 const page=await context.newPage();
 context.on('page',p=>{if(p!==page)p.close().catch(()=>{});});
 page.on('download',d=>d.cancel().catch(()=>{}));
 page.on('dialog',d=>d.dismiss().catch(()=>{}));
 await context.routeWebSocket('**/*',ws=>ws.close());
 let count=0;
 await context.route('**/*',async route=>{
   try {
    const req=route.request(), u=new URL(req.url());
    if(req.method()!=='GET'||u.origin!==origin||u.username||u.password||req.frame()!==page.mainFrame()||
        !['document','script','stylesheet','fetch','xhr'].includes(req.resourceType())||++count>50)
      return await route.abort();
    const result=await ask({kind:'get',url:u.href,type:req.resourceType()});
    if(!result.body)return await route.abort();
    await route.fulfill({status:200,contentType:result.mime,body:Buffer.from(result.body,'base64'),headers:{
     'content-security-policy':"default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src data:; object-src 'none'; worker-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'self'; sandbox allow-scripts allow-same-origin",
     'x-content-type-options':'nosniff','referrer-policy':'no-referrer'}});
   } catch {await route.abort().catch(()=>{});}
 });
 page.setDefaultTimeout(3500);
 await page.goto(url,{waitUntil:'domcontentloaded',timeout:20000});
 for(let step=0;step<=4;step++){
   await page.waitForLoadState('domcontentloaded',{timeout:3000}).catch(()=>{});
   await page.waitForTimeout(320);
   if(new URL(page.url()).origin!==origin)throw Error('Navigation stopped outside the selected site.');
   const controls=await page.locator('summary,[role=tab],button[aria-expanded],button[aria-controls],a[href]').elementHandles();
   const items=[], allowed=[];
   for(const el of controls.slice(0,180)){
     const item=await el.evaluate(e=>{
       if(!e.getClientRects().length||e.closest('form,[hidden],[inert]')||e.disabled||e.hasAttribute('download'))return null;
       const label=(e.getAttribute('aria-label')||e.innerText||e.title||'').trim().replace(/\s+/g,' ').slice(0,90);
       if(!label||/delete|sign.in|log.in|sign.out|log.out|account|subscribe|buy|cart|purchase|accept|agree|checkout|order now|download|send|remove|save|register|apply now|submit|pay now|unsubscribe/i.test(label))return null;
       if(e.tagName==='A'){
         const target=new URL(e.href,location.href);
         if(target.origin!==location.origin||target.href===location.href||e.target==='_blank'||target.username||target.password)return null;
         return {label,kind:'link',url:target.href};
       }
       if(e.getAttribute('aria-selected')==='true'||e.getAttribute('aria-expanded')==='true'||e.parentElement?.open)return null;
       return {label,kind:e.getAttribute('role')==='tab'?'tab':'expand'};
     }).catch(()=>null);
     if(item){items.push(item);allowed.push(el);}
   }
   const snap=await page.evaluate(()=>({title:document.title.slice(0,180),
     text:(document.querySelector('main,article,[role=main]')||document.body).innerText.slice(0,45000)}));
   const answer=await ask({kind:'page',url:page.url(),...snap,items,step});
   const i=answer.index;
   if(step===4||i===-1)break;
   if(i===-2)await page.mouse.wheel(0,740);
   else if(items[i]?.kind==='link')await page.goto(items[i].url,{waitUntil:'domcontentloaded',timeout:15000});
   else if(allowed[i])await allowed[i].click();
   else break;
 }
 await context.close();
}
main().catch(()=>{process.stdout.write(JSON.stringify({kind:'failed'})+'\n');process.exitCode=1;})
 .finally(async()=>{await browser?.close().catch(()=>{});input.close();});
