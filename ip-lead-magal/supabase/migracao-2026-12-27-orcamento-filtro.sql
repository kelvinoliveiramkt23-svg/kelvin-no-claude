-- IP Lead · Magal — atualização de 27/12/2026: orçamento diário e filtro de datas.
-- Corra uma vez no SQL Editor de um projeto que já tem o schema.sql anterior.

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

grant select on public.campanha_info, public.campanha_plataforma_dia to authenticated;
grant all on public.campanha_info, public.campanha_plataforma_dia to service_role;
alter table public.campanha_info enable row level security;
alter table public.campanha_plataforma_dia enable row level security;
drop policy if exists "ler com sessao" on public.campanha_info;
create policy "ler com sessao" on public.campanha_info for select to authenticated using (true);
drop policy if exists "ler com sessao" on public.campanha_plataforma_dia;
create policy "ler com sessao" on public.campanha_plataforma_dia for select to authenticated using (true);
