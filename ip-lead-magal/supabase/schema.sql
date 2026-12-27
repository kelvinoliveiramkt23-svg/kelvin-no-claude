-- IP Lead · Magal em Portugal — base de dados (Supabase / Postgres)
-- Cole este ficheiro inteiro no SQL Editor do Supabase e carregue em "Run".
-- Pode correr de novo sem perder dados.

-- ---------- Leads que vêm do formulário do Meta ----------
create table if not exists public.leads (
  id            text primary key,              -- id do lead no Meta
  created_time  timestamptz not null,
  form_id       text,
  ad_id         text,
  ad_name       text,
  campaign_id   text,
  platform      text,                          -- fb / ig
  full_name     text,
  email         text,
  whatsapp      text,
  residencia    text,                          -- possui título de residência / CPLP?
  irs           text,                          -- já declarou o IRS de 2026?
  efetivo       text,                          -- é efetivo no trabalho?
  respostas     jsonb not null default '{}'::jsonb,
  inserted_at   timestamptz not null default now()
);
create index if not exists leads_created_idx on public.leads (created_time desc);

-- ---------- Seguimento de cada lead (envios e estado) ----------
create table if not exists public.contactos (
  lead_id        text primary key references public.leads(id) on delete cascade,
  passo          int  not null default 0,      -- quantas mensagens da sequência já foram enviadas
  ultimo_envio   timestamptz,
  envios         jsonb not null default '{}'::jsonb,  -- {"1": "2026-12-19T10:00:00Z", ...}
  estado         text not null default '' check (estado in ('', 'respondeu', 'fechou', 'sem_interesse')),
  nota           text,
  atualizado_em  timestamptz not null default now(),
  atualizado_por uuid default auth.uid()
);

-- ---------- Sequência de mensagens configurável ----------
create table if not exists public.mensagens (
  id     uuid primary key default gen_random_uuid(),
  ordem  int  not null,
  nome   text not null,
  dias   int  not null default 0 check (dias between 0 and 60),
  texto  text not null default '',
  ativo  boolean not null default true
);

-- ---------- Resultados da campanha (escritos pela sincronização) ----------
create table if not exists public.campanha_dia (
  campaign_id  text not null,
  dia          date not null,
  moeda        text,
  investimento numeric not null default 0,
  impressoes   int not null default 0,
  cliques      int not null default 0,
  leads        int not null default 0,
  primary key (campaign_id, dia)
);

create table if not exists public.campanha_plataforma (
  campaign_id  text not null,
  plataforma   text not null,
  investimento numeric not null default 0,
  impressoes   int not null default 0,
  cliques      int not null default 0,
  leads        int not null default 0,
  atualizado_em timestamptz not null default now(),
  primary key (campaign_id, plataforma)
);

-- Orçamento e estado de cada campanha (escritos pela sincronização)
create table if not exists public.campanha_info (
  campaign_id      text primary key,
  nome             text,
  estado           text,
  orcamento_diario numeric,
  orcamento_total  numeric,
  moeda            text,
  atualizado_em    timestamptz not null default now()
);

-- Resultados por plataforma e por dia, para o filtro de datas
create table if not exists public.campanha_plataforma_dia (
  campaign_id  text not null,
  dia          date not null,
  plataforma   text not null,
  investimento numeric not null default 0,
  impressoes   int not null default 0,
  cliques      int not null default 0,
  leads        int not null default 0,
  primary key (campaign_id, dia, plataforma)
);

create table if not exists public.sincronizacao (
  id         int primary key default 1 check (id = 1),
  ultima     timestamptz,
  novos      int,
  erro       text
);
insert into public.sincronizacao (id) values (1) on conflict do nothing;

-- ---------- Acesso pela API (necessário quando o projeto não dá acesso automático às tabelas novas) ----------
grant usage on schema public to anon, authenticated, service_role;
grant all on all tables in schema public to service_role;
grant select on public.leads, public.contactos, public.mensagens, public.campanha_dia, public.campanha_plataforma, public.campanha_info, public.campanha_plataforma_dia, public.sincronizacao to authenticated;
grant insert, update, delete on public.contactos, public.mensagens to authenticated;

-- ---------- Segurança: só quem tem conta e sessão iniciada vê os dados ----------
alter table public.leads               enable row level security;
alter table public.contactos           enable row level security;
alter table public.mensagens           enable row level security;
alter table public.campanha_dia        enable row level security;
alter table public.campanha_plataforma enable row level security;
alter table public.sincronizacao       enable row level security;
alter table public.campanha_info       enable row level security;
alter table public.campanha_plataforma_dia enable row level security;

do $$
declare t text;
begin
  foreach t in array array['leads','contactos','mensagens','campanha_dia','campanha_plataforma','campanha_info','campanha_plataforma_dia','sincronizacao'] loop
    execute format('drop policy if exists "ler com sessao" on public.%I', t);
    execute format('create policy "ler com sessao" on public.%I for select to authenticated using (true)', t);
  end loop;
end $$;

-- A equipa escreve o seguimento e as mensagens; leads e campanha só a sincronização (service role).
drop policy if exists "equipa escreve" on public.contactos;
create policy "equipa escreve" on public.contactos for all to authenticated using (true) with check (true);
drop policy if exists "equipa escreve" on public.mensagens;
create policy "equipa escreve" on public.mensagens for all to authenticated using (true) with check (true);

-- Atualizações em tempo real no ecrã de toda a equipa
do $$
begin
  begin execute 'alter publication supabase_realtime add table public.leads';     exception when others then null; end;
  begin execute 'alter publication supabase_realtime add table public.contactos'; exception when others then null; end;
  begin execute 'alter publication supabase_realtime add table public.mensagens'; exception when others then null; end;
end $$;

-- ---------- Mensagens iniciais (só se ainda não houver nenhuma) ----------
insert into public.mensagens (ordem, nome, dias, texto)
select * from (values
  (1, '1.º contacto', 0, E'Olá {primeiro_nome}! 👋 Aqui é da Magal em Portugal 🚗\n\nRecebemos o seu pedido de financiamento automóvel. Para preparar a sua simulação, diga-me:\n• Que tipo de carro procura?\n• Quanto gostaria de pagar por mês, mais ou menos?\n\nTemos mais de 190 carros em stock e estamos em campanha de queima de stock!'),
  (2, 'Follow-up 1', 1, E'Oi {primeiro_nome}, tudo bem? 😊 Passando para saber se conseguiu ver a minha mensagem.\n\nPosso enviar-lhe algumas opções de carros dentro do seu orçamento, com a simulação do financiamento?'),
  (3, 'Follow-up 2', 3, E'{primeiro_nome}, ainda está à procura de carro? 🚘\n\nCom título de residência e IRS declarado a aprovação costuma ser rápida. Faço a sua simulação sem compromisso, é só responder a esta mensagem.'),
  (4, 'Follow-up 3', 7, E'Olá {primeiro_nome}, este é o meu último contacto para não incomodar 🙂\n\nSe ainda quiser trocar de carro, responda a esta mensagem e eu ajudo. A campanha de queima de stock está a acabar!')
) as v(ordem, nome, dias, texto)
where not exists (select 1 from public.mensagens);
