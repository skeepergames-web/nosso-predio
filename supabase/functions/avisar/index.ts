// Entrega a fila de avisos nos celulares, pelo Firebase (FCM).
// Pode ser chamada por qualquer um: ela só esvazia a fila e não devolve nada de ninguém.
// Segredo necessário: FCM_CONTA, com o conteúdo do arquivo da conta de serviço do Firebase.
const URL_BANCO = Deno.env.get('SUPABASE_URL')!, CHAVE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const b64 = (d: Uint8Array | string) => btoa(typeof d === 'string' ? d : String.fromCharCode(...d)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

let passe = { valor: '', ate: 0 };
async function entrada(conta: any) {
  if (passe.ate > Date.now()) return passe.valor;
  const agora = Math.floor(Date.now() / 1000);
  const corpo = b64(JSON.stringify({ alg: 'RS256', typ: 'JWT' })) + '.' + b64(JSON.stringify({ iss: conta.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: conta.token_uri, iat: agora, exp: agora + 3600 }));
  const der = Uint8Array.from(atob(conta.private_key.replace(/-----[^-]+-----|\s/g, '')), c => c.charCodeAt(0));
  const chave = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const assinatura = new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', chave, new TextEncoder().encode(corpo)));
  const r = await fetch(conta.token_uri, { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: 'grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=' + corpo + '.' + b64(assinatura) });
  if (!r.ok) throw new Error('Google recusou a conta de serviço: ' + r.status);
  const j = await r.json();
  passe = { valor: j.access_token, ate: Date.now() + (j.expires_in - 120) * 1000 };
  return passe.valor;
}
async function banco(funcao: string, dados: unknown) {
  const r = await fetch(`${URL_BANCO}/rest/v1/rpc/${funcao}`, { method: 'POST', headers: { apikey: CHAVE, authorization: 'Bearer ' + CHAVE, 'content-type': 'application/json' }, body: JSON.stringify(dados) });
  if (!r.ok) throw new Error(funcao + ': ' + r.status + ' ' + (await r.text()).slice(0, 200));
  return r.status === 204 ? null : r.json();
}

Deno.serve(async () => {
  const texto = Deno.env.get('FCM_CONTA');
  if (!texto) return new Response('falta configurar', { status: 503 }); // antes de pegar a fila, para não perder avisos
  try {
    const conta = JSON.parse(texto), chave = await entrada(conta), sumiram: string[] = [];
    for (let volta = 0; volta < 20; volta++) {
      const fila = await banco('push_pegar', {});
      if (!fila.length) break;
      for (let i = 0; i < fila.length; i += 25) {
        await Promise.all(fila.slice(i, i + 25).map(async (f: any) => {
          const pede = () => fetch(`https://fcm.googleapis.com/v1/projects/${conta.project_id}/messages:send`, {
            method: 'POST', headers: { authorization: 'Bearer ' + chave, 'content-type': 'application/json' },
            body: JSON.stringify({ message: { token: f.token, notification: { title: f.titulo, body: f.texto }, data: { aba: f.aba },
              // PRIVATE: com a tela bloqueada, o Android esconde o texto de quem escolheu esconder
              android: { priority: 'HIGH', ttl: '21600s', notification: { channel_id: 'avisos', visibility: 'PRIVATE', ...(f.grupo ? { tag: f.grupo } : {}) } } } }),
          });
          let r = await pede().catch(() => null);
          if (!r || r.status === 429 || r.status >= 500) { await new Promise(s => setTimeout(s, 1500)); r = await pede().catch(() => null); }
          if (r && !r.ok) { const e = await r.text(); if (r.status === 404 || /UNREGISTERED/.test(e)) sumiram.push(f.token); else console.error('FCM', r.status, e.slice(0, 300)); }
        }));
      }
    }
    if (sumiram.length) await banco('push_sumiu', { p_tokens: sumiram });
    return new Response('ok');
  } catch (e) { console.error(e); return new Response('erro', { status: 500 }); }
});
