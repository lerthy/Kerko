// POST /functions/v1/checkout-initiate  { token, bank_code, idempotency_key }
// Public (no JWT required; token scoped). Starts a bank authorization for a payment request.
// Returns a session to authorize with; it is NOT proof of payment. Only a verified provider notification is.

import { rpc } from "../_shared/db.ts";
import { corsHeaders, errorResponse, json, readJson, requireString } from "../_shared/http.ts";
import { activeProviderId, getProvider } from "../_shared/providers/registry.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders() });
  try {
    const body = await readJson(req);
    const token = requireString(body, "token", 64);
    const bankCode = requireString(body, "bank_code", 40);
    const idempotencyKey = requireString(body, "idempotency_key", 100);

    // 1. Validate that the request is payable (or return the existing attempt for this idempotency key).
    const prepared = await rpc("prepare_payment_attempt", { p_token: token, p_bank_code: bankCode, p_idempotency_key: idempotencyKey });
    if (prepared.existing) {
      return json({
        attempt_id: prepared.attempt_id, provider_reference: prepared.provider_reference,
        bank_code: prepared.bank_code, authorization_url: prepared.authorization_url,
      });
    }

    // 2. Ask the provider to create an initiation session (idempotent per key).
    const provider = getProvider(activeProviderId());
    if (!provider) return json({ error: "payment provider unavailable" }, 503);
    const session = await provider.createInitiationSession({
      requestId: prepared.request_id, amountMinor: prepared.amount_minor, reference: prepared.reference,
      beneficiaryName: prepared.recipient_name, bankCode, idempotencyKey,
    });

    // 3. Persist the attempt; the request moves to awaiting_payer.
    const recorded = await rpc("record_payment_attempt", {
      p_request_id: prepared.request_id, p_bank_code: bankCode, p_provider: provider.id,
      p_provider_reference: session.providerReference, p_authorization_url: session.authorizationUrl, p_idempotency_key: idempotencyKey,
    });
    return json({
      attempt_id: recorded.attempt_id, provider_reference: recorded.provider_reference,
      bank_code: recorded.bank_code, authorization_url: recorded.authorization_url,
    });
  } catch (error) {
    return errorResponse(error);
  }
});
