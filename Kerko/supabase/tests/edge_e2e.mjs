// End-to-end check of the real Edge Function code against the real migrations on a local PostgreSQL.
// A tiny Deno shim stands in for the Supabase runtime and a fake PostgREST runs queries through psql as role
// service_role. This validates the function logic and the SQL together; it does NOT test the Deno runtime itself.
// Run via scripts/test-backend.sh (needs PostgreSQL client + server binaries and Node >= 22.6).
import { spawnSync } from "node:child_process";
import assert from "node:assert/strict";
import path from "node:path";

const REPO = path.resolve(path.dirname(new URL(import.meta.url).pathname), "../..");
const PSQL = process.env.PSQL ?? "psql";
const pgEnv = { ...process.env, PGHOST: process.env.PGHOST ?? "127.0.0.1", PGPORT: process.env.PGPORT ?? "54329", PGUSER: process.env.PGUSER ?? "postgres" };
const BASE = "http://fake.supabase.local";

process.env.SUPABASE_URL = BASE;
process.env.SUPABASE_SERVICE_ROLE_KEY = "service-key";
process.env.KERKO_ENABLE_MOCK_PROVIDER = "true";
process.env.MOCK_WEBHOOK_SECRET = "e2e-secret";

function sql(query, role = "service_role") {
  const r = spawnSync(PSQL, ["-X", "-q", "-A", "-t", "-d", "kerko", "-v", "ON_ERROR_STOP=1", "-c", `set role ${role}; ${query}`], { env: pgEnv, encoding: "utf8" });
  if (r.status !== 0) return { error: r.stderr.replace(/^ERROR:\s*/m, "").split("\n")[0].replace(/^ERROR:\s*/, "").trim() };
  // `set role` prints "SET" on its own line; keep the last non-empty line.
  const lines = r.stdout.split("\n").filter((l) => l.trim() && l.trim() !== "SET");
  return { out: lines[lines.length - 1] ?? "" };
}
const lit = (v) => (typeof v === "number" ? String(v) : `'${String(v).replace(/'/g, "''")}'`);

const handlers = {};
let current;
globalThis.Deno = { env: { get: (k) => process.env[k] }, serve: (h) => { current = h; } };
for (const name of ["checkout-initiate", "provider-webhook", "mock-bank-decision", "receipt-url"]) {
  await import(path.join(REPO, "supabase/functions", name, "index.ts"));
  handlers[name] = current;
}

const realFetch = globalThis.fetch;
globalThis.fetch = async (url, init = {}) => {
  url = String(url);
  if (url.startsWith(`${BASE}/functions/v1/`)) {
    const fn = url.slice(`${BASE}/functions/v1/`.length).split("/")[0];
    return handlers[fn](new Request(url, init));
  }
  if (url.startsWith(`${BASE}/storage/v1/object/sign/receipts/`)) {
    assert.equal(init.headers.Authorization, "Bearer service-key");
    return new Response(JSON.stringify({ signedURL: `/object/sign/receipts/${url.split("/receipts/")[1]}?token=t` }), { status: 200 });
  }
  if (!url.startsWith(`${BASE}/rest/v1/`)) return realFetch(url, init);
  assert.equal(init.headers.Authorization, "Bearer service-key");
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
    const cols = params.get("select") ?? "*";
    const r = sql(`select coalesce(json_agg(t), '[]'::json) from (select ${cols} from public.${table} ${where ? "where " + where : ""}) t`);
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

const call = async (fn, body, headers = {}) =>
  handlers[fn](new Request(`${BASE}/functions/v1/${fn}`, { method: "POST", headers: { "Content-Type": "application/json", ...headers }, body: JSON.stringify(body) }));

// ---- fixture: a user and a €25 request created through the real client-facing function ----
const alice = "00000000-0000-0000-0000-0000000000aa";
sql(`reset role; insert into auth.users (id, email, raw_user_meta_data) values ('${alice}', 'e2e@example.com', '{"display_name":"E2E"}') on conflict do nothing`, "postgres");
const createRequest = (amount, desc) => {
  const r = spawnSync(PSQL, ["-X", "-q", "-A", "-t", "-d", "kerko", "-v", "ON_ERROR_STOP=1"], { env: pgEnv, encoding: "utf8",
    input: `begin; set local role authenticated; select set_config('request.jwt.claim.sub','${alice}',true); select to_json(public.create_payment_request('E2E', ${amount}, '${desc}', 7)); commit;` });
  return JSON.parse(r.stdout.split("\n").find((l) => l.startsWith("{")));
};
const row = createRequest(2500, "Dinner");
const token = row.public_token;
console.log("request created:", row.reference, row.status);

// ---- checkout-initiate ----
let res = await call("checkout-initiate", { token, bank_code: "DEMO_RUGOVA", idempotency_key: "k1" });
assert.equal(res.status, 200, await res.clone().text());
const session = await res.json();
assert.match(session.provider_reference, /^mock_[0-9a-f]{24}$/);
assert.match(session.authorization_url, /^kerko-mock:\/\/bank\/DEMO_RUGOVA\/mock_/);
res = await call("checkout-initiate", { token, bank_code: "DEMO_RUGOVA", idempotency_key: "k1" });
assert.deepEqual(await res.json(), session, "idempotent initiate returns the same session");
res = await call("checkout-initiate", { token, bank_code: "NOPE", idempotency_key: "k9" });
assert.equal(res.status, 400);
res = await call("checkout-initiate", { token: "x".repeat(32), bank_code: "DEMO_RUGOVA", idempotency_key: "k9" });
assert.equal(res.status, 404);
res = await call("checkout-initiate", { bank_code: "DEMO_RUGOVA" });
assert.equal(res.status, 400);
console.log("initiate ok:", session.provider_reference);

// ---- receipt-url ----
res = await call("receipt-url", { token });
assert.deepEqual(await res.json(), { url: null }, "no receipt attached");
res = await call("receipt-url", { token: "x".repeat(32) });
assert.deepEqual(await res.json(), { url: null }, "unknown token reveals nothing");
res = await call("receipt-url", {});
assert.equal(res.status, 400);
sql(`update public.payment_requests set receipt_path = '00000000-0000-0000-0000-0000000000a1/abcdefgh12345678.jpg' where public_token = '${token}'`);
res = await call("receipt-url", { token });
const signed = await res.json();
assert.match(signed.url, /\/storage\/v1\/object\/sign\/receipts\/.+\.jpg\?token=t$/);
sql(`update public.payment_requests set status = 'cancelled' where public_token = '${token}'`);
res = await call("receipt-url", { token });
assert.deepEqual(await res.json(), { url: null }, "cancelled request exposes no photo");
sql(`update public.payment_requests set status = 'awaiting_payer', receipt_path = null where public_token = '${token}'`);
console.log("receipt-url ok");

const status = () => JSON.parse(sql(`select json_build_object('s', status, 'paid', paid_at is not null) from public.payment_requests where public_token = '${token}'`).out);
assert.equal(status().s, "awaiting_payer");

// ---- forged and unsigned webhooks are rejected ----
const forged = JSON.stringify({ event_id: "evt_forged", provider_reference: session.provider_reference, status: "succeeded", amount_minor: 2500, currency: "EUR", occurred_at: new Date().toISOString() });
res = await handlers["provider-webhook"](new Request(`${BASE}/functions/v1/provider-webhook/mock`, { method: "POST", body: forged }));
assert.equal(res.status, 401);
res = await handlers["provider-webhook"](new Request(`${BASE}/functions/v1/provider-webhook/mock`, { method: "POST", body: forged, headers: { "X-Kerko-Signature": `t=${Math.floor(Date.now() / 1000)},v1=${"0".repeat(64)}` } }));
assert.equal(res.status, 401);
res = await handlers["provider-webhook"](new Request(`${BASE}/functions/v1/provider-webhook/unknown`, { method: "POST", body: forged }));
assert.equal(res.status, 404);
assert.equal(status().s, "awaiting_payer", "forged notifications change nothing");
console.log("forged webhooks rejected");

// ---- mock bank approves → signed webhooks → verified → paid ----
res = await call("mock-bank-decision", { provider_reference: session.provider_reference, decision: "approve" });
assert.equal(res.status, 200, await res.clone().text());
assert.deepEqual(status(), { s: "succeeded", paid: true });
console.log("approve → request succeeded (server-verified)");

// ---- duplicate delivery of a genuine notification is harmless ----
const { sign } = await import(path.join(REPO, "supabase/functions/_shared/signature.ts"));
const body = JSON.stringify({ event_id: "evt_dup", provider_reference: session.provider_reference, status: "succeeded", amount_minor: 2500, currency: "EUR", occurred_at: new Date().toISOString() });
const sig = await sign(body, "e2e-secret", Math.floor(Date.now() / 1000));
const send = () => handlers["provider-webhook"](new Request(`${BASE}/functions/v1/provider-webhook/mock`, { method: "POST", body, headers: { "X-Kerko-Signature": sig } }));
const first = await (await send()).json();
const second = await (await send()).json();
assert.ok(["ignored_stale"].includes(first.outcome), JSON.stringify(first)); // already succeeded → stale
assert.equal(second.outcome, "duplicate");
const n = sql(`select count(*) from public.payment_events where event_type='status_changed' and to_status='succeeded' and request_id = '${row.id}'`).out;
assert.equal(n, "1");

// ---- a paid request can no longer be paid ----
res = await call("checkout-initiate", { token, bank_code: "DEMO_RUGOVA", idempotency_key: "k2" });
assert.equal(res.status, 409);
console.log((await res.json()).error);

// ---- decline path + retry ----
const row2 = createRequest(1000, "");
res = await call("checkout-initiate", { token: row2.public_token, bank_code: "DEMO_SHARRI", idempotency_key: "d1" });
const s2 = await res.json();
await call("mock-bank-decision", { provider_reference: s2.provider_reference, decision: "decline" });
let st = JSON.parse(sql(`select to_json(status) from public.payment_requests where id='${row2.id}'`).out);
assert.equal(st, "failed");
res = await call("checkout-initiate", { token: row2.public_token, bank_code: "DEMO_SHARRI", idempotency_key: "d2" });
const s3 = await res.json();
assert.notEqual(s3.attempt_id, s2.attempt_id);
await call("mock-bank-decision", { provider_reference: s3.provider_reference, decision: "approve" });
st = JSON.parse(sql(`select to_json(status) from public.payment_requests where id='${row2.id}'`).out);
assert.equal(st, "succeeded");

// ---- mock disabled → 404 ----
process.env.KERKO_ENABLE_MOCK_PROVIDER = "false";
res = await call("mock-bank-decision", { provider_reference: s3.provider_reference, decision: "approve" });
assert.equal(res.status, 404);
res = await call("checkout-initiate", { token: row2.public_token, bank_code: "DEMO_SHARRI", idempotency_key: "d3" });
assert.equal(res.status, 409); // already paid is checked before provider availability
console.log("EDGE E2E PASSED");
