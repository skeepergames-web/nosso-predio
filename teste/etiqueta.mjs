// Prova o leitor de etiqueta dentro do app aberto no Android simulado. Não fala com o servidor.
import {readFileSync,writeFileSync} from 'node:fs';import {execSync} from 'node:child_process';
const sh=c=>execSync(c).toString().trim(),dorme=ms=>new Promise(r=>setTimeout(r,ms));
sh('adb forward tcp:9333 localabstract:webview_devtools_remote_'+sh('adb shell pidof br.com.nossopredio.app'));
const pg=(await (await fetch('http://127.0.0.1:9333/json')).json()).find(p=>p.type==='page');
const ws=new WebSocket(pg.webSocketDebuggerUrl);await new Promise((r,j)=>{ws.onopen=r;ws.onerror=j});
let n=0;const esp={};ws.onmessage=m=>{const d=JSON.parse(m.data);esp[d.id]?.(d)};
const js=async e=>{const i=++n,r=await new Promise(r=>{esp[i]=r;ws.send(JSON.stringify({id:i,method:'Runtime.evaluate',params:{expression:e,awaitPromise:true,returnByValue:true}}))});if(r.result?.exceptionDetails)throw Error(JSON.stringify(r.result.exceptionDetails).slice(0,500));return r.result.result.value};
const out=[];const diz=(...a)=>{out.push(a.map(x=>typeof x==='string'?x:JSON.stringify(x)).join(' '));console.log(out.at(-1))};let ruim=0;
const AP=`[{id:1,u:'1205',m:[{n:'Ana Beatriz Souza'}]},{id:2,u:'804',m:[{n:'Bruno Lima'}]},{id:3,u:'1105',m:[{n:'Carla Dias'}]}]`;
try{
 for(const [f,quer] of [['reta','1205'],['torta','804'],['duvida',null]]){
  const r=await js(`(async()=>{const t=performance.now(),l=await LE.ler({imagem:'data:image/jpeg;base64,${readFileSync('teste/etiqueta/'+f+'.jpg').toString('base64')}'}),d=deQuem(l.linhas,l.codigos,{apts:${AP}});return{ms:Math.round(performance.now()-t),l,certo:d.certo?d.opcoes[0].a.u:null,op:d.opcoes.map(o=>o.a.u),r:d.rastreio,loja:d.loja}})()`);
  const ok=r.certo===quer;if(!ok)ruim++;diz(ok?'OK':'ERRADO',f,r)}
 const q=await js(`(async()=>{const s=new XMLSerializer().serializeToString(new DOMParser().parseFromString(desenhaQR('NP1.77.4821').replace('<svg','<svg xmlns="http://www.w3.org/2000/svg" width="700" height="700"'),'image/svg+xml')),i=new Image();i.src='data:image/svg+xml,'+encodeURIComponent(s);await i.decode();const c=document.createElement('canvas');c.width=c.height=900;const x=c.getContext('2d');x.fillStyle='#999';x.fillRect(0,0,900,900);x.drawImage(i,100,100);return(await LE.ler({imagem:c.toDataURL('image/jpeg',.8)})).codigos})()`);
 if(q[0]!=='NP1.77.4821')ruim++;diz('QR de retirada',q);
 sh('adb shell pm grant br.com.nossopredio.app android.permission.CAMERA');
 await js(`S={...(S||{}),apts:${AP},enc:[],esp:[]};A.camera();0`);await dorme(9000);
 const c=await js(`({aberta:!camE.hidden,video:[$('cv').videoWidth,$('cv').videoHeight],texto:$('ct').textContent,luz:!$('cl').hidden,folha:$('veil').hidden?'':$('sheet').innerText.slice(0,200)})`);if(!c.video[0])ruim++;diz('câmera',c);
 writeFileSync('tela-5.png',execSync('adb exec-out screencap -p',{maxBuffer:5e7}));
}catch(e){ruim++;diz('FALHOU',String(e))}
writeFileSync('leitor.txt',(ruim?'COM ERRO\n':'TUDO CERTO\n')+out.join('\n'));ws.close();
