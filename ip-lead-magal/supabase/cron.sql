-- IP Lead · Magal em Portugal — sincronização automática a cada 10 minutos.
-- Antes de correr: troque PROJETO pelo id do seu projeto Supabase
-- e SEGREDO pela mesma palavra-passe que pôs em CRON_SECRET.

create extension if not exists pg_cron;
create extension if not exists pg_net;

select cron.unschedule('ip-lead-meta-sync')
where exists (select 1 from cron.job where jobname = 'ip-lead-meta-sync');

select cron.schedule(
  'ip-lead-meta-sync',
  '*/10 * * * *',
  $$
  select net.http_post(
    url     := 'https://PROJETO.supabase.co/functions/v1/meta-sync',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', 'SEGREDO'),
    body    := '{}'::jsonb,
    timeout_milliseconds := 60000
  );
  $$
);
