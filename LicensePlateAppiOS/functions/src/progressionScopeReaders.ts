/**
 * Pure readers over the keys of `user_progression/{uid}.appliedProgressionScopes`. The formats are
 * those of the key builders in `progressionCore.ts`, `claimReturnStreakDailyXpCore.ts` and
 * `recordTripRecapSharedCore.ts`. A key of any other shape is ignored.
 */

export type ProgressionScopeKeys = readonly string[];

const DAY_MS = 24 * 60 * 60 * 1000;

/** The last field of every `<name>|v1|<uid>|<value>` key. */
export function scopeValues(
  keys: ProgressionScopeKeys,
  name:
    | "lifetime_unique_region"
    | "first_find_of_day"
    | "game_ended"
    | "game_full_clear"
    | "trip_competitive_first"
    | "return_streak_daily"
    | "recap_shared"
): string[] {
  const out: string[] = [];
  for (const key of keys) {
    const parts = key.split("|");
    if (parts.length === 4 && parts[0] === name && parts[1] === "v1" && parts[3]) out.push(parts[3]);
  }
  return out;
}

/** Keys `competitive_place|<1..3>|v1|<uid>|<gameId>`. */
export function podiumScopeCount(keys: ProgressionScopeKeys): number {
  return keys.filter((key) => {
    const parts = key.split("|");
    return (
      parts.length === 5 &&
      parts[0] === "competitive_place" &&
      ["1", "2", "3"].includes(parts[1]) &&
      parts[2] === "v1"
    );
  }).length;
}

/** Keys `xp_scope|v1|<uid>|<sessionId>|<gameId>|<regionId>|<kind>`. */
export function findScopes(
  keys: ProgressionScopeKeys,
  kind: "base_region_discovery" | "competitive_first_finder"
): { sessionId: string; regionId: string }[] {
  const out: { sessionId: string; regionId: string }[] = [];
  for (const key of keys) {
    const parts = key.split("|");
    if (parts.length !== 7 || parts[0] !== "xp_scope" || parts[1] !== "v1" || parts[6] !== kind) {
      continue;
    }
    out.push({ sessionId: parts[3], regionId: parts[5] });
  }
  return out;
}

/** Different regions of each trip, from its base discovery scopes. */
export function regionsByTrip(keys: ProgressionScopeKeys): Set<string>[] {
  const bySession = new Map<string, Set<string>>();
  for (const { sessionId, regionId } of findScopes(keys, "base_region_discovery")) {
    const regions = bySession.get(sessionId) ?? new Set<string>();
    regions.add(regionId);
    bySession.set(sessionId, regions);
  }
  return [...bySession.values()];
}

/** `us` for `us-ca`; null without a country prefix. */
export function countryOfRegion(regionId: string): string | null {
  const dash = regionId.indexOf("-");
  return dash > 0 ? regionId.slice(0, dash) : null;
}

/** Days since 1970 for a real calendar day `YYYY-MM-DD`; null for anything else (`2026-02-30`). */
export function dayNumber(dayKey: string): number | null {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(dayKey)) return null;
  const ms = Date.parse(`${dayKey}T00:00:00Z`);
  if (!Number.isFinite(ms) || new Date(ms).toISOString().slice(0, 10) !== dayKey) return null;
  return ms / DAY_MS;
}

/** Longest run of consecutive calendar days; 0 without a valid day. */
export function longestDayRun(dayKeys: readonly string[]): number {
  const days = new Set(dayKeys.map(dayNumber).filter((d): d is number => d !== null));
  let best = 0;
  for (const day of days) {
    if (days.has(day - 1)) continue;
    let length = 1;
    while (days.has(day + length)) length++;
    best = Math.max(best, length);
  }
  return best;
}

/** How many of Dec–Feb, Mar–May, Jun–Aug, Sep–Nov hold at least one valid day, in any year. */
export function seasonCount(dayKeys: readonly string[]): number {
  return new Set(
    dayKeys
      .filter((key) => dayNumber(key) !== null)
      .map((key) => Math.floor((Number(key.slice(5, 7)) % 12) / 3))
  ).size;
}
