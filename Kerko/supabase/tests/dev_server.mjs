// Local stand-in for a Supabase project, for developing the payer web page without Docker.
// Real migrations + real Edge Function code run against a local PostgreSQL (started by scripts/dev-api.sh);
// this file only adds an HTTP layer with the same URLs as Supabase (/rest/v1/..., /functions/v1/...).
// DEVELOPMENT ONLY: the "PostgREST" below shells out to psql and is not meant to be exposed to anyone.
import { spawnSync } from "node:child_process";
import http from "node:http";
import path from "node:path";

const REPO = path.resolve(path.dirname(new URL(import.meta.url).pathname), "../..");
const PSQL = process.env.PSQL ?? "psql";
const PORT = Number(process.env.DEV_API_PORT ?? 54321);
const pgEnv = { ...process.env, PGHOST: "127.0.0.1", PGPORT: process.env.PGPORT ?? "54329", PGUSER: "postgres" };
const BASE = `http://127.0.0.1:${PORT}`;

process.env.SUPABASE_URL = BASE;
process.env.SUPABASE_SERVICE_ROLE_KEY = "dev-service-key";
process.env.KERKO_ENABLE_MOCK_PROVIDER = process.env.KERKO_ENABLE_MOCK_PROVIDER ?? "true";
process.env.MOCK_WEBHOOK_SECRET = "dev-secret";

function sql(query, role = "service_role") {
  const r = spawnSync(PSQL, ["-X", "-q", "-A", "-t", "-d", "kerko", "-v", "ON_ERROR_STOP=1", "-c", `set role ${role}; ${query}`], { env: pgEnv, encoding: "utf8" });
  if (r.status !== 0) return { error: r.stderr.replace(/^ERROR:\s*/m, "").split("\n")[0].replace(/^ERROR:\s*/, "").trim() };
  const lines = r.stdout.split("\n").filter((l) => l.trim() && l.trim() !== "SET");
  return { out: lines[lines.length - 1] ?? "" };
}
const lit = (v) => (typeof v === "number" ? String(v) : `'${String(v).replace(/'/g, "''")}'`);

const handlers = {};
let current;
globalThis.Deno = { env: { get: (k) => process.env[k] }, serve: (h) => { current = h; } };
for (const name of ["checkout-initiate", "provider-webhook", "mock-bank-decision"]) {
  await import(path.join(REPO, "supabase/functions", name, "index.ts"));
  handlers[name] = current;
}

// What the Edge Functions see as "Supabase": service_role access through a fake PostgREST backed by psql.
const realFetch = globalThis.fetch;
globalThis.fetch = async (url, init = {}) => {
  url = String(url);
  if (url.startsWith(`${BASE}/functions/v1/`)) {
    const fn = url.slice(`${BASE}/functions/v1/`.length).split("/")[0];
    return handlers[fn](new Request(url, init));
  }
  if (!url.startsWith(`${BASE}/rest/v1/`)) return realFetch(url, init);
  const rest = url.slice(`${BASE}/rest/v1/`.length);
  const reply = (status, body) => new Response(body === undefined ? null : JSON.stringify(body), { status });
  const fail = (e) => reply(400, { message: e });
  if (rest.startsWith("rpc/")) {
    const fn = rest.slice(4);
    const args = Object.entries(JSON.parse(init.body)).map(([k, v]) => `${k} => ${lit(v)}`).join(", ");
    const r = sql(`select coalesce(to_json(public.${fn}(${args})), 'null'::json)`);
    return r.error ? fail(r.error) : reply(200, JSON.parse(r.out));
  }
  const [table, qs = ""] = rest.split("?");
  const params = new URLSearchParams(qs);
  const where = [...params].filter(([k]) => !["select", "order"].includes(k)).map(([k, v]) => `${k} = ${lit(v.replace(/^eq\./, ""))}`).join(" and ");
  if (!init.method || init.method === "GET") {
    const r = sql(`select coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) from (select ${params.get("select") ?? "*"} from public.${table} ${where ? "where " + where : ""}) t`);
    return r.error ? fail(r.error) : reply(200, JSON.parse(r.out));
  }
  const row = JSON.parse(init.body);
  if (init.method === "POST") {
    const r = sql(`insert into public.${table} (${Object.keys(row).join(",")}) values (${Object.values(row).map(lit).join(",")}) on conflict do nothing`);
    return r.error ? fail(r.error) : reply(201);
  }
  if (init.method === "PATCH") {
    const r = sql(`update public.${table} set ${Object.entries(row).map(([k, v]) => `${k} = ${lit(v)}`).join(", ")} where ${where}`);
    return r.error ? fail(r.error) : reply(204);
  }
  throw new Error(`unhandled ${init.method} ${url}`);
};

// ---- demo data ----
const alice = "00000000-0000-0000-0000-0000000000aa";
sql(`reset role; insert into auth.users (id, email, raw_user_meta_data) values ('${alice}', 'dev@example.com', '{"display_name":"Arta"}') on conflict do nothing`, "postgres");
const asAlice = (q) => spawnSync(PSQL, ["-X", "-q", "-A", "-t", "-d", "kerko", "-v", "ON_ERROR_STOP=1"], { env: pgEnv, encoding: "utf8",
  input: `begin; set local role authenticated; select set_config('request.jwt.claim.sub','${alice}',true); ${q}; commit;` });
const create = (name, cents, desc) => JSON.parse(asAlice(`select to_json(public.create_payment_request('${name}', ${cents}, '${desc}', 7))`).stdout.split("\n").find((l) => l.startsWith("{")));
const call = (fn, body) => handlers[fn](new Request(`${BASE}/functions/v1/${fn}`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) }));

const demo = {
  "payable (EUR 25, Dinner)": create("Arta Krasniqi", 2500, "Dinner at Liburnia"),
  "payable (EUR 12, Taxi)": create("Dren Berisha", 1200, "Taxi home"),
};
const paid = create("Elira Gashi", 1500, "Concert ticket");
const s = await (await call("checkout-initiate", { token: paid.public_token, bank_code: "DEMO_SHARRI", idempotency_key: "seed" })).json();
await call("mock-bank-decision", { provider_reference: s.provider_reference, decision: "approve" });
demo["already paid"] = paid;
const cancelled = create("Besa Hoxha", 800, "Coffee");
asAlice(`select public.cancel_payment_request('${cancelled.id}')`);
demo["cancelled"] = cancelled;
const expired = create("Leart Morina", 2000, "Old split");
sql(`reset role; update public.payment_requests set created_at = now() - interval '3 days', expires_at = now() - interval '1 day' where id = '${expired.id}'`, "postgres");
demo["expired"] = expired;

// ---- HTTP layer with Supabase-shaped routes ----
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "GET, POST, OPTIONS" };
http.createServer(async (req, res) => {
  const send = (status, body, type = "application/json") => { res.writeHead(status, { ...cors, "Content-Type": type }); res.end(body); };
  if (req.method === "OPTIONS") return send(204, "");
  const chunks = []; for await (const c of req) chunks.push(c);
  const body = Buffer.concat(chunks).toString();
  const url = new URL(req.url, BASE);
  try {
    if (url.pathname === "/rest/v1/rpc/get_public_checkout" && req.method === "POST") {
      const token = JSON.parse(body || "{}").p_token;
      const r = sql(`select coalesce(to_json(public.get_public_checkout(${lit(String(token ?? ""))})), 'null'::json)`, "anon");
      return r.error ? send(400, JSON.stringify({ message: r.error })) : send(200, r.out);
    }
    if (url.pathname === "/rest/v1/supported_banks" && req.method === "GET") {
      const r = sql(`select coalesce(jsonb_agg(to_jsonb(t) order by code), '[]'::jsonb) from (select code, name from public.supported_banks where is_active) t`, "anon");
      return send(200, r.out);
    }
    const m = url.pathname.match(/^\/functions\/v1\/([\w-]+)/);
    if (m && handlers[m[1]]) {
      const r = await handlers[m[1]](new Request(url, { method: req.method, headers: { "Content-Type": "application/json" }, body: req.method === "POST" ? body : undefined }));
      return send(r.status, await r.text());
    }
    send(404, JSON.stringify({ error: "not found" }));
  } catch (e) { console.error(e); send(500, JSON.stringify({ error: "dev server error" })); }
}).listen(PORT, "127.0.0.1", () => {
  console.log(`\nKërko dev API (simulation, local PostgreSQL) on ${BASE}`);
  console.log("anon key for the web page: dev-anon-key (any value works here)\n");
  for (const [label, r] of Object.entries(demo)) console.log(`  ${label.padEnd(26)} /r/${r.public_token}`);
  console.log("\nCtrl+C to stop; the database is discarded on exit.");
});
