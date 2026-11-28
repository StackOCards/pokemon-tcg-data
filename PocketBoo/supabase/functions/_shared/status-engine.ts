// Provider-independent status engine (server-side source of truth).
// Mirrors PocketBoo/StatusEngine/StatusResolver.swift — keep them in sync.
// Pure TypeScript with no runtime imports so it runs under Deno and Node tests.

export type PartnerStatus =
  | "sleeping"
  | "awake"
  | "exercising"
  | "stressed"
  | "recovering"
  | "unknown";

export type HeartRateContext = "sleep" | "awake" | "rest" | "workout" | "live" | "other";

export interface Session {
  start: Date;
  /** null while still in progress */
  end: Date | null;
}

export interface Observations {
  provider: "whoop" | "oura" | null;
  fetchedAt: Date;
  sleeps: Session[];
  workouts: Session[];
  latestHeartRate: { timestamp: Date; context: HeartRateContext } | null;
  /** 0–100, provider-normalized; low when score < lowThreshold */
  recovery: { score: number; lowThreshold: number; measuredAt: Date } | null;
  stress: { level: "low" | "normal" | "high"; measuredAt: Date } | null;
}

export interface Resolution {
  status: PartnerStatus;
  confidence: number | null;
  observedAt: Date | null;
  reason: string;
}

const MIN = 60 * 1000;
const HOUR = 60 * MIN;

export const StatusRules = {
  wakeWindow: 4 * HOUR,
  heartRateWindow: 30 * MIN,
  workoutHeartRateWindow: 15 * MIN,
  maxOpenWorkout: 4 * HOUR,
  workoutCooldown: 10 * MIN,
  postWorkoutAwakeWindow: 2 * HOUR,
  recoveryWindow: 18 * HOUR,
  stressWindow: 12 * HOUR,
} as const;

export const StatusConfidence = {
  confirmedSession: 0.9,
  heartRateContext: 0.7,
  recentWake: 0.75,
  recentWorkoutEnd: 0.6,
  lowRecovery: 0.55,
  stressInference: 0.35,
} as const;

export const PRIORITY: Record<PartnerStatus, number> = {
  sleeping: 0,
  exercising: 1,
  awake: 2,
  recovering: 3,
  stressed: 4,
  unknown: 5,
};

export function emptyObservations(now: Date, provider: Observations["provider"] = null): Observations {
  return { provider, fetchedAt: now, sleeps: [], workouts: [], latestHeartRate: null, recovery: null, stress: null };
}

/** Combine observations from several providers for the same person. */
export function mergeObservations(now: Date, list: Observations[]): Observations {
  const merged = emptyObservations(now);
  for (const o of list) {
    merged.sleeps.push(...o.sleeps);
    merged.workouts.push(...o.workouts);
    if (o.latestHeartRate && (!merged.latestHeartRate || o.latestHeartRate.timestamp > merged.latestHeartRate.timestamp)) {
      merged.latestHeartRate = o.latestHeartRate;
    }
    if (o.recovery && (!merged.recovery || o.recovery.measuredAt > merged.recovery.measuredAt)) merged.recovery = o.recovery;
    if (o.stress && (!merged.stress || o.stress.measuredAt > merged.stress.measuredAt)) merged.stress = o.stress;
  }
  merged.provider = list.length === 1 ? list[0].provider : null;
  return merged;
}

export function resolveStatus(now: Date, obs: Observations): Resolution {
  const age = (d: Date) => now.getTime() - d.getTime();
  const isActive = (s: Session) => s.start <= now && (s.end === null || s.end > now);
  const latestEnd = (sessions: Session[]) =>
    sessions
      .map((s) => s.end)
      .filter((e): e is Date => e !== null && e <= now)
      .sort((a, b) => b.getTime() - a.getTime())[0] ?? null;

  const candidates: Resolution[] = [];
  const hr = obs.latestHeartRate;

  // Sleeping
  const activeSleep = obs.sleeps.find(isActive);
  if (activeSleep) {
    candidates.push({ status: "sleeping", confidence: StatusConfidence.confirmedSession, observedAt: activeSleep.start, reason: "sleep session in progress" });
  } else if (hr && hr.context === "sleep" && age(hr.timestamp) <= StatusRules.heartRateWindow) {
    candidates.push({ status: "sleeping", confidence: StatusConfidence.heartRateContext, observedAt: hr.timestamp, reason: "recent heart rate tagged as sleep" });
  }

  // Exercising
  const activeWorkout = obs.workouts.find((w) => isActive(w) && age(w.start) <= StatusRules.maxOpenWorkout);
  const lastWorkoutEnd = latestEnd(obs.workouts);
  if (activeWorkout) {
    candidates.push({ status: "exercising", confidence: StatusConfidence.confirmedSession, observedAt: activeWorkout.start, reason: "workout in progress" });
  } else if (hr && hr.context === "workout" && age(hr.timestamp) <= StatusRules.workoutHeartRateWindow) {
    candidates.push({ status: "exercising", confidence: StatusConfidence.heartRateContext, observedAt: hr.timestamp, reason: "recent heart rate tagged as workout" });
  } else if (lastWorkoutEnd && age(lastWorkoutEnd) <= StatusRules.workoutCooldown) {
    candidates.push({ status: "exercising", confidence: StatusConfidence.recentWorkoutEnd, observedAt: lastWorkoutEnd, reason: "workout just finished" });
  }

  // Awake
  const lastWake = latestEnd(obs.sleeps);
  if (lastWake && age(lastWake) <= StatusRules.wakeWindow && !activeSleep) {
    candidates.push({ status: "awake", confidence: StatusConfidence.recentWake, observedAt: lastWake, reason: "woke up recently" });
  } else if (hr && ["awake", "live", "rest"].includes(hr.context) && age(hr.timestamp) <= StatusRules.heartRateWindow) {
    candidates.push({ status: "awake", confidence: StatusConfidence.heartRateContext, observedAt: hr.timestamp, reason: "recent awake heart rate" });
  } else if (lastWorkoutEnd && age(lastWorkoutEnd) <= StatusRules.postWorkoutAwakeWindow) {
    candidates.push({ status: "awake", confidence: StatusConfidence.recentWorkoutEnd, observedAt: lastWorkoutEnd, reason: "finished a workout recently" });
  }

  // Recovering
  const r = obs.recovery;
  if (r && age(r.measuredAt) <= StatusRules.recoveryWindow && r.score < r.lowThreshold) {
    candidates.push({ status: "recovering", confidence: StatusConfidence.lowRecovery, observedAt: r.measuredAt, reason: "low recovery score" });
  }

  // Stressed (weakest signal — can never beat sleep/workout because of PRIORITY)
  const s = obs.stress;
  if (s && s.level === "high" && age(s.measuredAt) <= StatusRules.stressWindow) {
    candidates.push({ status: "stressed", confidence: StatusConfidence.stressInference, observedAt: s.measuredAt, reason: "high stress summary" });
  }

  candidates.sort((a, b) => PRIORITY[a.status] - PRIORITY[b.status]);
  return candidates[0] ?? { status: "unknown", confidence: null, observedAt: null, reason: "insufficient evidence" };
}
