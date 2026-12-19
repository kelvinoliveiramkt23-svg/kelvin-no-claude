-- IP Lead · Magal em Portugal — sincronização automática a cada 10 minutos.
-- Antes de correr: troque PROJETO pelo id do seu projeto Supabase (está no link do painel).
-- A chave que protege a função é gerada aqui e fica guardada no Vault: ninguém a escreve à mão.

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- Chave aleatória guardada no Vault (só é criada uma vez)
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'iplead_cron') then
    perform vault.create_secret(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 'iplead_cron');
  end if;
end $$;

-- A função meta-sync confirma a chave com isto (só o service role a pode usar)
create or replace function public.iplead_cron_ok(chave text)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select exists (select 1 from vault.decrypted_secrets where name = 'iplead_cron' and decrypted_secret = chave);
$$;
revoke all on function public.iplead_cron_ok(text) from public, anon, authenticated;
grant execute on function public.iplead_cron_ok(text) to service_role;

select cron.unschedule('ip-lead-meta-sync')
where exists (select 1 from cron.job where jobname = 'ip-lead-meta-sync');

select cron.schedule(
  'ip-lead-meta-sync',
  '*/10 * * * *',
  $job$
  select net.http_post(
    url     := 'https://PROJETO.supabase.co/functions/v1/meta-sync',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'iplead_cron')
    ),
    body    := '{}'::jsonb,
    timeout_milliseconds := 60000
  );
  $job$
);
