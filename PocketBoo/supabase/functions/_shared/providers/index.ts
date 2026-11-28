import { oura } from "./oura.ts";
import type { ProviderAdapter, ProviderId } from "./types.ts";
import { whoop } from "./whoop.ts";

export const providers: Record<ProviderId, ProviderAdapter> = { whoop, oura };

export function providerFor(id: unknown): ProviderAdapter | null {
  return id === "whoop" || id === "oura" ? providers[id] : null;
}
