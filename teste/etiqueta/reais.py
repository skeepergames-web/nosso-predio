# Modelos com a mesma estrutura das etiquetas de verdade (guia dos Correios e exemplos públicos do Mercado Livre e da Shopee). Todos os dados são inventados.
import json
from PIL import Image,ImageDraw,ImageFont
def real(mod,dest,u,rua,num,cod,g):
    R,fam,LET,MAO,semac,nome,imgqr,img128=(g[k] for k in ('R','fam','LET','MAO','semac','nome','imgqr','img128'))
    CN=[x[0] for x in (fam('RobotoCondensed-Bold.ttf','RobotoCondensed-Bold.ttf'),fam('LiberationSansNarrow-Bold.ttf','LiberationSansNarrow-Bold.ttf'),fam('LiberationSans-Bold.ttf','LiberationSans-Bold.ttf')) if x]
    W,H=800,1200;e=Image.new('RGB',(W,H),'white');d=ImageDraw.Draw(e);fn=R.choice(CN);reg,neg=R.choice(LET)
    def T(x,y,t,s,cor='black',f=None,mw=None):
        f=f or fn;F=ImageFont.truetype(f,s);mw=mw or W-x-20
        while F.getlength(t)>mw and s>13:s-=1;F=ImageFont.truetype(f,s)
        d.text((x,y),t,font=F,fill=cor)
    def FX(x,y,w,h,t,s,f=None):
        d.rectangle((x,y,x+w,y+h),fill='black');F=ImageFont.truetype(f or fn,s);T(int(x+max(6,(w-F.getlength(t))//2)),int(y+(h-s*1.15)//2),t,s,'white',f)
    def Q(x,y,w,t):e.paste(imgqr(t).resize((w,w)),(x,y))
    def BC(x,y,w,h,t):e.paste(img128(t).resize((w,h)),(x,y))
    def L(y,x=56,x2=744,w=3):d.line((x,y,x2,y),fill='black',width=w)
    ap=R.choice(['Apto {u}','apto {u}','AP {u}','Ap. {u}','Apt {u}','Apartamento {u}','ap{u}','apto{u}','{u}','apto {u} - Now Smart','Cond. Now Smart apto {u}','Unidade {u}']).format(u=u) if u else R.choice(['','','Portão azul','Condomínio Now Smart'])
    uf,cid,estado,cep=R.choice([('SP','São Paulo','São Paulo',R.randint(1000,5999)),('RJ','Rio de Janeiro','Rio de Janeiro',R.randint(20000,23799)),('MG','Belo Horizonte','Minas Gerais',R.randint(30000,31999)),('PR','Curitiba','Paraná',R.randint(80000,82999))])
    cs=R.randint(100,999);c8=f'{cep:05d}{cs}';c9=f'{cep:05d}-{cs}';ba=R.choice(['Centro','Jardim América','Vila Nova','Bela Vista','Tijuca','Santa Cruz','Rebouças'])
    lj=R.choice(['Loja Central Ltda','Moda Bella Confecções','Tech Imports','Casa & Cia','Carlos Eduardo Pinto','Livraria Aurora','Paulo Lima Acessórios']);lr,ln=R.choice([('Avenida Paulista','1500'),('Rua do Comércio','45'),('Rua XV de Novembro','1204'),('Rodovia Anhanguera','S/N')])
    dt=f'{R.randint(1,28):02d}/{R.randint(1,12):02d}/2026';nf=R.randint(100,99999999);cs2=f'{R.randint(1000,9999):05d}000'
    ro=lambda s='':R.choice(['LSP','LRJ','SSP','XSP','SRJ','LMG'])+s+f'{R.randint(1,48):02d}'
    ch=''.join(R.choice('0123456789') for _ in range(44));ch4=' '.join(ch[i:i+4] for i in range(0,44,4))
    if mod=='ml':
        T(144,60,f'{lj} #{R.randint(10**9,10**10)}',21);T(144,84,f'{lr} {ln}, {R.choice(["Centro","Brás","Cambuci"])}',21);T(144,128,f'{R.choice(["São Paulo","Cajamar","Extrema"])}, BR-{uf} - {cs2}',21);T(144,155,f'{R.choice(["Envio","Venda","Pack ID"])}: {cod}',21)
        FX(56,186,184,42,ro(),30);d.rectangle((303,186,744,228),outline='black',width=3);T(325,196,f'Despachar: seg {dt[:5]}, antes das 15:30 h',23,mw=410);BC(228,242,470,150,cod);T(373,396,cod,38)
        FX(56,450,132,140,str(R.randint(1,40)),110);T(236,440,ro(),130,mw=380);T(634,498,R.choice(['03:00','05:30','']),40);T(335,606,f'{ro()} > {ro()} > {R.randint(1,30)}',26);T(110,646,f'{R.choice(["SEG","TER","QUA","QUI","SEX"])} {dt}     NF: {nf}',32);L(692)
        nk=semac(dest).upper().replace(' ','').replace('.','')[:R.randint(7,14)]+(str(R.randint(1,2026)) if R.random()<.5 else '');junto=R.random()<.4
        T(56,712,f'{dest} ({nk})',25,mw=530);T(56,750,f'Endereço: {rua} {num}'+(f', {ap}' if ap and junto else '')+f', {ba}',25,mw=530);T(56,790,'CEP: '+c8,28);T(56,824,f'Cidade de destino: {cid}, {estado}',24,mw=530)
        Q(602,726,142,json.dumps({'id':cod,'sender_id':R.randint(10**7,10**9),'hash_code':'x9Jk2'}));FX(602,878,142,34,R.choice('RC'),28);T(56,922,'Complemento: '+(ap if not junto else R.choice(['','Portão azul'])),25)
        if R.random()<.4:T(56,950,'Referência: '+R.choice(['Condomínio Now Smart','em frente ao mercado','perto da padaria']),22)
        L(980);T(250,988,R.choice(['DACE RESUMIDA','DANFE SIMPLIFICADO - ETIQUETA','DANFE SIMPLIFICADA']),24);T(120,1018,f'1 - Saída | NF: {nf} | Série: {R.randint(1,9)} | Emissão: {dt}',21);BC(110,1044,580,64,ch);T(146,1110,ch4,20)
        if R.random()<.4:T(60,1136,f'DESTINATÁRIO: {dest}, {cid} - {uf}',20)
    elif mod=='shopee':
        FX(56,88,190,34,'DESTINATÁRIO',24);T(90,124,dest,30,mw=450);l=f'{rua}, {num}'+(f', {ap}' if ap else '')+f', {cid}, {estado}';k=l.rfind(' ',0,40);T(90,168,l[:k],23,mw=440);T(90,192,l[k+1:],23,mw=440)
        T(90,228,'Bairro:  '+ba,23);T(90,252,'CEP:  '+c9,23);T(90,275,f'Pedido:  2605{R.randint(10,30)}{"".join(R.choice("ABCDEFGHJKLMNPQRSTUVWXY0123456789") for _ in range(8))}',23,mw=380);FX(482,252,60,42,R.choice('RC'),32);T(580,104,'Shopee',26);Q(558,150,146,cod);L(298)
        z=f'{cid[:3].upper()}-{R.choice("ABCDF")}-{R.randint(1,40):02d}';Q(128,320,158,cod);FX(345,310,360,102,f'{uf}{R.randint(1,9)} -{R.randint(1,9)}',70);FX(345,434,360,102,ro('-'),70);T(362,540,z,76,mw=350);T(142,526,cid,26);T(158,582,z,26);L(630)
        BC(84,646,376,88,cod);T(188,734,cod,24);FX(56,760,150,18,'REMETENTE',17);T(90,782,lj,22);T(90,820,f'{lr}, {ln}, {R.choice(["Cajamar","São Paulo"])}',22);T(90,860,'CEP:  '+cs2,22);T(90,884,'Envio previsto:  '+dt,22);d.rectangle((548,690,708,730),outline='black',width=3);T(585,692,'LEVAR PARA',19);T(600,709,'AGÊNCIA',19);T(660,755,'SOC',22);T(662,776,'SP1',22);L(906)
        T(160,908,'DACE RESUMIDA - Declaração Auxiliar de Conteúdo Eletrônica',20);Q(76,936,84,ch)
        for i,t in enumerate([f'N.º {nf}        Série 1        Emissão {dt} 10:00:00','Protocolo de Autorização '+ch[:15],'Modalidade de Transporte 1 - Transporte por conta própria','Nome Fisco/ Market./ Transp. TRANSPORTADORA',f'CPF Destinatário {ch[:11]}        CPF/CNPJ Remetente {ch[11:25]}','Chave de Acesso DC-e '+ch]):T(194,932+i*17,t,16)
    elif mod=='correios':
        Q(330,30,170,ch[:60]);T(56,212,f'NF: {nf%99999}',24,f=reg);T(56,240,f'Pedido: {R.randint(0,99999)}',24,f=reg);T(300,212,f'Contrato: {R.randint(10**9,10**10)}',24,f=reg,mw=290);T(340,240,R.choice(['SEDEX','PAC','SEDEX Hoje','SEDEX 10']),24,f=neg);T(610,212,'Volume: 1/1',24,f=reg);T(610,240,f'Peso (g): {R.randint(1,99)*100}',24,f=reg)
        T(240,274,f'{cod[:2]} {cod[2:5]} {cod[5:8]} {cod[8:11]} {cod[11:]}',30,f=neg);BC(56,310,560,130,cod)
        for i,t in enumerate(R.sample(['AR','MP','DD','VD'],R.randint(0,4))):T(660,310+i*34,t,26,f=neg)
        T(50,452,'Recebedor:',22,f=reg);L(476,180,740,2);T(50,490,'Assinatura:',22,f=reg);L(514,180,400,2);T(410,490,'Documento:',22,f=reg);L(514,540,740,2);y=530
        if R.random()<.6:FX(40,y,720,32,'ENTREGA NO VIZINHO '+R.choice(['AUTORIZADA','NÃO AUTORIZADA']),22,neg);y+=44
        FX(40,y,250,38,'DESTINATÁRIO',26,neg);T(620,y+4,'Correios',26,f=neg);y+=48
        for t in [dest,f'{rua}, {num}',(f'{ap}  {ba}' if ap else ba)]:T(64,y,t,27,f=reg,mw=500);y+=36
        T(64,y,f'{c9}  {cid}/{uf}',27,f=neg);BC(70,y+40,250,100,c8)
        if R.random()<.4:T(420,y+30,'Obs: '+R.choice(['Deixar na portaria','Frágil','Tel 11 9'+str(R.randint(10**7,10**8))]),22,f=reg)
        y+=158;L(y,40,760)
        for i,t in enumerate(['Remetente: '+lj,f'{lr}, {ln}','Loja 3  Centro',f'{cs2[:5]}-000  {R.choice(["São Paulo/SP","Brasília-DF"])}']):T(56,y+10+i*30,t,23,f=reg)
        d.rectangle((40,20,760,min(1190,y+140)),outline='black',width=3)
    elif mod=='formulario': # etiqueta dos Correios preenchida à mão
        m=R.choice(MAO) if MAO else reg;ca=(25,35,110);T(290,110,'USO EXCLUSIVO DOS CORREIOS',17,f=neg);T(200,132,'Cole aqui a etiqueta com o código identificador da encomenda',15,f=reg);T(50,330,'Recebedor:',20,f=reg);L(350,160,740,2);T(50,372,'Documento:',20,f=reg);T(480,372,'Data de entrega:    /    /',20,f=reg)
        FX(40,410,720,30,'AUTORIZA A ENTREGA NO VIZINHO? (Delivery to a preferred neighbour)',18,neg);T(90,456,'NÃO (no)',17,f=reg);T(230,456,'SIM (yes)',17,f=reg);T(330,470,'NÚMERO',15,f=reg)
        FX(40,510,300,28,'DESTINATÁRIO (Addressee)',19,neg);T(56,544,dest,44,ca,m);L(600,50,750,2);T(50,604,'ENDEREÇO (Address)',15,f=reg);T(56,626,f'{rua}, {num} {ap}',40,ca,m);L(684,50,750,2);T(50,688,'CIDADE (City) / UF (State)',15,f=reg);T(480,688,'TELEFONE (Phone Number)',15,f=reg);T(56,708,f'{cid} {uf}',38,ca,m);L(760,50,750,2);T(50,764,'CEP (Postal Code)',15,f=reg)
        for i,c in enumerate(c8):x=50+i*42+(20 if i>4 else 0);d.rectangle((x,786,x+34,826),outline='black',width=2);T(x+8,784,c,34,ca,m)
        FX(40,850,240,28,'REMETENTE (Sender)',19,neg);T(56,884,nome(R),38,ca,m);L(936,50,750,2);T(50,940,'ENDEREÇO (Address)',15,f=reg);T(56,960,f'{lr} {ln}',36,ca,m)
    else: # lojas menores: nome grande e "END:"
        T(176,70,R.choice(['E-COMMERCE','TRANSPORTADORA RÁPIDA','JADLOG .PACKAGE','LOGGI']),30);L(170);T(56,200,dest,60);T(56,330,f'END: {rua}, {num} {ap} - {ba.upper()}',29);T(56,372,f'{cid}/{uf} {c9}',29);L(450);T(56,496,f'VOLUME:    1 de {R.randint(1,4)}',56);L(600);T(56,634,'NUMERO PEDIDO: '+cod,46);L(730);BC(56,756,710,100,cod);L(916)
        for y,t in ((922,'Conferir a caixa cuidadosamente antes de aceitar.'),(984,'SAC: (11) 4002-8922'),(1018,'E-MAIL: contato@empresa.com.br'),(1054,'DATA DE EMISSÃO: '+dt)):T(56,y,t,28)
    return e
