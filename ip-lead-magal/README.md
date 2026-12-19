# IP Lead · Magal em Portugal

O IP Lead é o gestor de leads do Magal, fora do Claude. Funciona assim:

- **Site:** esta pasta, publicada pelo GitHub Pages em
  `https://kelvinoliveiramkt23-svg.github.io/kelvin-no-claude/ip-lead-magal/`
- **Login e dados:** Supabase (plano gratuito). Os leads, os envios e as mensagens ficam lá.
  Sem sessão iniciada a página não mostra nada.
- **Meta → Supabase:** a função `meta-sync` vai buscar os leads novos e os resultados da campanha.
  Corre sozinha a cada 10 minutos e também quando alguém carrega em **Atualizar**.

O repositório é público, mas não tem dados nem segredos. Os segredos ficam no Supabase.

## Instalação (uma vez, cerca de 30 minutos)

### 1. Criar o projeto Supabase
1. Em [supabase.com](https://supabase.com) → **New project**. Use a região **Europe (Frankfurt ou Paris)**,
   porque os dados são de pessoas na UE (RGPD).
2. **SQL Editor** → cole todo o ficheiro `supabase/schema.sql` → **Run**.
   Isto cria as tabelas, a segurança e as 4 mensagens iniciais.
3. **Authentication → Sign In / Providers**: desligue **Allow new users to sign up**.
   Assim ninguém cria conta sozinho.
4. **Authentication → URL Configuration**: em **Site URL** ponha o link do site (acima).
5. **Authentication → Users → Add user → Send invitation**: convide cada pessoa
   (o cliente e a agência). Cada uma recebe um e-mail, abre o link e escolhe a sua palavra-passe.

### 2. Criar o token do Meta
O token tem de ver a **página Magal em Portugal** (217452774784013) e a **conta ANÚNCIOS KELVIN ADM 2**
(act_1488078496792771).

1. Em [developers.facebook.com](https://developers.facebook.com) crie uma app do tipo **Empresa**
   e associe-a ao portfólio empresarial que tem a conta de anúncios.
2. No Business Manager → **Definições da empresa → Utilizadores do sistema** → crie um
   utilizador do sistema **Administrador**.
3. **Atribuir ativos** a esse utilizador:
   - a conta de anúncios ANÚNCIOS KELVIN ADM 2, com permissão de ver desempenho;
   - a página Magal em Portugal, com permissão de leads.
   Se a página não aparecer, o portfólio ainda não tem acesso a ela: peça acesso de parceiro
   à página no portfólio magalemportugal.
4. Na página: **Definições → Acesso a leads**, confirme que o utilizador do sistema
   (ou a app) tem acesso.
5. No utilizador do sistema → **Gerar novo token**, escolha a app e marque:
   `leads_retrieval`, `pages_show_list`, `pages_read_engagement`, `pages_manage_ads`,
   `ads_read`, `business_management`. Escolha **Nunca expira**. Guarde o token.

### 3. Criar a função de sincronização
1. Supabase → **Edge Functions → Deploy a new function → Via Editor**.
   Nome: `meta-sync`. Cole o ficheiro `supabase/functions/meta-sync/index.ts` → **Deploy**.
2. Na função → **Details**: desligue **Verify JWT** (a função faz a sua própria verificação).
3. **Edge Functions → Secrets** → adicione:

   | Nome | Valor |
   |---|---|
   | `META_TOKEN` | o token do passo 2 |
   | `META_PAGE_ID` | `217452774784013` |
   | `META_FORM_IDS` | `1716838523374420` |
   | `META_CAMPAIGN_IDS` | `120249387376480539` |

   Quando houver uma campanha ou um formulário novo, acrescente o id separado por vírgula.

### 4. Ligar a sincronização automática
1. Abra `supabase/cron.sql` e troque `PROJETO` pelo id do projeto (está no link do Supabase).
   A chave que protege a sincronização é gerada pelo próprio ficheiro e fica no Vault do Supabase.
2. **SQL Editor** → cole → **Run**.

### 5. Ligar o site ao Supabase
1. Supabase → **Project Settings → API**: copie o **Project URL** e a chave **anon public**.
2. Ponha os dois em `config.js` e faça commit. O GitHub Pages atualiza o site em 1 ou 2 minutos.

### 6. Testar
Abra o site, entre com a sua conta e carregue em **Atualizar**. Os leads do formulário
aparecem em poucos segundos. Se houver um problema com o token do Meta, o erro aparece
no topo da página, ao lado de **Atualizar**.

## Como se usa
Está explicado no *Manual do IP Lead*: o separador **Leads** mostra quem contactar hoje,
o botão verde abre o WhatsApp com a mensagem pronta e regista o envio, e o separador
**Mensagens** configura a sequência de follow-ups.

## Ficheiros
| Ficheiro | Para que serve |
|---|---|
| `index.html` | O IP Lead (login, leads, painel e mensagens) |
| `config.js` | O endereço do Supabase e a chave pública |
| `supabase/schema.sql` | Tabelas, segurança e mensagens iniciais |
| `supabase/functions/meta-sync/index.ts` | Sincronização com o Meta |
| `supabase/cron.sql` | Sincronização automática a cada 10 minutos |
