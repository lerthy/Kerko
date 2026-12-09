// POST /functions/v1/mock-bank-decision  { provider_reference, decision: "approve" | "decline" }
// SIMULATION ONLY. Plays the payer's bank + provider: records the decision and then sends SIGNED notifications to
// the real webhook endpoint, exactly as a licensed PISP would. The client never sets payment status itself.
// Disabled unless KERKO_ENABLE_MOCK_PROVIDER=true. NEVER enable in a production project.

import { corsHeaders, errorResponse, InputError, json, readJson, requireString } from "../_shared/http.ts";
import { MockProvider } from "../_shared/providers/mock.ts";
import { mockEnabled } from "../_shared/providers/registry.ts";
import { SIGNATURE_HEADER } from "../_shared/signature.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders() });
  if (!mockEnabled()) return json({ error: "mock provider disabled" }, 404);
  try {
    const body = await readJson(req);
    const reference = requireString(body, "provider_reference", 64);
    const decision = body.decision;
    if (decision !== "approve" && decision !== "decline") throw new InputError("Invalid decision");

    const secret = Deno.env.get("MOCK_WEBHOOK_SECRET");
    if (!secret) return json({ error: "mock provider not configured" }, 503);
    const notifications = await new MockProvider(secret).simulateBankDecision(reference, decision);

    const webhook = `${Deno.env.get("SUPABASE_URL")}/functions/v1/provider-webhook/mock`;
    for (const n of notifications) {
      const response = await fetch(webhook, { method: "POST", headers: { "Content-Type": "application/json", [SIGNATURE_HEADER]: n.signature }, body: n.body });
      if (!response.ok) {
        console.error("webhook rejected simulated notification", response.status, await response.text());
        return json({ error: "webhook rejected notification" }, 502);
      }
    }
    return json({ ok: true });
  } catch (error) {
    return errorResponse(error);
  }
});
