# Gera etiquetas de entrega inventadas (nomes, ruas e códigos fictícios) para medir o leitor.
# uso: python3 gera.py <semente> <quantas> <pasta> [final]   ("final" usa modelos e letras que não entram no ajuste)
import sys,os,json,random,glob,math,unicodedata
from PIL import Image,ImageDraw,ImageFont,ImageFilter,ImageEnhance,ImageChops
import barcode; from barcode.writer import ImageWriter
import qrcode
sem,N,D=int(sys.argv[1]),int(sys.argv[2]),sys.argv[3];REAL='real' in sys.argv;F4='final4' in sys.argv;F3='final3' in sys.argv or F4;FINAL='final' in sys.argv or F3;os.makedirs(D,exist_ok=True);R=random.Random(sem)
fs=glob.glob('/usr/share/fonts/**/*.[to]tf',recursive=True)
def fam(reg,bold):
    a=[f for f in fs if os.path.basename(f).lower()==reg.lower()];b=[f for f in fs if os.path.basename(f).lower()==bold.lower()];return(a[0],b[0]) if a and b else None
LET=[x for x in ([fam('LiberationSans-Regular.ttf','LiberationSans-Bold.ttf'),fam('DejaVuSans.ttf','DejaVuSans-Bold.ttf'),fam('LiberationMono-Regular.ttf','LiberationMono-Bold.ttf')] if not FINAL else [fam('Roboto-Regular.ttf','Roboto-Bold.ttf'),fam('LiberationSansNarrow-Regular.ttf','LiberationSansNarrow-Bold.ttf'),fam('DejaVuSansCondensed.ttf','DejaVuSansCondensed-Bold.ttf'),fam('OpenSans-Regular.ttf','OpenSans-Bold.ttf'),fam('LiberationSerif-Regular.ttf','LiberationSerif-Bold.ttf')]) if x]
MAO=[f for f in fs if any(k in os.path.basename(f).lower() for k in ('comicneue-regular','comicneue-bold','caveat','kalam','humor','dkghandwriting','domesticmanners'))]
if F3:LET=[x for x in [fam('Lato-Regular.ttf','Lato-Bold.ttf'),fam('Ubuntu-R.ttf','Ubuntu-B.ttf'),fam('NotoSans-Regular.ttf','NotoSans-Bold.ttf'),fam('FreeSans.ttf','FreeSansBold.ttf'),fam('Carlito-Regular.ttf','Carlito-Bold.ttf')] if x] or LET
print('letras',len(LET),'à mão',len(MAO))
# Prédio fixo: 12 andares x 8, com moradores
P=random.Random(7);PN='Ana Maria João José Carlos Paulo Lucas Pedro Marcos Luiz Gabriel Rafael Bruno Juliana Fernanda Patrícia Aline Camila Amanda Larissa Beatriz Letícia Vanessa Mariana Rodrigo Felipe Gustavo Eduardo Thiago André Diego Renata Sandra Márcia Cláudia Simone Tereza Antônia Francisca Raimundo Sebastião Vera Lúcia Sônia Regina Daniela Bianca Natália Priscila Vinícius Leonardo Matheus Caio Igor Yasmin Helena Alice Laura Débora Mônica Elaine Cristiane'.split();SN='Silva Santos Oliveira Souza Rodrigues Ferreira Alves Pereira Lima Gomes Costa Ribeiro Martins Carvalho Almeida Lopes Soares Fernandes Vieira Barbosa Rocha Dias Nascimento Andrade Moreira Nunes Marques Machado Mendes Freitas Cardoso Ramos Gonçalves Santana Teixeira Araújo Pinto Cavalcanti Monteiro Moura Correia Batista Campos Azevedo Brito Farias Peixoto Coelho Siqueira Queiroz'.split()
def nome(r,s=None):
    s=s or r.sample(SN,r.choice([1,2,2,2,3]));l=[r.choice(PN)]+([r.choice(PN)] if r.random()<.25 else [])+s
    if len(l)>2 and r.random()<.35:l.insert(-1,r.choice(['da','de','dos']))
    return' '.join(l)
apts=[]
for a in range(1,13):
    for u in range(1,9):
        fam_=P.sample(SN,2);apts.append({'id':len(apts)+1,'u':f'{a}{u:02d}','m':[{'n':nome(P,fam_[:P.choice([1,2])] if P.random()<.7 else None)} for _ in range(P.choice([0,1,1,2,2,3]))]})
json.dump(apts,open(D+'/predio.json','w'),ensure_ascii=False)
com=[a for a in apts if a['m']];semac=lambda t:''.join(c for c in unicodedata.normalize('NFD',t) if unicodedata.category(c)!='Mn')
def existe(n):return any(semac(n).lower()==semac(m['n']).lower() for a in apts for m in a['m'])
def jeito(n): # como o nome costuma sair na etiqueta
    l=n.split();x=R.random()
    if x<.12 and len(l)>2:l=[l[0],l[-1]]
    elif x<.22 and len(l)>2:l=[l[0]]+[w[0]+R.choice(['','.']) if w not in('da','de','dos') else w for w in l[1:-1]]+[l[-1]]
    elif x<.27:l=l+[R.choice(['- Portaria','(11) 9'+str(R.randint(1000,9999))+'-'+str(R.randint(1000,9999))])]
    n=' '.join(l);
    if R.random()<.45:n=n.upper()
    elif R.random()<.15:n=n.lower()
    if R.random()<.4:n=semac(n)
    return n
def ende(u,rua,num): # linhas do endereço
    a=R.choice(['Apto {u}','apto {u}','AP {u}','Ap. {u}','Apt {u}','APTO: {u}','Apartamento {u}','ap{u}','apto{u}','Unidade {u}','{u}','Apto. nº {u}']).format(u=u) if u else ''
    cid,cep=R.choice([('São Paulo - SP','0'+str(R.randint(1000,5999))+'-'+str(R.randint(100,999))),('Rio de Janeiro - RJ',str(R.randint(20000,23999))+'-'+str(R.randint(100,999))),('Belo Horizonte/MG',str(R.randint(30000,31999))+'-'+str(R.randint(100,999)))]);ba=R.choice(['Centro','Jardim América','Vila Nova','Bela Vista','Tijuca','Santa Cruz'])
    x=R.random()
    if x<.45:l=[f'{rua}, {num}'+(f', {a}' if a else ''),ba,cid,'CEP '+cep]
    elif x<.75:l=[f'{rua}, {num}']+([('Complemento: ' if R.random()<.6 else 'Compl.: ')+a] if a else [])+[f'{ba} - {cid}',cep]
    elif x<.9:l=[f'{rua} {num} {a} - Condomínio Now Smart',f'{ba}, {cid}',cep]
    else:l=[f'{rua}, {num}']+([a] if a else [])+[f'{cep} {ba} {cid}']
    return[semac(t).upper() if x2 else t for x2 in[R.random()<.25] for t in l]
RUAS=['Rua Honório','Rua das Palmeiras','Av. Brasil','Rua Sete de Setembro','Alameda Santos','Rua João Pereira']
LOJ=['shopee','ml','amazon','correios','shein','magalu','loggi','jadlog','ali','mao']
NOMEL={'shopee':['SHOPEE XPRESS','Shopee','SPX'],'ml':['mercado livre','MERCADO ENVIOS','Mercado Livre'],'amazon':['amazon.com.br','Amazon Logistics'],'correios':['CORREIOS','SEDEX','PAC CORREIOS'],'shein':['SHEIN'],'magalu':['Magalu Entregas','magalu'],'loggi':['Loggi'],'jadlog':['JADLOG'],'ali':['AliExpress','CAINIAO'],'mao':['']}
def codigo(j):
    d=lambda k:''.join(R.choice('0123456789') for _ in range(k));c='ABCDEFGHJKLMNPQRSTUVWXYZ'
    return{'shopee':'BR'+d(12)+R.choice(c),'ml':'4'+d(10),'amazon':'TBR'+d(9),'correios':R.choice(['QB','NL','AA','OT'])+d(9)+'BR','shein':'LP'+d(14)+'BR','magalu':d(18),'loggi':'LGG'+d(9),'jadlog':d(14),'ali':'LP00'+d(12),'mao':''}[j]
def img128(c):return barcode.get('code128',c,writer=ImageWriter()).render({'write_text':False,'module_height':16,'quiet_zone':2})
def imgqr(t):q=qrcode.QRCode(border=2,box_size=6);q.add_data(t);q.make();return q.make_image().convert('RGB')
def etiqueta(j,dest,end,cod):
    W=900;H=R.choice([1100,1200,1350]);mao=j=='mao';e=Image.new('RGB',(W,H),(244,240,228) if mao else 'white');d=ImageDraw.Draw(e);reg,neg=R.choice(LET)
    cor=(30,40,110) if mao else tuple([R.choice([0,0,0,40,80])]*3)
    if mao:reg=neg=R.choice(MAO) if MAO else reg
    F=lambda s,b=0:ImageFont.truetype(neg if b else reg,s)
    def tx(x,y,t,s,b=0,mw=None):
        mw=mw or W-x-30;f=F(s,b)
        while f.getlength(t)>mw and s>20:s-=1;f=F(s,b)
        d.text((x,y),t,font=f,fill=cor);return y+int(s*1.42)
    s=R.choice([30,34,38,42]) if not mao else R.choice([48,56]);y=30
    rot=R.choice(['DESTINATÁRIO','Destinatário:','DESTINATARIO','Entregar para:','DEST:','Recebedor'] if not FINAL else ['DESTINATÁRIO / RECIPIENT','Ship to:','Para:','Destinatario','ENTREGA','Entregar a'])
    if F3:rot=R.choice(['Destinatário(a):','NOME:','Cliente:','Nome do destinatário','RECEIVER','ENTREGAR PARA','A/C:','DESTINATARIO'])
    if F4:rot=R.choice(['DESTINO','Endereço de entrega','Dados do destinatário','Entrega para:','Comprador(a):','DESTINATÁRIO','Quem recebe'])
    rl=['Loja Central Ltda','Moda Bella Confecções','Tech Imports','Casa & Cia','Carlos Eduardo Pinto ME','Livraria Aurora'];rend=[R.choice(['Av. Paulista, 1500 sala 804','Rua do Comércio, 45 loja 3','Rod. Anhanguera km 21 galpão 5','Rua XV de Novembro, 1204 apto 32']),R.choice(['São Paulo - SP 01310-100','Cajamar - SP 07776-000','Extrema/MG 37640-000'])]
    def cab(y):
        if mao:return y
        y=tx(40,y,R.choice(NOMEL[j]),R.choice([46,54,64]),1)
        return y+8
    def bar(y):
        if not cod:return y
        x=R.random();alt=R.choice([130,170,210])
        if x<.75:
            e.paste(img128(cod).resize((R.choice([620,740,800]),alt)),(50,y));y+=alt+4;y=tx(230,y,cod if R.random()<.6 or j!='correios' else f'{cod[:2]} {cod[2:5]} {cod[5:8]} {cod[8:11]} {cod[11:]}',34)
        if x>.6:
            q=imgqr(cod if j!='ml' else json.dumps({'id':cod,'t':'lm'})).resize((230,230));e.paste(q,(W-270,y));y=max(y,tx(40,y,'Pedido: '+str(R.randint(10**9,10**10)),28));y=tx(40,y,'Peso: %.1f kg'%(R.random()*5),28);y=tx(40,y,R.choice(['Data: 12/11/2026','NF: %d'%R.randint(1000,99999)]),28)+90
        return y+10
    def des(y):
        inline=R.random()<.25 and not mao
        if mao and R.random()<.5:y=tx(40,y,dest,s,0)
        elif inline:y=tx(40,y,rot.rstrip(':')+': '+dest,s,1)
        else:y=tx(40,y,rot if not mao else 'Para:',max(24,s-6),1);y=tx(40,y,dest,s+R.choice([0,4,8]),R.random()<.5)
        for t in end:y=tx(40,y,t,s)
        return y+16
    def reme(y):
        y=tx(40,y,R.choice(['Origem:','LOJISTA','Devolver para:','Expedidor','REMETENTE'] if F4 else ['Vendedor:','REMETENTE:','SENDER','Remetente / From'] if F3 else ['REMETENTE','Remetente:','De:'] if FINAL else ['REMETENTE','Remetente:']),26,1);y=tx(40,y,R.choice(rl),26)
        for t in rend:y=tx(40,y,t,26)
        return y+12
    ordem={0:[cab,bar,des,reme],1:[cab,des,bar,reme],2:[cab,reme,bar,des],3:[cab,bar,des]}[R.choice([0,0,1,2,3])]
    if mao:ordem=[des,reme] if R.random()<.5 else [des]
    for f in ordem:
        y=f(y)
        if not mao:d.line((10,y-6,W-10,y-6),fill=cor,width=3)
    if not mao:d.rectangle((8,8,W-9,min(H-9,y+20)),outline=cor,width=4)
    return e.crop((0,0,W,min(H,y+40)))
def foto(e): # como sai na câmera do porteiro
    f=R.random();niv='boa' if f<.4 else 'media' if f<.8 else 'ruim';k={'boa':.35,'media':1,'ruim':1.8}[niv]
    if R.random()<.35*k: # papel amassado
        a,b,w=R.uniform(1,4)*k,R.uniform(1,4)*k,R.uniform(90,220);m=[];st=60
        g=lambda x,y:(x+a*math.sin(y/w*3),y+b*math.sin(x/w*3))
        for y in range(0,e.height,st):
            for x in range(0,e.width,st):
                x2,y2=min(x+st,e.width),min(y+st,e.height);m.append(((x,y,x2,y2),(*g(x,y),*g(x,y2),*g(x2,y2),*g(x2,y))))
        e=e.transform(e.size,Image.MESH,m,Image.BICUBIC,fillcolor='white')
    larg=int(R.uniform(*{'boa':(760,980),'media':(560,860),'ruim':(430,640)}[niv]));e=e.resize((larg,int(e.height*larg/e.width)),Image.LANCZOS).convert('RGBA')
    p=lambda:R.uniform(0,.045)*k; w,h=e.size # perspectiva
    q=[(p()*w,p()*h),(p()*w,h-p()*h),(w-p()*w,h-p()*h),(w-p()*w,p()*h)];q=[(-x if i<2 else 2*w-x,-y if i in(0,3) else 2*h-y) for i,(x,y) in enumerate(q)]
    M=Image.new('RGBA',(w,h));e=e.transform((w,h),Image.QUAD,[c for pt in q for c in pt],Image.BICUBIC,fillcolor=(0,0,0,0))
    e=e.rotate(R.gauss(0,4*k),expand=True,resample=Image.BICUBIC)
    bg=Image.new('RGB',(1080,1440),R.choice([(150,110,70),(176,137,96),(90,90,95),(210,205,200),(40,40,46)]))
    if e.height>1420 or e.width>1070:e.thumbnail((1070,1420),Image.LANCZOS)
    bg.paste(e,(max(0,(1080-e.width)//2+R.randint(-30,30)),max(0,(1440-e.height)//2)),e)
    if R.random()<.3*k: # reflexo do plástico
        g=Image.new('L',bg.size,0);dd=ImageDraw.Draw(g);x=R.randint(100,900);dd.line((x,0,x+R.randint(-300,300),1440),fill=int(110*min(k,1.6)),width=R.randint(30,110));bg=ImageChops.add(bg,Image.merge('RGB',[g.filter(ImageFilter.GaussianBlur(25))]*3))
    if R.random()<.35*k: # sombra da mão
        g=Image.new('L',bg.size,255);dd=ImageDraw.Draw(g);x=R.randint(0,1000);dd.polygon([(x,0),(1080,0),(1080,1440),(x+R.randint(-400,300),1440)],fill=R.randint(90,170));bg=ImageChops.multiply(bg,Image.merge('RGB',[g.filter(ImageFilter.GaussianBlur(30))]*3))
    bg=ImageEnhance.Brightness(bg).enhance(R.uniform(*{'boa':(.8,1.1),'media':(.5,1.15),'ruim':(.3,1.2)}[niv]));bl=R.uniform(0,.9)*k
    if bl>.3:bg=bg.filter(ImageFilter.GaussianBlur(bl))
    if R.random()<.5:bg=Image.blend(bg,Image.effect_noise(bg.size,40).convert('RGB'),.05*k)
    return bg,niv
casos=[]
for i in range(N):
    j=R.choice(LOJ+['shopee','ml','ml','correios']);a=R.choice(com);n=R.choice(a['m'])['n'];x=R.random();rua,num=R.choice(RUAS),R.choice([100,250,1200,58]);u=a['u']
    donos=lambda z:{q['u'] for q in apts for m in q['m'] if semac(z).lower()==semac(m['n']).lower()}
    if x<.55:t,quer='morador e apto',a['u']
    elif x<.66:t,quer,u='morador sem apto',a['u'],''
    elif x<.80: # parente que não tem cadastro
        t='sem cadastro, com apto';a=R.choice(apts);u=quer=a['u'];n=nome(R)
        if a['m'] and R.random()<.6:n=R.choice(PN)+' '+a['m'][0]['n'].split()[-1]
        while existe(n):n=nome(R)
    elif x<.86:t,quer,u='sem cadastro e sem apto',None,'';n=nome(R)
    elif x<.93:
        t,quer='nome de um, apto de outro',None;b=R.choice([q for q in com if q['u'] not in donos(n)]);u=b['u']
    else:t,quer='não é deste prédio',None;n=nome(R);u=R.choice(['1509','2103','1','23','1411','42'])
    if t=='sem cadastro e sem apto' or t=='não é deste prédio':
        while existe(n):n=nome(R)
    if t=='morador sem apto' and len(donos(n))>1:quer=None
    if REAL:
        from reais import real
        j=R.choice(['ml','ml','ml','shopee','shopee','shopee','correios','correios','formulario','loja']);cod=codigo({'formulario':'mao','loja':'jadlog'}.get(j,j));im,niv=foto(real(j,jeito(n),u,rua,num,cod,globals()))
    else:cod=codigo(j);im,niv=foto(etiqueta(j,jeito(n),ende(u,rua,num),cod))
    im.save(f'{D}/{i:03d}.jpg',quality=R.choice([70,80,88]))
    casos.append({'i':i,'t':t,'quer':quer,'dono':a['u'] if t!='sem cadastro e sem apto' and t!='não é deste prédio' else None,'nome':n,'u':u,'cod':cod,'loja':j,'foto':niv})
json.dump(casos,open(D+'/casos.json','w'),ensure_ascii=False)
