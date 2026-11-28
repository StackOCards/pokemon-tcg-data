// Oura adapter (official API v2).
// Docs: https://cloud.ouraring.com/v2/docs — verify scopes/endpoints against
// the current docs when your OAuth app is registered.
//
// Realities to design around:
//  * Data reaches Oura's cloud when the ring syncs with the Oura app, so it
//    can lag by minutes to hours.
//  * Heart-rate samples carry a `source` (awake/rest/sleep/session/live/workout)
//    — the best available near-real-time sleep/awake signal.
//  * Readiness and daily stress are *daily* summaries, not live readings.

import { emptyObservations, type HeartRateContext, type Observations } from "../status-engine.ts";
import { getJson, isoDate, type ProviderAdapter, requireEnv, tokenRequest } from "./types.ts";

const AUTH_URL = "https://cloud.ouraring.com/oauth/authorize";
const TOKEN_URL = "https://api.ouraring.com/oauth/token";
const REVOKE_URL = "https://api.ouraring.com/oauth/revoke";
const API = "https://api.ouraring.com/v2/usercollection";

interface Page<T> {
  data: T[];
  next_token?: string | null;
}
interface OuraSleep {
  bedtime_start: string;
  bedtime_end: string | null;
  type: "long_sleep" | "sleep" | "late_nap" | "rest" | "deleted" | string;
}
interface OuraWorkout {
  start_datetime: string;
  end_datetime: string | null;
  activity?: string;
}
interface OuraReadiness {
  day: string;
  score: number | null;
  timestamp?: string;
}
interface OuraStress {
  day: string;
  day_summary: "restored" | "normal" | "stressful" | null;
}
interface OuraHeartRate {
  bpm: number;
  source: "awake" | "rest" | "sleep" | "session" | "live" | "workout" | string;
  timestamp: string;
}

/** Oura's "Pay attention" readiness band. */
export const OURA_LOW_READINESS = 60;

export const oura: ProviderAdapter = {
  id: "oura",
  scopes: ["daily", "heartrate", "workout", "session"],

  authorizeUrl(state, redirectUri) {
    const u = new URL(AUTH_URL);
    u.searchParams.set("response_type", "code");
    u.searchParams.set("client_id", requireEnv("OURA_CLIENT_ID"));
    u.searchParams.set("redirect_uri", redirectUri);
    u.searchParams.set("scope", this.scopes.join(" "));
    u.searchParams.set("state", state);
    return u.toString();
  },

  exchangeCode(code, redirectUri) {
    return tokenRequest(TOKEN_URL, {
      grant_type: "authorization_code",
      code,
      redirect_uri: redirectUri,
      client_id: requireEnv("OURA_CLIENT_ID"),
      client_secret: requireEnv("OURA_CLIENT_SECRET"),
    });
  },

  refresh(refreshToken) {
    return tokenRequest(TOKEN_URL, {
      grant_type: "refresh_token",
      refresh_token: refreshToken,
      client_id: requireEnv("OURA_CLIENT_ID"),
      client_secret: requireEnv("OURA_CLIENT_SECRET"),
    });
  },

  async fetchObservations(accessToken, now) {
    const yesterday = new Date(now.getTime() - 24 * 3600 * 1000);
    const tomorrow = new Date(now.getTime() + 24 * 3600 * 1000);
    const days = `start_date=${isoDate(yesterday)}&end_date=${isoDate(tomorrow)}`;
    const hrSince = new Date(now.getTime() - 2 * 3600 * 1000).toISOString();
    const [sleep, workouts, readiness, stress, hr] = await Promise.all([
      getJson<Page<OuraSleep>>(`${API}/sleep?${days}`, accessToken),
      getJson<Page<OuraWorkout>>(`${API}/workout?${days}`, accessToken),
      getJson<Page<OuraReadiness>>(`${API}/daily_readiness?${days}`, accessToken),
      // daily_stress needs the "daily" scope on newer accounts; tolerate absence.
      getJson<Page<OuraStress>>(`${API}/daily_stress?${days}`, accessToken).catch(() => ({ data: [] })),
      getJson<Page<OuraHeartRate>>(
        `${API}/heartrate?start_datetime=${encodeURIComponent(hrSince)}&end_datetime=${encodeURIComponent(now.toISOString())}`,
        accessToken,
      ).catch(() => ({ data: [] })),
    ]);
    return mapOura(now, sleep.data, workouts.data, readiness.data, stress.data, hr.data);
  },

  async revoke(accessToken) {
    await fetch(`${REVOKE_URL}?access_token=${encodeURIComponent(accessToken)}`);
  },
};

const HR_CONTEXT: Record<string, HeartRateContext> = {
  sleep: "sleep",
  awake: "awake",
  rest: "rest",
  session: "rest",
  live: "live",
  workout: "workout",
};

/** Pure mapper — unit-testable without network. */
export function mapOura(
  now: Date,
  sleeps: OuraSleep[],
  workouts: OuraWorkout[],
  readiness: OuraReadiness[],
  stress: OuraStress[],
  heartRate: OuraHeartRate[],
): Observations {
  const obs = emptyObservations(now, "oura");
  obs.sleeps = sleeps
    .filter((s) => s.type !== "deleted" && s.type !== "rest")
    .map((s) => ({ start: new Date(s.bedtime_start), end: s.bedtime_end ? new Date(s.bedtime_end) : null }));
  obs.workouts = workouts.map((w) => ({ start: new Date(w.start_datetime), end: w.end_datetime ? new Date(w.end_datetime) : null }));

  const today = isoDate(now);
  const latestReadiness = readiness.filter((r) => r.score !== null).sort((a, b) => b.day.localeCompare(a.day))[0];
  if (latestReadiness && latestReadiness.score !== null) {
    const measuredAt = latestReadiness.timestamp ? new Date(latestReadiness.timestamp) : new Date(`${latestReadiness.day}T08:00:00Z`);
    obs.recovery = { score: latestReadiness.score, lowThreshold: OURA_LOW_READINESS, measuredAt };
  }

  const todayStress = stress.find((s) => s.day === today && s.day_summary);
  if (todayStress) {
    const level = todayStress.day_summary === "stressful" ? "high" : todayStress.day_summary === "restored" ? "low" : "normal";
    obs.stress = { level, measuredAt: now };
  }

  const latestHr = heartRate
    .filter((h) => HR_CONTEXT[h.source])
    .sort((a, b) => b.timestamp.localeCompare(a.timestamp))[0];
  if (latestHr) obs.latestHeartRate = { timestamp: new Date(latestHr.timestamp), context: HR_CONTEXT[latestHr.source] };

  return obs;
}
