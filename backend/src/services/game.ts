const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const isUuid = (v: unknown): v is string => typeof v === "string" && UUID_RE.test(v);

function obj(body: unknown): Record<string, unknown> | null {
  return typeof body === "object" && body !== null && !Array.isArray(body)
    ? (body as Record<string, unknown>) : null;
}
function boundedInt(v: unknown, min: number, max: number, fallback?: number): number | null {
  if (v === undefined && fallback !== undefined) return fallback;
  if (typeof v !== "number" || !Number.isFinite(v)) return null;
  const n = Math.floor(v);
  return n < min || n > max ? null : n;
}
function cleanText(v: unknown, max: number, fallback?: string): string | null {
  if (v === undefined && fallback !== undefined) return fallback;
  if (typeof v !== "string") return null;
  const t = v.trim();
  return t.length === 0 || t.length > max ? null : t;
}

export function validatePlayerBody(body: unknown) {
  const b = obj(body); if (!b) return { ok: false as const, error: "JSON body is required" };
  const deviceId = cleanText(b.deviceId, 128);
  const displayName = cleanText(b.displayName, 40, "Explorer");
  if (!deviceId) return { ok: false as const, error: "deviceId is required (max 128 chars)" };
  if (!displayName) return { ok: false as const, error: "displayName must be 1-40 chars" };
  return { ok: true as const, deviceId, displayName };
}

export function validatePlayerPatch(body: unknown) {
  const b = obj(body); if (!b) return { ok: false as const, error: "JSON body is required" };
  const patch: Record<string, string | number> = {};
  if (b.displayName !== undefined) { const v = cleanText(b.displayName, 40); if (!v) return { ok:false as const, error:"displayName must be 1-40 chars" }; patch.displayName = v; }
  if (b.selectedCharacter !== undefined) { const v = cleanText(b.selectedCharacter, 40); if (!v) return { ok:false as const, error:"selectedCharacter invalid" }; patch.selectedCharacter = v; }
  for (const [key, max] of [["coins", 100_000_000], ["gems", 10_000_000]] as const) {
    if (b[key] !== undefined) { const v = boundedInt(b[key], 0, max); if (v === null) return { ok:false as const, error:`${key} out of bounds` }; patch[key] = v; }
  }
  if (Object.keys(patch).length === 0) return { ok: false as const, error: "Nothing to update" };
  return { ok: true as const, patch };
}

export function validateRunBody(body: unknown) {
  const b = obj(body); if (!b) return { ok: false as const, error: "JSON body is required" };
  const playerId = b.playerId === undefined ? undefined : b.playerId;
  const deviceId = b.deviceId === undefined ? undefined : cleanText(b.deviceId, 128);
  if (playerId !== undefined && !isUuid(playerId)) return { ok:false as const, error:"playerId must be a UUID" };
  if (deviceId === null) return { ok:false as const, error:"deviceId invalid" };
  if (!playerId && !deviceId) return { ok:false as const, error:"playerId or deviceId is required" };
  const score = boundedInt(b.score, 0, 100_000_000);
  const distanceM = boundedInt(b.distanceM, 0, 10_000_000);
  const coins = boundedInt(b.coins, 0, 1_000_000, 0);
  const gems = boundedInt(b.gems, 0, 100_000, 0);
  const multiplierMax = boundedInt(b.multiplierMax, 1, 100, 1);
  const durationSec = boundedInt(b.durationSec, 0, 86_400, 0);
  const character = cleanText(b.character, 40, "boy");
  const environmentReached = cleanText(b.environmentReached, 60, "Jungle Temple");
  const deathReason = cleanText(b.deathReason, 60, "guardian_attack");
  if ([score,distanceM,coins,gems,multiplierMax,durationSec].includes(null) || !character || !environmentReached || !deathReason) {
    return { ok:false as const, error:"Run stats missing or out of bounds" };
  }
  return { ok:true as const, playerId: playerId as string|undefined, deviceId: deviceId ?? undefined,
    score: score!, distanceM: distanceM!, coins: coins!, gems: gems!, multiplierMax: multiplierMax!,
    durationSec: durationSec!, character, environmentReached, deathReason };
}

export function validateProgressBody(body: unknown) {
  const b = obj(body); if (!b) return { ok: false as const, error: "JSON body is required" };
  const arr = (v: unknown, fallback: unknown[]) => v === undefined ? fallback : (Array.isArray(v) && v.length <= 500 ? v : null);
  const rec = (v: unknown) => v === undefined ? {} : (typeof v === "object" && v !== null && !Array.isArray(v) ? v : null);
  const unlockedCharacters = arr(b.unlockedCharacters, ["boy"]);
  const completedMissions = arr(b.completedMissions, []);
  const achievements = arr(b.achievements, []);
  const powerupLevels = rec(b.powerupLevels);
  const settings = rec(b.settings);
  const dailyStreak = boundedInt(b.dailyStreak, 0, 100_000, 0);
  let lastDailyRewardAt: Date | null = null;
  if (b.lastDailyRewardAt !== undefined && b.lastDailyRewardAt !== null) {
    if (typeof b.lastDailyRewardAt !== "string" || Number.isNaN(Date.parse(b.lastDailyRewardAt))) {
      return { ok:false as const, error:"lastDailyRewardAt must be an ISO date" };
    }
    lastDailyRewardAt = new Date(b.lastDailyRewardAt);
  }
  if (!unlockedCharacters || !completedMissions || !achievements || !powerupLevels || !settings || dailyStreak === null) {
    return { ok:false as const, error:"Progress fields invalid" };
  }
  return { ok:true as const, unlockedCharacters, completedMissions, achievements, powerupLevels, settings, dailyStreak, lastDailyRewardAt };
}
