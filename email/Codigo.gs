// Nosso Prédio: lê os boletos que chegam neste Gmail e manda para o app.
// Só lê (não apaga, não envia) e só os e-mails dos remetentes autorizados pela administração no app.
// 1) Rode "ligar" uma vez.  2) Digite no app o código que aparece no registro.
const URL_BANCO = 'https://gphacgdxhopckbevjykc.supabase.co/rest/v1/rpc/';
const CHAVE_PUBLICA = 'sb_publishable_MAbBHKKZSGcFVDhAHkEHBw_3mRLp-Ln';

function ligar() {
  const chave = Utilities.getUuid() + Utilities.getUuid();
  const letras = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789', sorte = resumo_(Utilities.getUuid());
  let codigo = '';
  for (let i = 0; i < 8; i++) codigo += letras[parseInt(sorte.substr(i * 2, 2), 16) % letras.length];
  chama_('caixa_pedir', { p_codigo: codigo, p_chave_hash: resumo_(chave) });
  PropertiesService.getScriptProperties().setProperty('CHAVE', chave);
  ScriptApp.getProjectTriggers().forEach(t => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('olharCaixa').timeBased().everyMinutes(15).create();
  console.log('CÓDIGO PARA DIGITAR NO APP: ' + codigo + ' (vale 1 hora)');
}

function olharCaixa() {
  const trava = LockService.getScriptLock();
  if (!trava.tryLock(1000)) return;
  try {
    const chave = PropertiesService.getScriptProperties().getProperty('CHAVE'), fim = Date.now() + 4 * 60000;
    const de = chama_('caixa_consultar', { p_chave: chave, p_mensagens: [] }).remetentes;
    if (!de.length) return;
    const ids = [];
    let pagina;
    do {
      const r = Gmail.Users.Messages.list('me', { q: 'in:anywhere -in:trash newer_than:30d from:(' + de.join(' OR ') + ')', maxResults: 100, pageToken: pagina });
      (r.messages || []).forEach(m => ids.push(m.id));
      pagina = r.nextPageToken;
    } while (pagina && ids.length < 1000);
    const faltam = ids.length ? chama_('caixa_consultar', { p_chave: chave, p_mensagens: ids }).faltam : [];
    let erros = 0;
    for (const id of faltam.reverse()) {
      if (Date.now() > fim) break; // o resto fica para a próxima vez
      try { entrega_(chave, id, de); } catch (e) { erros++; console.error('Mensagem ' + id + ': ' + e.message); }
    }
    console.log(faltam.length + ' e-mail(s) novo(s), ' + erros + ' com erro.');
  } finally { trava.releaseLock(); }
}

function entrega_(chave, id, autorizados) {
  const m = Gmail.Users.Messages.get('me', id, { format: 'full' });
  const cab = n => (m.payload.headers.find(h => h.name.toLowerCase() === n) || {}).value || '';
  const de = remetente_(cab('from'));
  if (autorizados.indexOf(de) < 0) return; // a busca do Gmail aceita parecidos; aqui o endereço tem de ser igual
  const base = { p_chave: chave, p_mensagem: id, p_remetente: de, p_assunto: cab('subject'), p_recebido: new Date(+m.internalDate).toISOString(), p_confirmado: confirmado_(m.payload.headers, de), p_corpo: corpo_(m.payload) };
  const pdfs = base.p_confirmado ? partes_(m.payload).filter(p => /\.pdf$/i.test(p.filename || '') || (p.mimeType === 'application/pdf' && p.filename)) : [];
  if (!pdfs.length) return chama_('caixa_entregar', Object.assign({ p_anexo: 0, p_arquivo: null }, base));
  // Do último para o primeiro: se falhar no meio, o primeiro ainda não foi e a mensagem inteira é refeita.
  pdfs.map((p, n) => n).reverse().forEach(n => {
    const p = pdfs[n];
    let arquivo = null;
    if (p.body.size <= 4000000) {
      const d = p.body.attachmentId ? Gmail.Users.Messages.Attachments.get('me', id, p.body.attachmentId).data : p.body.data;
      arquivo = Utilities.base64Encode(typeof d === 'string' ? Utilities.base64DecodeWebSafe(d) : d);
    }
    chama_('caixa_entregar', Object.assign({ p_anexo: n, p_arquivo: arquivo }, base));
  });
}

// Texto do e-mail, para achar o nome do prédio quando o assunto não diz
function corpo_(p) {
  const acha = t => partes_(p).filter(x => x.mimeType === t && !x.filename && x.body && x.body.data).map(x => {
    const d = x.body.data; // o Google às vezes manda em texto, às vezes já em bytes
    return Utilities.newBlob(typeof d === 'string' ? Utilities.base64DecodeWebSafe(d) : d).getDataAsString();
  }).join(' ');
  return (acha('text/plain') || acha('text/html').replace(/<(style|script)[\s\S]*?<\/\1>/gi, ' ').replace(/<[^>]+>/g, ' ').replace(/&nbsp;/g, ' ')).slice(0, 15000);
}
function partes_(p) { return [p].concat(...(p.parts || []).map(partes_)); }
function remetente_(f) { const m = f.match(/<([^<>]+)>\s*$/); return (m ? m[1] : f).trim().toLowerCase(); }

// O Gmail carimba no topo de cada mensagem se ela saiu mesmo do endereço que diz.
function confirmado_(cabecalhos, de) {
  const h = cabecalhos.find(h => h.name.toLowerCase() === 'authentication-results');
  if (!h || !/^\s*mx\.google\.com\s*;/i.test(h.value)) return false;
  const dom = de.split('@')[1].replace(/\./g, '\\.');
  return h.value.split(';').slice(1).some(x =>
    (/^\s*dmarc=pass\b/i.test(x) && new RegExp('header\\.from=' + dom + '(\\s|$)', 'i').test(x)) ||
    (/^\s*dkim=pass\b/i.test(x) && new RegExp('header\\.(i|d)=([^\\s@]*@)?' + dom + '(\\s|$)', 'i').test(x)));
}

function resumo_(t) { return Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, t, Utilities.Charset.UTF_8).map(b => ('0' + (b & 255).toString(16)).slice(-2)).join(''); }
function chama_(funcao, dados) {
  const r = UrlFetchApp.fetch(URL_BANCO + funcao, { method: 'post', contentType: 'application/json', headers: { apikey: CHAVE_PUBLICA }, payload: JSON.stringify(dados), muteHttpExceptions: true });
  if (r.getResponseCode() >= 300) throw new Error(r.getContentText().slice(0, 200));
  return r.getContentText() ? JSON.parse(r.getContentText()) : null;
}
