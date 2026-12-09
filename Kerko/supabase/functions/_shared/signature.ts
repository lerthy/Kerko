// HMAC-SHA256 notification signatures: `X-Kerko-Signature: t=<unix seconds>,v1=<hex>` over `"<t>.<raw body>"`.
// Mirrors Kerko/Services/WebhookSigner.swift.

export const SIGNATURE_HEADER = "X-Kerko-Signature";
export const TOLERANCE_SECONDS = 300;

export class SignatureError extends Error {
  constructor(message = "invalid signature") {
    super(message);
    this.name = "SignatureError";
  }
}

const encoder = new TextEncoder();

async function hmacKey(secret: string, usage: "sign" | "verify"): Promise<CryptoKey> {
  return await crypto.subtle.importKey("raw", encoder.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, [usage]);
}

export function toHex(bytes: ArrayBuffer | Uint8Array): string {
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function fromHex(hex: string): Uint8Array | null {
  if (hex.length % 2 !== 0 || !/^[0-9a-f]*$/i.test(hex)) return null;
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}

export async function sha256Hex(text: string): Promise<string> {
  return toHex(await crypto.subtle.digest("SHA-256", encoder.encode(text)));
}

export async function sign(rawBody: string, secret: string, timestampSeconds: number): Promise<string> {
  const mac = await crypto.subtle.sign("HMAC", await hmacKey(secret, "sign"), encoder.encode(`${timestampSeconds}.${rawBody}`));
  return `t=${timestampSeconds},v1=${toHex(mac)}`;
}

/** Throws SignatureError for missing, malformed, stale, future-dated or forged signatures. */
export async function verify(
  header: string | null,
  rawBody: string,
  secret: string,
  nowSeconds: number = Math.floor(Date.now() / 1000),
): Promise<void> {
  if (!header) throw new SignatureError("missing signature");
  let t: number | null = null;
  let v1: string | null = null;
  for (const part of header.split(",")) {
    const i = part.indexOf("=");
    if (i < 0) continue;
    const key = part.slice(0, i).trim();
    const value = part.slice(i + 1).trim();
    if (key === "t") t = /^\d+$/.test(value) ? Number(value) : null;
    if (key === "v1") v1 = value;
  }
  const provided = v1 ? fromHex(v1) : null;
  if (t === null || !provided) throw new SignatureError("malformed signature");
  if (Math.abs(nowSeconds - t) > TOLERANCE_SECONDS) throw new SignatureError("timestamp outside tolerance");
  // crypto.subtle.verify compares in constant time.
  const ok = await crypto.subtle.verify("HMAC", await hmacKey(secret, "verify"), provided, encoder.encode(`${t}.${rawBody}`));
  if (!ok) throw new SignatureError();
}
