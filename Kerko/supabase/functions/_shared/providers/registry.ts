import { MockProvider } from "./mock.ts";
import type { PaymentProvider } from "./types.ts";

function env(name: string): string | undefined {
  return Deno.env.get(name) || undefined;
}

export const mockEnabled = (): boolean => env("KERKO_ENABLE_MOCK_PROVIDER") === "true";

/** Provider used for NEW initiations. Defaults to the simulation. A real PISP adapter is registered here later. */
export function activeProviderId(): string {
  return env("KERKO_PAYMENT_PROVIDER") ?? "mock";
}

export function getProvider(id: string): PaymentProvider | null {
  switch (id) {
    case "mock": {
      // The mock must be switched on explicitly so a production project can never simulate payments by accident.
      const secret = env("MOCK_WEBHOOK_SECRET");
      if (!mockEnabled() || !secret) return null;
      return new MockProvider(secret);
    }
    // case "licensed-pisp": return new LicensedPisp({ ... });   // only after legal + commercial approval
    default:
      return null;
  }
}
