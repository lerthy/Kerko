// Provider-independent contract. Replace the mock with a licensed PISP by implementing this interface.
// Mirrors Kerko/Services/PaymentProvider.swift. Provider-specific statuses are normalised to ProviderState.

export type ProviderState = "awaiting_authorization" | "pending" | "succeeded" | "failed" | "cancelled";

export interface InitiationInput {
  requestId: string;
  amountMinor: number;
  reference: string;
  beneficiaryName: string;
  bankCode: string;
  idempotencyKey: string;
}

export interface InitiationSession {
  providerReference: string;
  authorizationUrl: string;
}

export interface VerifiedProviderEvent {
  eventId: string;
  providerReference: string;
  state: ProviderState;
  amountMinor: number;
  currency: string;
  occurredAt: string; // ISO 8601
}

export interface PaymentProvider {
  readonly id: string;
  /** MUST be idempotent for a given idempotencyKey. */
  createInitiationSession(input: InitiationInput): Promise<InitiationSession>;
  /** Authenticated status query for polling and reconciliation. */
  getPaymentStatus(providerReference: string): Promise<{ state: ProviderState; amountMinor: number }>;
  /** Verifies authenticity and normalises. Throws SignatureError when the notification cannot be trusted. */
  verifyNotification(rawBody: string, headers: Headers, nowSeconds?: number): Promise<VerifiedProviderEvent>;
  /** Cancels an initiation session where supported. Best effort. */
  cancelSession(providerReference: string): Promise<void>;
}
