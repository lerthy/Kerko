// Minimal service-role PostgREST client (no SDK). The service-role key exists ONLY in Edge Function
// secrets/environment and must never be shipped in the iOS app.

export class DbError extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.name = "DbError";
    this.status = status;
  }
}

function env(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`Missing environment variable ${name}`);
  return value;
}

function headers(extra: Record<string, string> = {}): Record<string, string> {
  const key = env("SUPABASE_SERVICE_ROLE_KEY");
  return { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json", ...extra };
}

async function parse(response: Response): Promise<unknown> {
  const text = await response.text();
  if (response.ok) return text ? JSON.parse(text) : null;
  let message = text;
  try {
    message = JSON.parse(text).message ?? text;
  } catch { /* keep raw text */ }
  throw new DbError(response.status, message);
}

export async function rpc(name: string, args: Record<string, unknown>): Promise<any> {
  const response = await fetch(`${env("SUPABASE_URL")}/rest/v1/rpc/${name}`, { method: "POST", headers: headers(), body: JSON.stringify(args) });
  return await parse(response);
}

export async function select(table: string, query: string): Promise<any[]> {
  const response = await fetch(`${env("SUPABASE_URL")}/rest/v1/${table}?${query}`, { headers: headers() });
  return (await parse(response)) as any[];
}

export async function insertIgnoreDuplicates(table: string, row: Record<string, unknown>): Promise<void> {
  const response = await fetch(`${env("SUPABASE_URL")}/rest/v1/${table}`, {
    method: "POST",
    headers: headers({ Prefer: "resolution=ignore-duplicates,return=minimal" }),
    body: JSON.stringify(row),
  });
  await parse(response);
}

export async function patch(table: string, query: string, values: Record<string, unknown>): Promise<void> {
  const response = await fetch(`${env("SUPABASE_URL")}/rest/v1/${table}?${query}`, {
    method: "PATCH",
    headers: headers({ Prefer: "return=minimal" }),
    body: JSON.stringify(values),
  });
  await parse(response);
}
