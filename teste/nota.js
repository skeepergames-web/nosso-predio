// Dá a nota do leitor: node teste/nota.js pasta semente... [-v]
const fs=require('fs'),p=require('path'),a=process.argv.slice(2),v=a.includes('-v'),D=a[0],S=a.slice(1).filter(x=>/^\d+$/.test(x));
const j=fs.readFileSync(p.join(__dirname,'../www/app.js'),'utf8'),i=j.indexOf('// Etiqueta: descobre'),k=j.indexOf('const nomeQR');const{deQuem,ordenaE}=eval('(()=>{'+j.slice(i,k)+';return{deQuem,ordenaE}})()');
const apts=JSON.parse(fs.readFileSync(D+'/predio.json')),pc=(x,n)=>(100*x/n).toFixed(1)+'%';
let L=[];for(const s of S)L.push(...JSON.parse(fs.readFileSync(`${D}/lido-${s}.json`)).map(c=>({...c,s})));
const g={},soma=(k,r)=>{(g[k]??={n:0,sozinho:0,sugeriu:0,manual:0,ERRO:0}).n++;g[k][r]++};let rs=0,rn=0,re=0,ns=0,sem=0;
const lim=t=>String(t).normalize('NFD').replace(/[^A-Za-z]/g,'').toLowerCase();
for(const c of L){if(!c.l){sem++;continue}const r=deQuem(ordenaE({linhas:c.l,pos:c.p}),c.c,{apts}),x=r.opcoes[0]?.a.u,pos=r.opcoes.some(o=>o.a.u===(c.quer||c.dono));
 const q=r.certo?(x===c.quer?'sozinho':'ERRO'):(c.quer||c.dono)?(pos?'sugeriu':'manual'):'manual';
 soma('TOTAL',q);soma('  '+c.t,q);soma('  foto '+c.foto,q);if(c.loja==='mao')soma('  sem código/à mão',q);if(c.s>60)soma('  modelo '+c.loja,q);
 if(c.cod){rn++;if(r.rastreio===c.cod)rs++;else if(r.rastreio){re++;if(v)console.log('CÓDIGO',c.cod,r.rastreio,c.c)}}if(lim(r.nome).includes(lim(c.nome.split(' ')[0])))ns++;
 if(q==='ERRO'||(v&&c.quer&&q!=='sozinho'))console.log(q,`[${c.s}/${c.i}]`,c.t,'| etiqueta:',c.nome,c.u,'| quer',c.quer,'| deu',r.opcoes.map(o=>o.a.u+':'+o.p+(o.nome?' '+o.nome:'')).join(' / '),v?'\n     '+c.l.join(' ¦ '):'')}
console.log('grupo'.padEnd(30),'n   acertou sozinho | sugeriu a certa | porteiro digita | ERROU com certeza');
for(const[k,x]of Object.entries(g))console.log(k.padEnd(30),String(x.n).padEnd(4),pc(x.sozinho,x.n).padEnd(16),pc(x.sugeriu,x.n).padEnd(17),pc(x.manual,x.n).padEnd(17),x.ERRO,pc(x.ERRO,x.n));
console.log('código do pacote certo',pc(rs,rn),'errado',pc(re,rn),'| nome lido',pc(ns,L.length),'| sem leitura',sem,'| ms médio',Math.round(L.reduce((s,c)=>s+(c.ms||0),0)/L.length));
