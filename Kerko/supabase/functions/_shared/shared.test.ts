// Run with Node (>=22.6) or Deno:  node --experimental-strip-types --test supabase/functions/_shared/shared.test.ts
import test from "node:test";
import assert from "node:assert/strict";
import { canTransition, isPayable, type PaymentStatus } from "./state-machine.ts";
import { sign, verify, SignatureError, sha256Hex } from "./signature.ts";

const secret = "test-secret";
const body = '{"hello":"world"}';
const now = 1_800_000_000;

test("signature: valid signature verifies", async () => {
  await verify(await sign(body, secret, now), body, secret, now);
});

test("signature: matches the Swift implementation's known vector", async () => {
  // Same secret/body/timestamp are asserted in KerkoTests (WebhookSignerTests.knownVector).
  assert.equal(await sign(body, secret, now), "t=1800000000,v1=f17d38696945217fb332f6df4f97d49864a20216b43186e288c8f48d4b2f80bd");
});

test("signature: rejects tampering, wrong secret, missing/malformed header, stale and future timestamps", async () => {
  const header = await sign(body, secret, now);
  await assert.rejects(verify(header, '{"hello":"evil"}', secret, now), SignatureError);
  await assert.rejects(verify(header, body, "other", now), SignatureError);
  await assert.rejects(verify(null, body, secret, now), SignatureError);
  await assert.rejects(verify("garbage", body, secret, now), SignatureError);
  await assert.rejects(verify("t=1,v1=zz", body, secret, now), SignatureError);
  await assert.rejects(verify(header, body, secret, now + 301), SignatureError);
  await assert.rejects(verify(header, body, secret, now - 301), SignatureError);
});

test("sha256Hex", async () => {
  assert.equal(await sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
});

test("state machine mirrors the documented transitions", () => {
  const all: PaymentStatus[] = ["created", "awaiting_payer", "pending", "succeeded", "failed", "cancelled", "expired", "refunded"];
  const allowed = new Set([
    "created>awaiting_payer", "created>cancelled", "created>expired",
    "awaiting_payer>pending", "awaiting_payer>succeeded", "awaiting_payer>failed", "awaiting_payer>cancelled", "awaiting_payer>expired",
    "pending>succeeded", "pending>failed",
    "failed>awaiting_payer", "failed>cancelled", "failed>expired",
    "succeeded>refunded",
  ]);
  for (const from of all) for (const to of all) assert.equal(canTransition(from, to), allowed.has(`${from}>${to}`), `${from}>${to}`);
  assert.ok(isPayable("failed") && !isPayable("succeeded") && !isPayable("pending"));
});
