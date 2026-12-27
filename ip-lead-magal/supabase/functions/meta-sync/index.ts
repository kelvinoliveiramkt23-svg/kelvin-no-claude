// IP Lead · Magal em Portugal — sincronização com o Meta (Supabase Edge Function)
//
// Vai buscar ao Meta os leads novos do formulário e os resultados da campanha,
// e guarda-os na base de dados. Corre sozinha a cada 10 minutos (ver cron.sql)
// e também quando alguém carrega em "Atualizar" no IP Lead.
//
// Segredos (Supabase → Edge Functions → Secrets):
//   META_TOKEN        token de um utilizador do sistema do Business Manager
//   META_PAGE_ID      217452774784013  (página Magal em Portugal)
//   META_FORM_IDS     1716838523374420 (vários separados por vírgula)
//   META_CAMPAIGN_IDS 120249387376480539 (vários separados por vírgula)
//   GRAPH_VERSION     opcional, por omissão v23.0
// SUPABASE_URL e a chave de serviço já existem em todas as funções.

import { createClient } from "npm:@supabase/supabase-js@2";

const GRAPH = `https://graph.facebook.com/${Deno.env.get("GRAPH_VERSION") || "v23.0"}`;
const env = (k: string) => (Deno.env.get(k) || "").trim();
const list = (k: string) => env(k).split(",").map((s) => s.trim()).filter(Boolean);

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-cron-secret",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

async function graph(path: string, token: string, params: Record<string, string> = {}) {
  const url = new URL(path.startsWith("http") ? path : `${GRAPH}/${path}`);
  if (!path.startsWith("http")) {
    for (const [k, v] of Object.entries(params)) url.searchParams.set(k, v);
    url.searchParams.set("access_token", token);
  }
  const r = await fetch(url);
  const body = await r.json();
  if (!r.ok || body.error) throw new Error(`Meta: ${body?.error?.message || r.status}`);
  return body;
}

async function graphAll(path: string, token: string, params: Record<string, string>) {
  const out: any[] = [];
  let page = await graph(path, token, params);
  for (let i = 0; i < 50; i++) {
    out.push(...(page.data || []));
    if (!page.paging?.next) break;
    page = await graph(page.paging.next, token);
  }
  return out;
}

// Os nomes das perguntas vêm do formulário; encontra-as por palavras-chave.
function mapLead(l: any) {
  const r: Record<string, string> = {};
  for (const f of l.field_data || []) r[f.name] = (f.values || [])[0] ?? "";
  const pick = (...keys: string[]) => {
    const k = Object.keys(r).find((n) => keys.some((x) => n.toLowerCase().includes(x)));
    return k ? r[k] : null;
  };
  return {
    id: String(l.id),
    created_time: l.created_time,
    form_id: l.form_id ?? null,
    ad_id: l.ad_id ?? null,
    ad_name: l.ad_name ?? null,
    campaign_id: l.campaign_id ?? null,
    platform: l.platform ?? null,
    full_name: pick("full_name", "nome") ,
    email: pick("email"),
    whatsapp: pick("whatsapp", "phone", "telefone"),
    residencia: pick("residenc", "cplp"),
    irs: pick("irs"),
    efetivo: pick("efetivo"),
    respostas: r,
  };
}

const leadsOf = (actions: any[] = []) => {
  const a = actions.find((x) => x.action_type === "onsite_conversion.lead_grouped") ||
    actions.find((x) => x.action_type === "lead");
  return a ? Number(a.value) || 0 : 0;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  // Chave de serviço: SUPABASE_SECRET_KEYS (atual); SUPABASE_SERVICE_ROLE_KEY só como recurso (legado, sai em 2027).
  let serviceKey = "";
  try { const k = JSON.parse(env("SUPABASE_SECRET_KEYS") || "{}"); serviceKey = k.default || (Object.values(k)[0] as string) || ""; } catch (_) { /* segue */ }
  if (!serviceKey) serviceKey = env("SUPABASE_SERVICE_ROLE_KEY");
  const db = createClient(env("SUPABASE_URL"), serviceKey, { auth: { persistSession: false } });

  // Só o cron (com a chave guardada no Vault do Supabase) ou alguém com sessão iniciada no IP Lead
  // pode pedir uma sincronização.
  const cronKey = req.headers.get("x-cron-secret") || "";
  let cronOk = false;
  if (cronKey) {
    const { data } = await db.rpc("iplead_cron_ok", { chave: cronKey });
    cronOk = data === true;
  }
  if (!cronOk) {
    const jwt = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
    const { data } = jwt ? await db.auth.getUser(jwt) : { data: { user: null } };
    if (!data?.user) return json({ error: "Sem autorização" }, 401);
  }

  try {
    const token = env("META_TOKEN") || env("META TOKEN");
    if (!token) throw new Error("Falta o segredo META_TOKEN");

    // Os leads leem-se com o token da página.
    let pageToken = token;
    if (env("META_PAGE_ID")) {
      try {
        const p = await graph(env("META_PAGE_ID"), token, { fields: "access_token" });
        if (p.access_token) pageToken = p.access_token;
      } catch (_) { /* sem token de página: usa o token do utilizador do sistema */ }
    }

    // 1) Leads novos: desde o último guardado, menos 1 dia de margem.
    const { data: last } = await db.from("leads").select("created_time").order("created_time", { ascending: false }).limit(1);
    const since = last?.[0] ? Math.floor(Date.parse(last[0].created_time) / 1000) - 86400 : 0;
    let novos = 0;
    for (const formId of list("META_FORM_IDS")) {
      const params: Record<string, string> = {
        fields: "id,created_time,ad_id,ad_name,campaign_id,form_id,platform,field_data",
        limit: "100",
      };
      if (since > 0) params.filtering = JSON.stringify([{ field: "time_created", operator: "GREATER_THAN", value: since }]);
      const rows = (await graphAll(`${formId}/leads`, pageToken, params)).map((l) => ({ ...mapLead(l), form_id: formId }));
      if (rows.length) {
        const { error, count } = await db.from("leads").upsert(rows, { onConflict: "id", ignoreDuplicates: true, count: "exact" });
        if (error) throw error;
        novos += count || 0;
      }
    }

    // 2) Resultados da campanha por dia e por plataforma.
    for (const cid of list("META_CAMPAIGN_IDS")) {
      const fields = "spend,impressions,inline_link_clicks,actions,account_currency";
      const dias = await graphAll(`${cid}/insights`, token, { fields, time_increment: "1", date_preset: "maximum", limit: "500" });
      if (dias.length) {
        const { error } = await db.from("campanha_dia").upsert(dias.map((d) => ({
          campaign_id: cid, dia: d.date_start, moeda: d.account_currency || "EUR",
          investimento: Number(d.spend) || 0, impressoes: Number(d.impressions) || 0,
          cliques: Number(d.inline_link_clicks) || 0, leads: leadsOf(d.actions),
        })), { onConflict: "campaign_id,dia" });
        if (error) throw error;
      }
      // Orçamento e estado da campanha (o Meta devolve o orçamento em cêntimos)
      const info = await graph(cid, token, { fields: "name,effective_status,daily_budget,lifetime_budget,account_id" });
      const moeda = dias[0]?.account_currency || "EUR";
      {
        const { error } = await db.from("campanha_info").upsert({
          campaign_id: cid, nome: info.name ?? null, estado: info.effective_status ?? null,
          orcamento_diario: info.daily_budget != null ? Number(info.daily_budget) / 100 : null,
          orcamento_total: info.lifetime_budget != null && Number(info.lifetime_budget) > 0 ? Number(info.lifetime_budget) / 100 : null,
          moeda, atualizado_em: new Date().toISOString(),
        }, { onConflict: "campaign_id" });
        if (error) throw error;
      }
      // Plataformas por dia (para o filtro de datas do painel)
      const platDias = await graphAll(`${cid}/insights`, token, { fields, breakdowns: "publisher_platform", time_increment: "1", date_preset: "maximum", limit: "500" });
      if (platDias.length) {
        const { error } = await db.from("campanha_plataforma_dia").upsert(platDias.map((d) => ({
          campaign_id: cid, dia: d.date_start, plataforma: d.publisher_platform,
          investimento: Number(d.spend) || 0, impressoes: Number(d.impressions) || 0,
          cliques: Number(d.inline_link_clicks) || 0, leads: leadsOf(d.actions),
        })), { onConflict: "campaign_id,dia,plataforma" });
        if (error) throw error;
      }
      const plats = await graphAll(`${cid}/insights`, token, { fields, breakdowns: "publisher_platform", date_preset: "maximum", limit: "50" });
      if (plats.length) {
        const { error } = await db.from("campanha_plataforma").upsert(plats.map((d) => ({
          campaign_id: cid, plataforma: d.publisher_platform,
          investimento: Number(d.spend) || 0, impressoes: Number(d.impressions) || 0,
          cliques: Number(d.inline_link_clicks) || 0, leads: leadsOf(d.actions), atualizado_em: new Date().toISOString(),
        })), { onConflict: "campaign_id,plataforma" });
        if (error) throw error;
      }
    }

    await db.from("sincronizacao").upsert({ id: 1, ultima: new Date().toISOString(), novos, erro: null });
    return json({ ok: true, novos });
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    await db.from("sincronizacao").upsert({ id: 1, ultima: new Date().toISOString(), erro: msg });
    return json({ ok: false, error: msg }, 500);
  }
});
