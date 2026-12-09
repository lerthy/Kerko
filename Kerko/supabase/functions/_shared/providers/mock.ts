// SIMULATION ONLY. Stands in for a licensed PISP and the payer's bank. No money moves.
// Mirrors Kerko/Services/MockPaymentProvider.swift. Session state lives in public.mock_provider_sessions.

import { insertIgnoreDuplicates, patch, select } from "../db.ts";
import { SIGNATURE_HEADER, sha256Hex, sign, SignatureError, verify } from "../signature.ts";
import type { InitiationInput, InitiationSession, PaymentProvider, ProviderState, VerifiedProviderEvent } from "./types.ts";

const STATES: readonly ProviderState[] = ["awaiting_authorization", "pending", "succeeded", "failed", "cancelled"];

export class MockProvider implements PaymentProvider {
  readonly id = "mock";
  private secret: string;

  constructor(webhookSecret: string) {
    this.secret = webhookSecret;
  }

  async createInitiationSession(input: InitiationInput): Promise<InitiationSession> {
    // Deterministic per (request, idempotency key): repeated calls return the same session.
    const reference = "mock_" + (await sha256Hex(`${input.requestId}|${input.idempotencyKey}`)).slice(0, 24);
    await insertIgnoreDuplicates("mock_provider_sessions", { provider_reference: reference, amount_minor: input.amountMinor });
    return { providerReference: reference, authorizationUrl: `kerko-mock://bank/${input.bankCode}/${reference}` };
  }

  async getPaymentStatus(providerReference: string): Promise<{ state: ProviderState; amountMinor: number }> {
    const rows = await select("mock_provider_sessions", `provider_reference=eq.${encodeURIComponent(providerReference)}&select=state,amount_minor`);
    if (rows.length === 0) throw new Error("unknown provider reference");
    return { state: rows[0].state as ProviderState, amountMinor: rows[0].amount_minor as number };
  }

  async verifyNotification(rawBody: string, headers: Headers, nowSeconds?: number): Promise<VerifiedProviderEvent> {
    await verify(headers.get(SIGNATURE_HEADER), rawBody, this.secret, nowSeconds);
    let payload: any;
    try {
      payload = JSON.parse(rawBody);
    } catch {
      throw new SignatureError("unreadable payload");
    }
    const valid = typeof payload?.event_id === "string" && typeof payload?.provider_reference === "string" &&
      STATES.includes(payload?.status) && Number.isInteger(payload?.amount_minor) && typeof payload?.currency === "string" &&
      typeof payload?.occurred_at === "string";
    if (!valid) throw new SignatureError("unexpected payload shape");
    return {
      eventId: payload.event_id,
      providerReference: payload.provider_reference,
      state: payload.status,
      amountMinor: payload.amount_minor,
      currency: payload.currency,
      occurredAt: payload.occurred_at,
    };
  }

  async cancelSession(providerReference: string): Promise<void> {
    await patch("mock_provider_sessions", `provider_reference=eq.${encodeURIComponent(providerReference)}&state=eq.awaiting_authorization`, {
      state: "cancelled",
      updated_at: new Date().toISOString(),
    });
  }

  // ---- Simulated bank side (used only by the mock-bank-decision function) ----

  /** Records the payer's simulated decision and returns the signed notifications the "provider" would send. */
  async simulateBankDecision(providerReference: string, decision: "approve" | "decline"): Promise<{ body: string; signature: string }[]> {
    const status = await this.getPaymentStatus(providerReference);
    const states: ProviderState[] = decision === "approve" ? ["pending", "succeeded"] : ["failed"];
    const out: { body: string; signature: string }[] = [];
    for (const state of states) {
      await patch("mock_provider_sessions", `provider_reference=eq.${encodeURIComponent(providerReference)}`, {
        state,
        updated_at: new Date().toISOString(),
      });
      const now = new Date();
      const body = JSON.stringify({
        event_id: `evt_${crypto.randomUUID()}`,
        provider_reference: providerReference,
        status: state,
        amount_minor: status.amountMinor,
        currency: "EUR",
        occurred_at: now.toISOString(),
      });
      out.push({ body, signature: await sign(body, this.secret, Math.floor(now.getTime() / 1000)) });
    }
    return out;
  }
}
