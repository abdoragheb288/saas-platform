// Two-tab session isolation check. Usage: node two_tab_isolation.mjs <origin-url> <tag>. Needs confirmed test users t9sup (staff) and t9ten (tenant); password in /tmp/pw9.json as {"pw":"..."}.
import {spawn} from 'child_process'; import fs from 'fs';
const URL_=process.argv[2]; const tag=process.argv[3]; const pw=JSON.parse(fs.readFileSync('/tmp/pw9.json')).pw;
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
const ch=spawn('google-chrome',['--headless=new','--no-sandbox','--disable-gpu','--remote-debugging-port=9444','--user-data-dir=/tmp/chr-'+tag,'--window-size=1400,850','about:blank'],{stdio:'ignore'});
await sleep(5000);
async function tab(){const t=await (await fetch('http://127.0.0.1:9444/json/new?about:blank',{method:'PUT'})).json();
 const ws=new WebSocket(t.webSocketDebuggerUrl);await new Promise(r=>ws.onopen=r);let id=0;const p={};ws.onmessage=m=>{const d=JSON.parse(m.data);if(d.id&&p[d.id])p[d.id](d)};
 const send=(method,params={})=>new Promise(r=>{const i=++id;p[i]=r;ws.send(JSON.stringify({id:i,method,params}))});
 const ev=async e=>(await send('Runtime.evaluate',{expression:e,returnByValue:true,awaitPromise:true})).result?.result?.value;
 const click=async(x,y)=>{for(const t of ['mousePressed','mouseReleased'])await send('Input.dispatchMouseEvent',{type:t,x,y,button:'left',clickCount:1})};
 const T={send,ev,id:t.id};
 T.shot=async n=>{await send('Page.bringToFront');const r=await send('Page.captureScreenshot',{format:'png'});fs.writeFileSync('docs/verification/screens/'+n,Buffer.from(r.result.data,'base64'))};
 T.labels=async()=>{await send('Page.bringToFront');await sleep(600);return [...new Set((await ev('[...document.querySelectorAll("flt-semantics,input")].map(e=>(e.getAttribute("aria-label")||e.innerText||"").trim()).filter(l=>l&&l.length<120).join("|")')).split('|'))].join(' | ')};
 T.find=async t=>{await send('Page.bringToFront');return ev(`(()=>{const a=[...document.querySelectorAll("flt-semantics,input")].map(e=>({l:(e.getAttribute("aria-label")||e.innerText||"").trim(),b:e.getBoundingClientRect()})).filter(o=>o.l.includes(${JSON.stringify(t)})&&o.b.width>0&&o.l.length<200).sort((x,y)=>((y.l===${JSON.stringify(t)})-(x.l===${JSON.stringify(t)}))||x.b.width*x.b.height-y.b.width*y.b.height);const o=a[0];return o?[o.b.x+o.b.width/2,o.b.y+o.b.height/2]:null})()`)};
 T.clickT=async t=>{const r=await T.find(t);if(!r){console.log('NOTFOUND',t);return}await click(r[0],r[1]);await sleep(800)};
 T.typeT=async(t,x)=>{await T.clickT(t);await send('Input.insertText',{text:x});await sleep(300)};
 T.open=async()=>{await send('Page.bringToFront');await send('Page.enable');await send('Emulation.setDeviceMetricsOverride',{width:1200,height:760,deviceScaleFactor:1,mobile:false});await send('Page.navigate',{url:URL_});await sleep(9000);await ev('document.querySelector("flt-semantics-placeholder")?.click()');await sleep(1500)};
 T.reload=async()=>{await send('Page.bringToFront');await send('Page.reload');await sleep(9000);await ev('document.querySelector("flt-semantics-placeholder")?.click()');await sleep(2000)};
 T.login=async e=>{await T.typeT('البريد',e);await T.typeT('كلمة',pw);await T.clickT('دخول');await sleep(7000)};
 return T}
const kind=l=>l.includes('لوحة الإدارة')?'STAFF-CONSOLE':l.includes('حساب النشاط')?'TENANT-HOME':l.includes('تسجيل الدخول')?'LOGIN':'?';
const who=async T=>{const l=await T.labels();return kind(l)+' '+(l.match(/t9[a-z]+@example\.test/)||[''])[0]};
const out=[];const log=s=>{out.push(s);console.log(s)};
const A=await tab(),B=await tab();
await A.open();await A.login('t9sup@example.test');log('A after login: '+await who(A));await A.shot(tag+'-A1-staff.png');
await B.open();log('B fresh open: '+await who(B));if((await who(B)).startsWith('STAFF')){await B.clickT('خروج');await sleep(4000);log('B after its own logout: '+await who(B));log('A while B logged out (focused A): '+await who(A));await B.send('Page.bringToFront');}
await B.login('t9ten@example.test');log('B after login: '+await who(B));await B.shot(tag+'-B1-tenant.png');
await A.send('Page.bringToFront');await sleep(3000);log('A after B signed in (focused): '+await who(A));await A.shot(tag+'-A2-after-B-login.png');
await A.reload();log('A after reload: '+await who(A));
await B.reload();log('B after reload: '+await who(B));await B.shot(tag+'-B2-after-reload.png');
await B.clickT('خروج');await sleep(4000);log('B after logout: '+await who(B));
await A.send('Page.bringToFront');await sleep(3000);log('A after B logout: '+await who(A));await A.shot(tag+'-A3-after-B-logout.png');
fs.writeFileSync('/tmp/two-'+tag+'.txt',out.join('\n'));
ch.kill();process.exit(0)
