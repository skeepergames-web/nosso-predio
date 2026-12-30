// Passa um lote de etiquetas pelo leitor dentro do app no Android simulado e guarda o que ele leu. Não fala com o servidor.
import {readFileSync,writeFileSync} from 'node:fs';import {execSync} from 'node:child_process';
const sh=c=>execSync(c).toString().trim(),D=process.argv[2],P='br.com.nossopredio.app';
sh('adb forward tcp:9333 localabstract:webview_devtools_remote_'+sh('adb shell pidof '+P));
const pg=(await(await fetch('http://127.0.0.1:9333/json')).json()).find(p=>p.type==='page'),ws=new WebSocket(pg.webSocketDebuggerUrl);await new Promise((r,j)=>{ws.onopen=r;ws.onerror=j});
let n=0;const esp={};ws.onmessage=m=>{const d=JSON.parse(m.data);esp[d.id]?.(d);delete esp[d.id]};ws.onclose=()=>{console.log('caiu');process.exit(1)};
const js=async e=>{const i=++n,r=await new Promise(r=>{esp[i]=r;ws.send(JSON.stringify({id:i,method:'Runtime.evaluate',params:{expression:e,awaitPromise:true,returnByValue:true}}))});if(r.result?.exceptionDetails)throw Error(JSON.stringify(r.result.exceptionDetails).slice(0,300));return r.result.result.value};
const casos=JSON.parse(readFileSync(D+'/casos.json','utf8')),grava=()=>writeFileSync(D+'/lido.json',JSON.stringify(casos));
for(const c of casos){const b=readFileSync(`${D}/${String(c.i).padStart(3,'0')}.jpg`).toString('base64');
 try{const r=await js(`(async()=>{const t=performance.now(),r=await Capacitor.Plugins.LeitorEtiqueta.ler({imagem:'data:image/jpeg;base64,${b}'});return{l:r.linhas,p:r.pos,c:r.codigos,ms:Math.round(performance.now()-t)}})()`);Object.assign(c,r)}catch(e){c.erro=String(e)}
 if(c.i%20===0){console.log(c.i,c.ms,c.l?.length,c.erro||'');grava()}}
grava();process.exit(0);
