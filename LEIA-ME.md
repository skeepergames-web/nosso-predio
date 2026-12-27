# Nosso Prédio (nome provisório)

App de condomínio para Android: morador e administração, com o mesmo banco de dados.

## O que tem em cada pasta
- `www/`: telas do app
- `banco/banco.sql`: banco de dados e regras de acesso (Supabase)
- `android/`: projeto Android
- `.github/workflows/android.yml`: monta o app na nuvem
- `teste/`: simulação para testar sem Supabase (`npm ci && npm run copiar && npm run teste`, depois abra http://localhost:8787; o código de e-mail é 111222 no cadastro e 333444 na troca de senha)

## Para funcionar
1. **Supabase:** crie um projeto e rode `banco/banco.sql` depois os outros arquivos numerados da pasta `banco/`, uma vez cada e nessa ordem, no SQL Editor.
2. **Chave:** em `www/config.js`, coloque o endereço do projeto e a chave **pública**. Nunca a secreta.
3. **E-mail:** em Authentication, configure um SMTP próprio (Brevo, por exemplo) e, nos modelos "Confirm sign up" e "Reset password", mostre o código `{{ .Token }}`. Sem isso, os moradores não recebem os códigos. Só para os primeiros testes, dá para desligar "Confirm email".
4. **GitHub:** envie este projeto para um repositório **privado**, no ramo `main`. Em Actions, baixe `app-para-testar` e instale no celular.
5. **Primeira ADM:** crie a conta da administração no app e rode no SQL Editor:
   `select interno.criar_condominio('Nome do condomínio', 'email-da-adm@exemplo.com');`
6. A ADM adiciona os moradores pelo app.

## Mudar regras sem atualizar o app
```sql
update condominios set academia_abre = 6, academia_fecha = 22, academia_vagas = 3, academia_dias = 1 where id = 1;
update condominios set academia_aparelhos = '[{"n":"Esteira","q":2},{"n":"Bicicleta","q":1}]' where id = 1;
update condominios set limite_dias = 90 where id = 1;
```

## Play Store
Crie uma chave de assinatura e guarde uma cópia segura. No GitHub, cadastre os segredos `CHAVE_BASE64`, `CHAVE_SENHA` e `CHAVE_NOME`; o arquivo `arquivo-play-store` (.aab) passa a sair pronto. Troque nome e `appId` **antes** da primeira publicação, porque o `appId` não muda depois.

## Ainda falta
- Notificação com o app fechado (Firebase)
- Leitura automática do atestado
- E-mail para a administração a cada pedido
- Política de privacidade e revisão de segurança por um desenvolvedor antes de usar dados reais

## Boletos por e-mail
`email/Codigo.gs` e `email/appsscript.json` são um projeto do Google Apps Script. Ele fica dentro da conta Gmail que recebe os boletos, com permissão **só de leitura**.
1. Em script.google.com, com essa conta, crie um projeto e cole os dois arquivos.
2. Rode `ligar`, autorize e copie o código que aparece no registro.
3. No app, como administração: Boletos, E-mail, **Digitar código**. Em **Autorizar um e-mail**, coloque quem manda os boletos.

**Mais de um prédio na mesma caixa:** crie o segundo condomínio e rode no SQL Editor
`select interno.juntar_predio('Nome do novo', 'Now Smart', array['como ele aparece no e-mail','outro jeito']);`
Depois, a administração dele autoriza o remetente no app. O que não disser de qual prédio é fica em `boletos_sem_predio`, sem aparecer para ninguém.

## Quem é quem
- **Dono** (tabela `donos`): cria prédios, escolhe a administração de cada um e entra em qualquer perfil. Só se adiciona pelo SQL Editor.
- **ADM**, **morador**, **guardião** (consulta a piscina e prepara a sauna) e **porteiro** (encomendas, visitas e consulta de carros): cada conta fica ligada a um prédio só.

## Avisos com o app fechado
O banco põe cada aviso em `push_fila` e chama a Edge Function `avisar` (`supabase/functions/avisar`), que entrega pelo Firebase.
1. No Firebase, crie o projeto, adicione um app Android com o pacote `br.com.nossopredio.app` e coloque o `google-services.json` em `android/app/`.
2. Em Configurações do projeto, Contas de serviço, gere uma chave. O conteúdo vai no segredo `FCM_CONTA` da Edge Function, no Supabase. **Nunca coloque essa chave neste projeto.**
3. A função `avisar` roda com a verificação de JWT desligada.
