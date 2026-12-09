import { DbError } from "./db.ts";

const allowedOrigin = () => Deno.env.get("KERKO_ALLOWED_ORIGIN") ?? "*";

export function corsHeaders(): Record<string, string> {
  return {
    "Access-Control-Allow-Origin": allowedOrigin(),
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
  };
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders(), "Content-Type": "application/json" } });
}

/** Maps database/validation errors to HTTP. Error bodies use the same `kerko:<code>:<detail>` format as the iOS client expects. */
export function errorResponse(error: unknown): Response {
  if (error instanceof DbError) {
    if (error.message.startsWith("kerko:not_found")) return json({ error: error.message }, 404);
    if (error.message.startsWith("kerko:not_payable")) return json({ error: error.message }, 409);
    if (error.message.startsWith("kerko:invalid_input")) return json({ error: error.message }, 400);
    console.error("database error", error.status, error.message);
    return json({ error: "internal error" }, 500);
  }
  if (error instanceof InputError) return json({ error: `kerko:invalid_input:${error.message}` }, 400);
  console.error("unexpected error", error);
  return json({ error: "internal error" }, 500);
}

export class InputError extends Error {}

export async function readJson(req: Request): Promise<Record<string, unknown>> {
  if (req.method !== "POST") throw new InputError("POST required");
  try {
    const body = await req.json();
    if (body && typeof body === "object" && !Array.isArray(body)) return body as Record<string, unknown>;
  } catch { /* fall through */ }
  throw new InputError("Invalid JSON body");
}

export function requireString(body: Record<string, unknown>, key: string, max = 200): string {
  const value = body[key];
  if (typeof value !== "string" || value.length === 0 || value.length > max) throw new InputError(`Invalid ${key}`);
  return value;
}
