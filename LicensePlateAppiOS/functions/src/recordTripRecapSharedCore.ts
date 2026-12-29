/** Pure helpers for `recordTripRecapShared` (unit-testable). */

import { getMergedAppliedProgressionScopes } from "./claimReturnStreakDailyXpCore";

/** `details.reason`: the server does not (yet) hold this trip as ended; the app may try again. */
export const RECAP_TRIP_NOT_ENDED_REASON = "recap_trip_not_ended";
/** `details.reason`: the caller is not on this trip's roster, or there is no such trip. */
export const RECAP_NOT_TRIP_MEMBER_REASON = "recap_not_trip_member";

export function recapSharedScopeKey(userId: string, sessionId: string): string {
  return `recap_shared|v1|${userId}|${sessionId}`;
}

/** A usable document id that cannot break the `|`-separated scope key. */
export function normalizeRecapSessionId(value: unknown): string | null {
  if (typeof value !== "string") return null;
  return /^[^/|]+$/.test(value) ? value : null;
}

export type RecapSharedPlan =
  | { outcome: "rejected"; reason: "not_member" | "trip_not_ended" }
  | { outcome: "already_recorded"; scopeKey: string }
  | { outcome: "record"; scopeKey: string };

export function planRecapShared(input: {
  userId: string;
  sessionId: string;
  isMember: boolean;
  /** `trip_sessions/{id}.canonicalStatus`. A cancelled trip has no recap. */
  canonicalStatus: unknown;
  progressionData: Record<string, unknown>;
}): RecapSharedPlan {
  if (!input.isMember) return { outcome: "rejected", reason: "not_member" };
  if (input.canonicalStatus !== "ended") return { outcome: "rejected", reason: "trip_not_ended" };
  const scopeKey = recapSharedScopeKey(input.userId, input.sessionId);
  const scopes = getMergedAppliedProgressionScopes(input.progressionData);
  if (scopes && scopes[scopeKey] != null) return { outcome: "already_recorded", scopeKey };
  return { outcome: "record", scopeKey };
}
