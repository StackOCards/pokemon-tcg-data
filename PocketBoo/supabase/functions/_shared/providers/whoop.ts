// WHOOP adapter (official developer API, v2).
// Docs: https://developer.whoop.com/api — verify endpoints/scopes against the
// current docs when your developer app is approved.
//
// Realities to design around:
//  * Sleep records are created after WHOOP processes a sleep (i.e. after you
//    wake). There is no live "currently asleep" signal, so WHOOP users
//    typically read as `unknown` overnight and `awake` once the sleep posts.
//  * Workouts appear once logged/detected; auto-detected ones can lag.
//  * Webhooks (sleep.updated, workout.updated, recovery.updated) can trigger
//    a sync for near-real-time updates — see docs/WEARABLES.md.

import { emptyObservations, type Observations } from "../status-engine.ts";
import { getJson, type ProviderAdapter, requireEnv, tokenRequest } from "./types.ts";

const AUTH_URL = "https://api.prod.whoop.com/oauth/oauth2/auth";
const TOKEN_URL = "https://api.prod.whoop.com/oauth/oauth2/token";
const API = "https://api.prod.whoop.com/developer/v2";

interface WhoopPage<T> {
  records: T[];
  next_token?: string | null;
}
interface WhoopSleep {
  start: string;
  end: string | null;
  nap: boolean;
  score_state: "SCORED" | "PENDING_SCORE" | "UNSCORABLE";
}
interface WhoopWorkout {
  start: string;
  end: string | null;
  sport_name?: string;
}
interface WhoopRecovery {
  created_at: string;
  updated_at: string;
  score_state: "SCORED" | "PENDING_SCORE" | "UNSCORABLE";
  score?: { recovery_score: number } | null;
}

/** WHOOP's "red" recovery zone. */
export const WHOOP_LOW_RECOVERY = 34;

export const whoop: ProviderAdapter = {
  id: "whoop",
  scopes: ["offline", "read:sleep", "read:workout", "read:recovery", "read:cycles"],

  authorizeUrl(state, redirectUri) {
    const u = new URL(AUTH_URL);
    u.searchParams.set("client_id", requireEnv("WHOOP_CLIENT_ID"));
    u.searchParams.set("redirect_uri", redirectUri);
    u.searchParams.set("response_type", "code");
    u.searchParams.set("scope", this.scopes.join(" "));
    u.searchParams.set("state", state);
    return u.toString();
  },

  exchangeCode(code, redirectUri) {
    return tokenRequest(TOKEN_URL, {
      grant_type: "authorization_code",
      code,
      redirect_uri: redirectUri,
      client_id: requireEnv("WHOOP_CLIENT_ID"),
      client_secret: requireEnv("WHOOP_CLIENT_SECRET"),
    });
  },

  refresh(refreshToken) {
    return tokenRequest(TOKEN_URL, {
      grant_type: "refresh_token",
      refresh_token: refreshToken,
      client_id: requireEnv("WHOOP_CLIENT_ID"),
      client_secret: requireEnv("WHOOP_CLIENT_SECRET"),
      scope: "offline",
    });
  },

  async fetchObservations(accessToken, now) {
    const since = new Date(now.getTime() - 36 * 3600 * 1000).toISOString();
    const q = `start=${encodeURIComponent(since)}&limit=10`;
    const [sleeps, workouts, recovery] = await Promise.all([
      getJson<WhoopPage<WhoopSleep>>(`${API}/activity/sleep?${q}`, accessToken),
      getJson<WhoopPage<WhoopWorkout>>(`${API}/activity/workout?${q}`, accessToken),
      getJson<WhoopPage<WhoopRecovery>>(`${API}/recovery?limit=1`, accessToken),
    ]);
    return mapWhoop(now, sleeps.records, workouts.records, recovery.records);
  },

  async revoke(accessToken) {
    await fetch(`${API}/user/access`, { method: "DELETE", headers: { Authorization: `Bearer ${accessToken}` } });
  },
};

/** Pure mapper — unit-testable without network. */
export function mapWhoop(now: Date, sleeps: WhoopSleep[], workouts: WhoopWorkout[], recoveries: WhoopRecovery[]): Observations {
  const obs = emptyObservations(now, "whoop");
  obs.sleeps = sleeps
    .filter((s) => s.score_state !== "UNSCORABLE")
    .map((s) => ({ start: new Date(s.start), end: s.end ? new Date(s.end) : null }));
  obs.workouts = workouts.map((w) => ({ start: new Date(w.start), end: w.end ? new Date(w.end) : null }));
  const r = recoveries.find((x) => x.score_state === "SCORED" && x.score);
  if (r?.score) {
    obs.recovery = { score: r.score.recovery_score, lowThreshold: WHOOP_LOW_RECOVERY, measuredAt: new Date(r.updated_at ?? r.created_at) };
  }
  return obs;
}
