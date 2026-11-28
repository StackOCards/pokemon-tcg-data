// Node test runner (no Deno needed):
//   node --experimental-strip-types --test supabase/tests/edge.test.ts
// Covers the status engine, provider mappers and token encryption.
import assert from "node:assert/strict";
import { test } from "node:test";

// Minimal Deno shim for modules that read env at call time.
const env: Record<string, string> = { TOKEN_ENCRYPTION_KEY: Buffer.alloc(32, 7).toString("base64") };
(globalThis as any).Deno = { env: { get: (k: string) => env[k] } };

const { resolveStatus, emptyObservations, mergeObservations } = await import("../functions/_shared/status-engine.ts");
const { mapWhoop } = await import("../functions/_shared/providers/whoop.ts");
const { mapOura } = await import("../functions/_shared/providers/oura.ts");
const { encrypt, decrypt } = await import("../functions/_shared/crypto.ts");

const now = new Date("2026-11-28T15:00:00Z");
const ago = (min: number) => new Date(now.getTime() - min * 60_000);

test("no evidence is unknown, never awake", () => {
  assert.equal(resolveStatus(now, emptyObservations(now)).status, "unknown");
});

test("priority: sleeping > exercising > awake > recovering > stressed", () => {
  const o = emptyObservations(now);
  o.stress = { level: "high", measuredAt: ago(5) };
  o.recovery = { score: 10, lowThreshold: 34, measuredAt: ago(60) };
  assert.equal(resolveStatus(now, o).status, "recovering");
  o.sleeps = [{ start: ago(600), end: ago(30) }];
  assert.equal(resolveStatus(now, o).status, "awake");
  o.workouts = [{ start: ago(10), end: null }];
  assert.equal(resolveStatus(now, o).status, "exercising");
  o.sleeps.push({ start: ago(5), end: null });
  assert.equal(resolveStatus(now, o).status, "sleeping");
});

test("stress alone is low confidence", () => {
  const o = emptyObservations(now);
  o.stress = { level: "high", measuredAt: ago(30) };
  const r = resolveStatus(now, o);
  assert.equal(r.status, "stressed");
  assert.ok((r.confidence ?? 1) < 0.5);
});

test("abandoned open workout is ignored", () => {
  const o = emptyObservations(now);
  o.workouts = [{ start: ago(6 * 60), end: null }];
  assert.notEqual(resolveStatus(now, o).status, "exercising");
});

test("WHOOP mapper: processed sleep → awake; low recovery threshold 34", () => {
  const obs = mapWhoop(now,
    [{ start: ago(540).toISOString(), end: ago(45).toISOString(), nap: false, score_state: "SCORED" }],
    [],
    [{ created_at: ago(40).toISOString(), updated_at: ago(40).toISOString(), score_state: "SCORED", score: { recovery_score: 22 } }]);
  assert.equal(obs.provider, "whoop");
  assert.equal(obs.recovery?.lowThreshold, 34);
  assert.equal(resolveStatus(now, obs).status, "awake");
});

test("WHOOP mapper skips unscorable sleeps", () => {
  const obs = mapWhoop(now, [{ start: ago(100).toISOString(), end: ago(20).toISOString(), nap: true, score_state: "UNSCORABLE" }], [], []);
  assert.equal(obs.sleeps.length, 0);
});

test("Oura mapper: sleep heart rate → sleeping; deleted sleeps ignored", () => {
  const obs = mapOura(now,
    [{ bedtime_start: ago(300).toISOString(), bedtime_end: ago(200).toISOString(), type: "deleted" }],
    [], [], [],
    [{ bpm: 52, source: "sleep", timestamp: ago(8).toISOString() }, { bpm: 70, source: "awake", timestamp: ago(90).toISOString() }]);
  assert.equal(obs.sleeps.length, 0);
  assert.equal(obs.latestHeartRate?.context, "sleep");
  assert.equal(resolveStatus(now, obs).status, "sleeping");
});

test("Oura mapper: stressful day + low readiness", () => {
  const obs = mapOura(now, [], [], [{ day: "2026-11-28", score: 48, timestamp: ago(400).toISOString() }],
    [{ day: "2026-11-28", day_summary: "stressful" }], []);
  assert.equal(obs.stress?.level, "high");
  assert.equal(obs.recovery?.lowThreshold, 60);
  assert.equal(resolveStatus(now, obs).status, "recovering"); // recovery outranks inferred stress
});

test("merging WHOOP + Oura keeps the strongest evidence", () => {
  const w = mapWhoop(now, [], [{ start: ago(12).toISOString(), end: null }], []);
  const o = mapOura(now, [], [], [], [{ day: "2026-11-28", day_summary: "stressful" }], []);
  assert.equal(resolveStatus(now, mergeObservations(now, [w, o])).status, "exercising");
});

test("token encryption round-trips and is randomized", async () => {
  const a = await encrypt("secret-token");
  const b = await encrypt("secret-token");
  assert.notEqual(a, b);
  assert.equal(await decrypt(a), "secret-token");
});
