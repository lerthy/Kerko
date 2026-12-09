// POST /functions/v1/provider-webhook/<provider>
// Server-to-server notifications from the payment provider. Deployed with verify_jwt = false (see config.toml)
// because providers don't hold Supabase JWTs; authenticity comes from the provider's signature instead.
//
// Responses: 200 handled (applied / duplicate / ignored / rejected-and-logged), 400 malformed, 401 bad signature,
// 404 unknown provider or reference, 500 transient failure (providers retry on 5xx).

import { rpc, DbError } from "../_shared/db.ts";
import { json } from "../_shared/http.ts";
import { getProvider } from "../_shared/providers/registry.ts";
import { sha256Hex, SignatureError } from "../_shared/signature.ts";

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST required" }, 405);
  const providerId = new URL(req.url).pathname.split("/").filter(Boolean).pop() ?? "";
  const provider = getProvider(providerId);
  if (!provider) return json({ error: "unknown provider" }, 404);

  // Read the RAW body: the signature covers exact bytes, so never re-serialise before verifying.
  const rawBody = await req.text();
  let event;
  try {
    event = await provider.verifyNotification(rawBody, req.headers);
  } catch (error) {
    if (error instanceof SignatureError) {
      console.warn("rejected notification:", error.message);
      return json({ error: "invalid signature" }, 401);
    }
    console.error("verification failure", error);
    return json({ error: "bad request" }, 400);
  }

  try {
    const result = await rpc("apply_provider_event", {
      p_provider: provider.id,
      p_event_id: event.eventId,
      p_provider_reference: event.providerReference,
      p_state: event.state,
      p_amount_minor: event.amountMinor,
      p_currency: event.currency,
      p_payload_hash: await sha256Hex(rawBody),
      p_occurred_at: event.occurredAt,
    });
    if (result.outcome === "unknown_reference") return json({ error: "unknown reference" }, 404);
    return json(result);
  } catch (error) {
    console.error("apply_provider_event failed", error instanceof DbError ? error.message : error);
    return json({ error: "internal error" }, 500);
  }
});
