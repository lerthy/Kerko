// POST /functions/v1/receipt-url  { token }
// Public (token scoped). Returns a short-lived link to the photo the requester attached to this payment request,
// or { url: null } when there is none. The token is the secret; the storage path is never exposed.

import { rpc } from "../_shared/db.ts";
import { corsHeaders, errorResponse, json, readJson, requireString } from "../_shared/http.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders() });
  try {
    const body = await readJson(req);
    const token = requireString(body, "token", 64);
    const path = await rpc("public_receipt_path", { p_token: token });
    if (!path) return json({ url: null });

    const base = Deno.env.get("SUPABASE_URL")!;
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const signed = await fetch(`${base}/storage/v1/object/sign/receipts/${path}`, {
      method: "POST",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify({ expiresIn: 120 }),
    });
    if (!signed.ok) return json({ url: null });
    const { signedURL } = await signed.json();
    return json({ url: `${base}/storage/v1${signedURL}` });
  } catch (error) {
    return errorResponse(error);
  }
});
