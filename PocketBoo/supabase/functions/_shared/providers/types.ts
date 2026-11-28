import type { Observations } from "../status-engine.ts";

export type ProviderId = "whoop" | "oura";

export interface TokenSet {
  accessToken: string;
  refreshToken: string | null;
  /** absolute expiry */
  expiresAt: Date | null;
  scope: string | null;
}

/** Thrown when the provider says our grant is no longer valid. */
export class ReauthorizationRequired extends Error {
  constructor(message = "Authorization expired — please reconnect.") {
    super(message);
  }
}

export class ProviderHttpError extends Error {
  status: number;
  retryAfter?: number;
  constructor(status: number, message: string, retryAfter?: number) {
    super(message);
    this.status = status;
    this.retryAfter = retryAfter;
  }
}

/** Everything provider-specific lives behind this interface. */
export interface ProviderAdapter {
  id: ProviderId;
  scopes: string[];
  authorizeUrl(state: string, redirectUri: string): string;
  exchangeCode(code: string, redirectUri: string): Promise<TokenSet>;
  refresh(refreshToken: string): Promise<TokenSet>;
  fetchObservations(accessToken: string, now: Date): Promise<Observations>;
  /** Best effort; failures are logged, not fatal. */
  revoke(accessToken: string): Promise<void>;
}

export function requireEnv(name: string): string {
  const v = Deno.env.get(name);
  if (!v) throw new Error(`Missing environment variable ${name}`);
  return v;
}

export async function getJson<T>(url: string, accessToken: string): Promise<T> {
  const res = await fetch(url, { headers: { Authorization: `Bearer ${accessToken}` } });
  if (res.status === 401) throw new ReauthorizationRequired();
  if (res.status === 429) {
    throw new ProviderHttpError(429, "Rate limited by provider", Number(res.headers.get("retry-after") ?? "") || undefined);
  }
  if (!res.ok) throw new ProviderHttpError(res.status, `Provider request failed (${res.status})`);
  return await res.json() as T;
}

export async function tokenRequest(url: string, form: Record<string, string>): Promise<TokenSet> {
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(form),
  });
  if (res.status === 400 || res.status === 401) throw new ReauthorizationRequired();
  if (!res.ok) throw new ProviderHttpError(res.status, `Token request failed (${res.status})`);
  const body = await res.json() as {
    access_token: string;
    refresh_token?: string;
    expires_in?: number;
    scope?: string;
  };
  return {
    accessToken: body.access_token,
    refreshToken: body.refresh_token ?? null,
    expiresAt: body.expires_in ? new Date(Date.now() + body.expires_in * 1000) : null,
    scope: body.scope ?? null,
  };
}

export const isoDate = (d: Date) => d.toISOString().slice(0, 10);
