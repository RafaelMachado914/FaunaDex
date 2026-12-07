# FaunaDex 1.2 — publicação e login Google

Console web responsivo, carcaça roxa e visor retrô. A coleção começa vazia, sem modo demo e sem criaturas pré-cadastradas. As fichas e as fotos reais (JPEG reduzido a até 640 px) são salvas no Supabase e vinculadas ao usuário autenticado. A arena compara dois animais da coleção; as regras são fictícias. O reconhecimento pode errar a espécie.

## 1. Crie o Supabase

1. Entre em https://supabase.com/dashboard e crie um projeto.
2. Abra **SQL Editor → New query**, copie TODO o conteúdo de `supabase.sql` e clique **Run**. Isso cria a tabela `animals` com Row Level Security, sem inserir animais.
3. No botão **Connect** ou nas configurações de API do projeto, copie a URL do projeto (`https://<projeto>.supabase.co`) e a chave **publishable** (ou a chave legada `anon`). Não use a chave `service_role` nem uma chave `secret`: a chave pública será enviada ao navegador.

## 2. Ative login Google

1. Entre em https://console.cloud.google.com/ e crie/selecione um projeto.
2. Em Google Auth Platform, configure Branding (nome FaunaDex e e-mail de suporte), Audience (External, se sua conta não for de organização) e os usuários de teste, incluindo seu Gmail, caso esteja em Testing. Em Data Access, use os escopos básicos `openid`, `email` e `profile`.
3. Em Clients, crie um OAuth client ID do tipo **Web application**. No campo Authorized redirect URIs, inclua a URL de callback do Supabase: `https://<projeto>.supabase.co/auth/v1/callback`. Copie exatamente a URL apresentada pelo Supabase em Authentication → Sign In / Providers → Google. Em Authorized JavaScript origins, inclua `http://localhost:3000`. Inclua o endereço HTTPS do Render após obtê-lo.
4. Copie Client ID e Client Secret. Em Supabase → Authentication → Sign In / Providers → Google, habilite Google e cole esses valores. Salve. Não coloque o segredo Google no código nem no GitHub.
5. Em Supabase → Authentication → URL Configuration, adicione `http://localhost:3000/` à lista Redirect URLs; ajuste Site URL para `http://localhost:3000` durante o teste local. Quando o Render estiver online, use o URL HTTPS dele como Site URL e acrescente também `https://SEU-SITE.onrender.com/` em Redirect URLs. Não use curingas desnecessários.
6. Se o aplicativo Google estiver em Testing, só os usuários de teste poderão entrar; publique o app no Google Auth Platform se quiser ampliar o acesso, seguindo as exigências indicadas pelo Google.

Documentação: https://supabase.com/docs/guides/auth/social-sign-in/auth-google e https://supabase.com/docs/guides/auth/redirect-urls

## 3. Teste local

Instale Node.js 22 ou superior. Extraia este projeto, abra a pasta que contém `package.json` no VS Code e copie `.env.example` para `.env` (no PowerShell: `Copy-Item .env.example .env`). Preencha as variáveis:

```dotenv
OPENAI_API_KEY=COLE_SUA_CHAVE_OPENAI
OPENAI_MODEL=gpt-4.1-mini
SUPABASE_URL=https://SEU_PROJETO.supabase.co
SUPABASE_PUBLISHABLE_KEY=COLE_A_CHAVE_PUBLICA
ALLOWED_EMAILS=seu.email@gmail.com
SCANS_PER_USER_PER_DAY=20
SCANS_TOTAL_PER_DAY=100
HOST=0.0.0.0
```

Também é possível preencher os campos privados em `config.js` em vez de `.env`; as variáveis de ambiente têm precedência. Os dois arquivos privados estão ignorados no Git. Não há dependências Node para instalar; o cliente Supabase é carregado no navegador via CDN oficial e requer internet. Execute `npm start` e abra `http://localhost:3000`. Não use Live Server.

Faça login com Google, fotografe um animal, identifique e registre. Entre com a mesma conta em outro dispositivo para consultar a coleção. As fotos são enviadas à OpenAI para análise e ao Supabase somente para registro. Não fotografe pessoas nem perturbe animais. Não é necessário MySQL ou XAMPP.

## 4. Publique no GitHub e Render

Crie um repositório vazio no GitHub. Na pasta deste projeto:

```sh
git init
git add .
git status
git commit -m "FaunaDex com login e colecao na nuvem"
git branch -M main
git remote add origin https://github.com/SEU_USUARIO/FaunaDex.git
git push -u origin main
```

Confira antes do commit que `.env` e `config.js` não aparecem entre os arquivos a enviar. Se a chave já foi publicada em algum momento, revogue-a e gere outra.

Abra https://dashboard.render.com/ → New → Web Service → selecione o repositório. Runtime Node, branch main, Root Directory vazio (se `package.json` estiver na raiz), Build Command `npm install`, Start Command `npm start`, instância Free se disponível. Em Environment, adicione as variáveis do exemplo acima, sem aspas, e `NODE_VERSION=22.16.0`. O Render fornece `PORT`, não precisa definir. Você também pode usar New → Blueprint com o `render.yaml` incluso, preenchendo os valores solicitados.

Após o deploy, copie seu endereço HTTPS do Render. Finalize a configuração de URLs do Google e Supabase do passo 2. Abra o endereço no celular e permita acesso à câmera. O backend está configurado para escutar em `0.0.0.0` e usar `process.env.PORT`. O endpoint `/health` é próprio para health checks. GitHub Pages não executa o servidor Node.

## 5. Segurança e limites

- Identificação exige um token válido do Supabase, validado no servidor. A lista `ALLOWED_EMAILS` autoriza somente os e-mails informados a consumir a API. Se estiver vazia, nenhum usuário pode usar o scanner. Adicione outros e-mails separados por vírgula. `*` libera todas as contas verificadas, o que NÃO é recomendado para um projeto pessoal com API paga.
- Limite padrão de 20 análises por conta e 100 totais por dia UTC; chamadas aceitas contam mesmo se a análise falhar. Contadores em memória reiniciam com o processo, inclusive em suspensão/redeploy, e não são compartilhados entre instâncias. Para produção pública, use limitação persistente, monitoramento, cotas e proteção contra abuso. Configure limites/alertas do projeto OpenAI e acompanhe o consumo; a assinatura ChatGPT não inclui créditos de API.
- A chave OpenAI permanece no servidor. A chave pública Supabase não é um segredo; as políticas RLS isolam os registros por conta. O login não exige escopos de acesso à sua caixa de e-mail ou arquivos Google.
- As imagens ficam no banco como JPEG comprimido, sem armazenamento local como fonte principal. Isso simplifica o MVP, mas para coleções grandes use Supabase Storage privado e paginação. O carregamento atual busca até o limite de linhas do projeto (normalmente 1000).
- As coleções locais das versões antigas não são importadas. Esta versão começa vazia. Os animais podem ser excluídos na ficha. Não foi implementado um mecanismo de exclusão completa da conta; o administrador pode excluir um usuário no Supabase, o que também exclui os registros associados.
- É necessário internet. A câmera ao vivo requer HTTPS (ou localhost) e permissão. A galeria/captura nativa continua disponível como alternativa.

## Controles

Direcional: navegar. A: confirmar. Botão de câmera: abrir câmera, capturar, identificar. Botões inferiores: esquerda voltar, direita menu inicial. Teclado: setas, A ou Enter, C para câmera, Esc para voltar. Também pode tocar na tela. Para sair da conta, selecione SAIR no menu.

## Regras

Água > Terra > Ar > Híbrido > Água. Vantagem ×1,30; desvantagem ×0,80; demais ×1,00. Poder base 1–50, variação de ±10%. Simulação fictícia, sem combate real.

## Testes

`npm test` executa os testes de regras e os testes de autenticação HTTP simulada. A integração real requer credenciais e configuração do Google/Supabase/OpenAI.
