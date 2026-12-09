// Mirrors Kerko/Domain/PaymentStatus.swift and the SQL function kerko_can_transition. Keep all three in sync.

export type PaymentStatus =
  | "created" | "awaiting_payer" | "pending" | "succeeded" | "failed" | "cancelled" | "expired" | "refunded";

const NEXT: Record<PaymentStatus, readonly PaymentStatus[]> = {
  created: ["awaiting_payer", "cancelled", "expired"],
  awaiting_payer: ["pending", "succeeded", "failed", "cancelled", "expired"],
  pending: ["succeeded", "failed"],
  failed: ["awaiting_payer", "cancelled", "expired"], // payer may retry until expiry
  succeeded: ["refunded"],
  cancelled: [],
  expired: [],
  refunded: [],
};

export function canTransition(from: PaymentStatus, to: PaymentStatus): boolean {
  return NEXT[from].includes(to);
}

export function isPayable(status: PaymentStatus): boolean {
  return status === "created" || status === "awaiting_payer" || status === "failed";
}
