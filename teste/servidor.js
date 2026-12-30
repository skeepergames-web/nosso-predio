// Servidor de teste: imita o login do Supabase e roda o banco.sql de verdade em memória.
const http=require('http'),fs=require('fs'),path=require('path'),crypto=require('crypto');
(async()=>{
const {PGlite}=await import('@electric-sql/pglite');const db=new PGlite();
await db.exec(`create role anon;create role authenticated;create role service_role;create schema auth;
create table auth.users(id uuid primary key default gen_random_uuid(),email text unique,email_confirmed_at timestamptz,raw_user_meta_data jsonb default '{}',senha text,codigo text);
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.sub',true),'')::uuid$$;
grant usage on schema auth to anon,authenticated;grant usage on schema public to anon,authenticated;grant execute on function auth.uid() to anon,authenticated;`);
for(const f of ['banco.sql','02-academia.sql','03-aparelhos.sql','04-sem-bola.sql','05-so-hoje.sql','06-uma-reserva.sql','07-reserva-dia-inteiro.sql','08-sauna-aparelhos-atestado.sql','09-cadastros.sql','10-reservas-regulamento.sql','11-varias-reservas.sql','12-flexibilizar-cobranca.sql','13-boletos.sql','14-boletos-varios-predios.sql','15-dono-predios.sql','16-equipe.sql','17-sauna-regulamento.sql','18-porteiro.sql','19-trava-entre-predios.sql','20-avisos-celular.sql','21-avisos-porteiro.sql','22-leitura-etiqueta.sql','23-aprende-nomes.sql'])await db.exec(fs.readFileSync(path.join(__dirname,'../banco',f),'utf8'));
const b=o=>Buffer.from(JSON.stringify(o)).toString('base64url'),jwt=u=>b({alg:'HS256',typ:'JWT'})+'.'+b({sub:u.id,email:u.email,role:'authenticated',exp:Math.floor(Date.now()/1e3)+3600})+'.eA';
const usr=u=>({id:u.id,aud:'authenticated',role:'authenticated',email:u.email,email_confirmed_at:u.email_confirmed_at,user_metadata:u.raw_user_meta_data,app_metadata:{},identities:[{}],created_at:new Date().toISOString()});
const ses=u=>({access_token:jwt(u),token_type:'bearer',expires_in:3600,refresh_token:u.id,user:usr(u)});
const um=async(q,p)=>(await db.query(q,p)).rows[0],sub=r=>{try{return JSON.parse(Buffer.from((r.headers.authorization||'').split('.')[1],'base64url')).sub||''}catch{return''}};
let fila=Promise.resolve();
async function rpc(fn,a,s){const k=Object.keys(a);if(!/^\w+$/.test(fn)||k.some(x=>!/^\w+$/.test(x)))throw Error('nome');
 return db.transaction(async t=>{await t.query(`select set_config('request.jwt.sub',$1,true)`,[s]);await t.exec(`set local role ${s?'authenticated':'anon'}`);
  return (await t.query(`select to_json(public.${fn}(${k.map((x,i)=>`${x}=>$${i+1}`).join(',')})) r`,Object.values(a))).rows[0].r})}
async function trata(r,u,c){const p=u.pathname;
 if(p==='/teste/sql')return[200,(await db.query(c.q)).rows];
 if(p.startsWith('/rest/v1/rpc/'))try{return[200,await rpc(p.slice(13),c,sub(r))]}catch(e){return[400,{message:e.message,code:e.code}]}
 if(p==='/auth/v1/signup'){if(await um('select 1 from auth.users where email=$1',[c.email]))return[422,{code:422,error_code:'user_already_exists',msg:'User already registered'}];
  const x=await um('insert into auth.users(email,senha,raw_user_meta_data,codigo) values($1,$2,$3,$4) returning *',[c.email,c.password,c.data||{},'111222']);return[200,usr(x)]}
 if(p==='/auth/v1/token'){const x=u.searchParams.get('grant_type')==='password'?await um('select * from auth.users where email=$1 and senha=$2',[c.email,c.password]):await um('select * from auth.users where id=$1',[c.refresh_token]);
  if(!x)return[400,{error_code:'invalid_credentials',msg:'Invalid login credentials'}];if(!x.email_confirmed_at)return[400,{error_code:'email_not_confirmed',msg:'Email not confirmed'}];return[200,ses(x)]}
 if(p==='/auth/v1/verify'){const x=await um(`update auth.users set email_confirmed_at=now(),codigo=null where email=$1 and codigo=$2 returning *`,[c.email,c.token]);return x?[200,ses(x)]:[403,{error_code:'otp_expired',msg:'Token has expired or is invalid'}]}
 if(p==='/auth/v1/recover'||p==='/auth/v1/resend'){await db.query('update auth.users set codigo=$2 where email=$1',[c.email,'333444']);return[200,{}]}
 if(p==='/auth/v1/user'){const x=r.method==='PUT'?await um('update auth.users set senha=$2 where id=$1 returning *',[sub(r),c.password]):await um('select * from auth.users where id=$1',[sub(r)]);return x?[200,usr(x)]:[401,{msg:'sem sessão'}]}
 if(p==='/auth/v1/logout')return[204,null];
 return null}
http.createServer((r,w)=>{const u=new URL(r.url,'http://x'),h={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'*','access-control-expose-headers':'*'};
 if(r.method==='OPTIONS'){w.writeHead(204,h);return w.end()}let d='';r.on('data',x=>d+=x);r.on('end',()=>{fila=fila.then(async()=>{
  const z=await trata(r,u,d?JSON.parse(d):{}).catch(e=>[500,{message:e.message}]);
  if(z){w.writeHead(z[0],{...h,'content-type':'application/json'});return w.end(z[0]===204?undefined:JSON.stringify(z[1]))}
  const raiz=path.join(__dirname,'../www');let f=path.normalize(path.join(raiz,u.pathname==='/'?'index.html':u.pathname));
  if(u.pathname==='/config.js'){w.writeHead(200,{'content-type':'text/javascript'});return w.end(`window.CONFIG={url:'http://localhost:8787',chave:'teste'}`)}
  if(!f.startsWith(raiz)||!fs.existsSync(f)){w.writeHead(404);return w.end()}
  w.writeHead(200,{'content-type':{'.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.woff2':'font/woff2'}[path.extname(f)]||'application/octet-stream'});w.end(fs.readFileSync(f))})})
}).listen(8787,()=>console.log('Teste em http://localhost:8787'));
})();
