/**
 * Pure progression deltas for `user_progression` (Swift parity: TripParticipantRanking + lifetime credit rules).
 * Component grants: one xp_grants row + scope per component (see progressionXpAmounts.ts).
 */

import * as admin from "firebase-admin";
import {
  PK,
  KIND_REGION_FOUND,
  KIND_DISCOVERY_REJECTED,
  REJECTION_SERVER_LATE_COMPETITIVE,
  REJECTION_INVALID_PARTICIPANT,
  replayDiscoveriesFromDocs,
} from "./gameplayEventResolver";
import { parseCommonConfigGameMode, parseTeamsDataBase64 } from "./publicLifetimeStatsCore";
import {
  XP_AMOUNTS,
  XP_PER_ACCEPTED_REGION_FOUND,
  XP_PER_COMPETITIVE_FIRST_FINDER_BONUS,
  XP_PER_COMPETITIVE_FIRST_PLACE_FINISH,
} from "./progressionXpAmounts";
import { XP_GRANT_REASON, type XpGrantReason } from "./xpGrantLedgerCore";
import { normalizeXpDayKey, utcDayKeyFromUnixSeconds } from "./xpDayKey";
import {
  COMEBACK_MIN_FINDS,
  findFacts,
  gameEndFacts,
  tripEndFacts,
  type AchievementFactGrant,
  type GameFind,
} from "./achievementFactsCore";
import { isDeletedUserTombstoneId } from "./accountDeletionDeidentifyCore";

export {
  XP_PER_ACCEPTED_REGION_FOUND,
  XP_PER_COMPETITIVE_FIRST_FINDER_BONUS,
  XP_PER_COMPETITIVE_FIRST_PLACE_FINISH,
  XP_AMOUNTS,
  // Re-exported: this module has been their import site since the XP day key existed.
  normalizeXpDayKey,
  utcDayKeyFromUnixSeconds,
};

export const KIND_GAME_ENDED = "game_ended";
export const KIND_GAME_COMPLETED = "game_completed";
export const KIND_TRIP_ENDED = "trip_ended";

type DiscoveryRow = {
  id: string;
  gameInstanceId: string;
  participantId: string;
  targetId: string;
  discoveredAt: admin.firestore.Timestamp;
  inputMethod: string;
  serverCommittedAtSec: number;
  /** FR-28h: server-stamped late replay (excluded from competitive OUTCOME). */
  isLateReplay?: boolean;
};

type GameCredit = { discoveryId: string; participantId: string; weight: number; teamId?: string | null };

type ParticipantContribution = {
  participantId: string;
  discoveryCount: number;
  weightedScore: number;
  firstFindCount: number;
};

export type ProgressionComponentGrant = {
  scopeKey: string;
  amount: number;
  reason: XpGrantReason;
  acceptedRegionFindCount?: number;
  competitiveFirstPlaceFinishes?: number;
  awardEverCompetitiveFirstPlace?: boolean;
  /** Achievement facts that land with this component (`user_progression.achievementFacts`). */
  facts?: AchievementFactGrant;
  /**
   * The facts belong to this EVENT, not to the scope. Set at the first committed end of a game: a
   * later end of the same game may be handled first and take the `game_ended` scope without facts
   * (pc12). Only one event ever carries them, and `appliedProgressionEvents` stops its replay.
   */
  factsOncePerEvent?: boolean;
};

export type ProgressionUserDelta = {
  totalXp: number;
  acceptedRegionFindCount: number;
  competitiveFirstPlaceFinishes: number;
  /** Set true in Firestore merge when this delta includes a competitive first-place finish. */
  awardEverCompetitiveFirstPlace: boolean;
};

function stringifyPayload(p: Record<string, unknown> | null | undefined): Record<string, string> {
  const out: Record<string, string> = {};
  if (!p || typeof p !== "object") return out;
  for (const [k, v] of Object.entries(p)) {
    if (v === null || v === undefined) continue;
    out[k] = typeof v === "string" ? v : String(v);
  }
  return out;
}

function discoveryOrderingAscending(a: DiscoveryRow, b: DiscoveryRow): number {
  const as = a.discoveredAt.seconds + a.discoveredAt.nanoseconds / 1e9;
  const bs = b.discoveredAt.seconds + b.discoveredAt.nanoseconds / 1e9;
  if (as !== bs) return as - bs;
  const aSrv = a.serverCommittedAtSec > 0 ? a.serverCommittedAtSec : Number.MAX_SAFE_INTEGER;
  const bSrv = b.serverCommittedAtSec > 0 ? b.serverCommittedAtSec : Number.MAX_SAFE_INTEGER;
  if (aSrv !== bSrv) return aSrv - bSrv;
  if (a.targetId !== b.targetId) return a.targetId < b.targetId ? -1 : 1;
  return a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
}

function teamIdFor(participantId: string, teams: { id: string; participantUserIds: string[] }[]): string | null {
  if (!teams.length) return null;
  const t = teams.find((x) => x.participantUserIds.includes(participantId));
  return t?.id ?? null;
}

function calcCredits(
  mode: "collaborative" | "competitive",
  discovery: DiscoveryRow,
  existingForTarget: DiscoveryRow[],
  teams: { id: string; participantUserIds: string[] }[]
): GameCredit[] {
  if (mode === "collaborative") {
    const allFinderIds = new Set(existingForTarget.map((d) => d.participantId));
    allFinderIds.add(discovery.participantId);
    const count = allFinderIds.size;
    const weight = count > 0 ? 1.0 / count : 1.0;
    return [...allFinderIds].map((participantId) => ({
      discoveryId: discovery.id,
      participantId,
      weight,
      teamId: teamIdFor(participantId, teams),
    }));
  }
  return [
    {
      discoveryId: discovery.id,
      participantId: discovery.participantId,
      weight: 1.0,
      teamId: teamIdFor(discovery.participantId, teams),
    },
  ];
}

function creditsForGameDiscoveries(
  mode: "collaborative" | "competitive",
  discoveriesByTarget: Map<string, DiscoveryRow[]>,
  teams: { id: string; participantUserIds: string[] }[]
): GameCredit[] {
  const isShared = mode === "collaborative";
  const out: GameCredit[] = [];
  for (const [, targetDiscoveries] of discoveriesByTarget) {
    const sorted = [...targetDiscoveries].sort(discoveryOrderingAscending);
    const discovery = isShared ? sorted[sorted.length - 1] : sorted[0];
    if (!discovery) continue;
    const existing = isShared ? sorted.slice(0, -1) : sorted.slice(1);
    out.push(...calcCredits(mode, discovery, existing, teams));
  }
  return out;
}

function buildFirstFindCountByParticipant(discoveries: DiscoveryRow[]): Record<string, number> {
  const byKey = new Map<string, DiscoveryRow[]>();
  for (const d of discoveries) {
    const k = `${d.gameInstanceId}_${d.targetId}`;
    byKey.set(k, [...(byKey.get(k) || []), d]);
  }
  const firstFindCount: Record<string, number> = {};
  for (const list of byKey.values()) {
    const sorted = [...list].sort(discoveryOrderingAscending);
    const firstId = sorted[0]?.participantId;
    if (firstId) {
      firstFindCount[firstId] = (firstFindCount[firstId] || 0) + 1;
    }
  }
  return firstFindCount;
}

function contributionSummary(discoveries: DiscoveryRow[], credits: GameCredit[]): ParticipantContribution[] {
  const discoveryCountByParticipant: Record<string, number> = {};
  for (const d of discoveries) {
    discoveryCountByParticipant[d.participantId] = (discoveryCountByParticipant[d.participantId] || 0) + 1;
  }
  let weightedScoreByParticipant: Record<string, number>;
  if (credits.length === 0) {
    weightedScoreByParticipant = Object.fromEntries(
      Object.entries(discoveryCountByParticipant).map(([k, v]) => [k, v])
    );
  } else {
    weightedScoreByParticipant = {};
    for (const c of credits) {
      weightedScoreByParticipant[c.participantId] =
        (weightedScoreByParticipant[c.participantId] || 0) + c.weight;
    }
  }
  const firstFind = buildFirstFindCountByParticipant(discoveries);
  const allIds = new Set([
    ...Object.keys(discoveryCountByParticipant),
    ...Object.keys(weightedScoreByParticipant),
  ]);
  return [...allIds].sort().map((participantId) => ({
    participantId,
    discoveryCount: discoveryCountByParticipant[participantId] || 0,
    weightedScore: weightedScoreByParticipant[participantId] || 0,
    firstFindCount: firstFind[participantId] || 0,
  }));
}

function mergeWithRoster(rosterUserIds: string[], contributions: ParticipantContribution[]): ParticipantContribution[] {
  const byId = new Map(contributions.map((c) => [c.participantId, c]));
  for (const uid of rosterUserIds) {
    if (!byId.has(uid)) {
      byId.set(uid, {
        participantId: uid,
        discoveryCount: 0,
        weightedScore: 0,
        firstFindCount: 0,
      });
    }
  }
  return [...byId.values()].sort((a, b) => a.participantId.localeCompare(b.participantId));
}

/**
 * Swift `TripParticipantRanking.rankContributions` parity: sort by weightedScore desc, firstFindCount desc,
 * discoveryCount desc, participantId asc; competition ranks (1,1,3).
 */
export function rankContributionsSwiftParity(items: ParticipantContribution[]): { participantId: string; rank: number }[] {
  if (items.length === 0) return [];

  const sorted = [...items].sort((a, b) => {
    if (a.weightedScore !== b.weightedScore) {
      return b.weightedScore - a.weightedScore;
    }
    if (a.firstFindCount !== b.firstFindCount) {
      return b.firstFindCount - a.firstFindCount;
    }
    if (a.discoveryCount !== b.discoveryCount) {
      return b.discoveryCount - a.discoveryCount;
    }
    return a.participantId.localeCompare(b.participantId);
  });

  const result: { participantId: string; rank: number }[] = [];
  let currentRank = 1;
  for (let index = 0; index < sorted.length; index++) {
    const c = sorted[index];
    if (index > 0) {
      const prev = sorted[index - 1];
      if (c.weightedScore !== prev.weightedScore) {
        currentRank = index + 1;
      }
    }
    result.push({ participantId: c.participantId, rank: currentRank });
  }
  return result;
}

/** All participant ids tied for first place (competition rank 1). */
export function competitiveFirstPlaceParticipantIds(mergedContributions: ParticipantContribution[]): string[] {
  const ranked = rankContributionsSwiftParity(mergedContributions);
  return ranked.filter((r) => r.rank === 1).map((r) => r.participantId);
}

export function participantsAtRank(
  mergedContributions: ParticipantContribution[],
  rank: number
): string[] {
  const ranked = rankContributionsSwiftParity(mergedContributions);
  return ranked.filter((r) => r.rank === rank).map((r) => r.participantId);
}

export function baseRegionDiscoveryScopeKey(input: {
  userId: string;
  sessionId: string;
  payload: Record<string, unknown> | null | undefined;
}): string | null {
  const payload = stringifyPayload(input.payload);
  const gameInstanceId = payload[PK.gameInstanceId];
  const regionId = payload[PK.regionId];
  if (!gameInstanceId || !regionId) return null;
  return `xp_scope|v1|${input.userId}|${input.sessionId}|${gameInstanceId}|${regionId}|base_region_discovery`;
}

export function competitiveFirstFinderScopeKey(input: {
  userId: string;
  sessionId: string;
  payload: Record<string, unknown> | null | undefined;
}): string | null {
  const payload = stringifyPayload(input.payload);
  const gameInstanceId = payload[PK.gameInstanceId];
  const regionId = payload[PK.regionId];
  if (!gameInstanceId || !regionId) return null;
  return `xp_scope|v1|${input.userId}|${input.sessionId}|${gameInstanceId}|${regionId}|competitive_first_finder`;
}

export function lifetimeUniqueRegionScopeKey(userId: string, regionId: string): string {
  return `lifetime_unique_region|v1|${userId}|${regionId}`;
}

export function firstFindOfDayScopeKey(userId: string, dayKey: string): string {
  return `first_find_of_day|v1|${userId}|${dayKey}`;
}

export function gameEndedScopeKey(userId: string, gameInstanceId: string): string {
  return `game_ended|v1|${userId}|${gameInstanceId}`;
}

export function gameFullClearScopeKey(userId: string, gameInstanceId: string): string {
  return `game_full_clear|v1|${userId}|${gameInstanceId}`;
}

export function competitivePlaceScopeKey(
  userId: string,
  gameInstanceId: string,
  place: 1 | 2 | 3
): string {
  return `competitive_place|${place}|v1|${userId}|${gameInstanceId}`;
}

export function tripEndedScopeKey(userId: string, sessionId: string): string {
  return `trip_ended|v1|${userId}|${sessionId}`;
}

export function tripParticipationScopeKey(userId: string, sessionId: string): string {
  return `trip_participation|v1|${userId}|${sessionId}`;
}

export function tripCompetitiveFirstScopeKey(userId: string, sessionId: string): string {
  return `trip_competitive_first|v1|${userId}|${sessionId}`;
}

/** Idempotent XP grant scope when an achievement unlock is persisted server-side. */
export function achievementUnlockScopeKey(userId: string, achievementId: string): string {
  return `achievement_xp|v1|${userId}|${achievementId}`;
}

function emptyDelta(): ProgressionUserDelta {
  return {
    totalXp: 0,
    acceptedRegionFindCount: 0,
    competitiveFirstPlaceFinishes: 0,
    awardEverCompetitiveFirstPlace: false,
  };
}

function sumComponents(components: ProgressionComponentGrant[]): ProgressionUserDelta {
  const d = emptyDelta();
  for (const c of components) {
    d.totalXp += c.amount;
    d.acceptedRegionFindCount += c.acceptedRegionFindCount ?? 0;
    d.competitiveFirstPlaceFinishes += c.competitiveFirstPlaceFinishes ?? 0;
    if (c.awardEverCompetitiveFirstPlace) d.awardEverCompetitiveFirstPlace = true;
  }
  return d;
}

/**
 * Whether a `discovery_rejected` still pays the find (base + lifetime-unique + first-of-day,
 * never the competitive +5). Two rejections do, both of them never accepted as a `region_found`:
 *
 * - a late competitive find (`server_rejected_late_competitive`);
 * - §3.1.1 item 24 (OD-17): a find refused because the trip now reads as solo while a partner
 *   who has left still holds the plate (`rejected_invalid_participant`). The device already
 *   showed that find's XP, and a shown number never goes down.
 *
 * A superseded finder already received `region_found` XP, so that rejection pays nothing.
 *
 * `rejected_invalid_participant` is ALSO the reason a client writes for its own tap-time
 * rejection — a find it refused and never credited — which the resolver passes through under
 * the client's event id. Only the server's rejection carries `serverResolvedAt` (the FR-76
 * allowlist strips it from anything a client sends), so that key is what proves the server
 * wrote it. Neither the reason nor the `srvrej_` id can: a client names its own event ids.
 */
function rejectionPaysFind(payload: Record<string, string>): boolean {
  const reason = payload[PK.rejectionReason];
  if (reason === REJECTION_SERVER_LATE_COMPETITIVE) return true;
  return reason === REJECTION_INVALID_PARTICIPANT && Boolean(payload[PK.serverResolvedAt]);
}

/** The facts to write for an event not applied yet, given the scopes already on the document. */
export function factGrantsToApply(
  planned: readonly ProgressionComponentGrant[],
  appliedScopes: Readonly<Record<string, unknown>>
): AchievementFactGrant[] {
  return planned.flatMap((c) =>
    c.facts && (c.factsOncePerEvent || appliedScopes[c.scopeKey] == null) ? [c.facts] : []
  );
}

function appendFindBonuses(input: {
  uid: string;
  sessionId: string;
  payload: Record<string, string>;
  includeFirstFinder: boolean;
  dayKey: string | null;
  components: ProgressionComponentGrant[];
}): void {
  const baseScope = baseRegionDiscoveryScopeKey({
    userId: input.uid,
    sessionId: input.sessionId,
    payload: input.payload,
  });
  if (baseScope) {
    input.components.push({
      scopeKey: baseScope,
      amount: XP_AMOUNTS.baseDiscoveryXp,
      reason: XP_GRANT_REASON.REGION_FOUND,
      acceptedRegionFindCount: 1,
      facts: findFacts({
        inputMethod: input.payload[PK.inputMethod],
        xpLocalHour: input.payload[PK.xpLocalHour],
        xpDayKey: input.payload[PK.xpDayKey],
      }),
    });
  }

  if (input.includeFirstFinder) {
    const ffScope = competitiveFirstFinderScopeKey({
      userId: input.uid,
      sessionId: input.sessionId,
      payload: input.payload,
    });
    if (ffScope) {
      input.components.push({
        scopeKey: ffScope,
        amount: XP_AMOUNTS.firstFinderBonusXp,
        reason: XP_GRANT_REASON.COMPETITIVE_FIRST_FINDER,
      });
    }
  }

  const regionId = input.payload[PK.regionId];
  if (regionId) {
    input.components.push({
      scopeKey: lifetimeUniqueRegionScopeKey(input.uid, regionId),
      amount: XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp,
      reason: XP_GRANT_REASON.LIFETIME_UNIQUE_REGION,
    });
  }

  if (input.dayKey) {
    input.components.push({
      scopeKey: firstFindOfDayScopeKey(input.uid, input.dayKey),
      amount: XP_AMOUNTS.firstFindOfDayBonusXp,
      reason: XP_GRANT_REASON.FIRST_FIND_OF_DAY,
    });
  }
}

/**
 * §3.1.1 item 27, cases 1 and 2 (owner ruling 2026-11-16): the find XP the device already showed
 * for a `region_found` the resolver refuses as too late (`replay outside game window`,
 * `replay horizon expired`). Exactly what the device shows at tap time and what a late
 * competitive rejection pays — base + lifetime-unique + first-of-day — never the +5 First Finder
 * (the device shows that only after the server confirms the find).
 *
 * Shown means stamped by the device's tap path: that path writes `xpDayKey` on every find it
 * records and credits, so a find without a well-formed device day was never shown and is paid
 * nothing. The day key is the DEVICE's, never a server fallback (OD-16).
 *
 * The base award keeps its `acceptedRegionFindCount: 1`, like a late competitive rejection: the
 * device counted the find at tap time (`ProgressionLocalEngine`), and once the event id is stamped
 * the device stops counting it locally, so the server count must carry it or the shown count drops.
 * The game itself is untouched.
 */
export function shownFindXpComponentsForRefusedLateFind(input: {
  uid: string;
  sessionId: string;
  payload: Record<string, unknown> | null | undefined;
}): ProgressionComponentGrant[] {
  const payload = stringifyPayload(input.payload);
  const dayKey = normalizeXpDayKey(payload[PK.xpDayKey]);
  if (!dayKey) return [];
  const components: ProgressionComponentGrant[] = [];
  appendFindBonuses({
    uid: input.uid,
    sessionId: input.sessionId,
    payload,
    includeFirstFinder: false,
    dayKey,
    components,
  });
  return components;
}

function replayAllDiscoveries(
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[]
): DiscoveryRow[] {
  const buckets = replayDiscoveriesFromDocs(activityEventDocs, undefined);
  const allDiscoveries: DiscoveryRow[] = [];
  for (const list of buckets.values()) {
    for (const row of list) {
      allDiscoveries.push(row);
    }
  }
  return allDiscoveries;
}

/**
 * SRS L32 (pc10, owner 2026-12-11): whether a `game_ended` payload says the server counted two or
 * more trip members when it accepted that end (`membersAtGameEnd`, server-stamped). An end without
 * the stamp counts as fewer than two; there is no fallback (the app is not released).
 */
export function gameEndHadTwoOrMoreMembers(payload: Record<string, string>): boolean {
  const count = Number.parseInt(payload[PK.membersAtGameEnd] ?? "", 10);
  return Number.isFinite(count) && count >= 2;
}

/**
 * The `game_ended` documents of Competitive games whose server stamp counted two or more trip
 * members (SRS L32, pc10). Only the FIRST committed end of each game is kept (pc12): a later end
 * of the same game never counts for "Trip victory" and never blocks another game's late first end.
 */
function qualifyingCompetitiveGameEnds(
  gameDocs: admin.firestore.QueryDocumentSnapshot[],
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[]
): admin.firestore.QueryDocumentSnapshot[] {
  const competitiveGameIds = new Set(
    gameDocs
      .filter(
        (g) =>
          parseCommonConfigGameMode(g.data().commonConfigDataBase64 as string | undefined) ===
          "competitive"
      )
      .map((g) => g.id)
  );
  if (competitiveGameIds.size === 0) return [];
  const gameEndDocs = activityEventDocs.filter((doc) => doc.data().kind === KIND_GAME_ENDED);
  return gameEndDocs.filter((doc) => {
    const payload = stringifyPayload(doc.data().payload as Record<string, unknown> | undefined);
    return (
      competitiveGameIds.has(payload[PK.gameInstanceId] ?? "") &&
      gameEndHadTwoOrMoreMembers(payload) &&
      isFirstGameEndOfItsGame(doc, gameEndDocs)
    );
  });
}

/**
 * pc12 (owner 2026-12-13, "game ended can be counted more than once"): whether no OTHER
 * `game_ended` for the same game (same payload `gameInstanceId`) was committed before this one
 * (`committedBefore`). The server stores every accepted end (a second device, another member, a
 * late offline queue, an end after Reset Game, the server's own `game-ended-<gameId>` of
 * `endLiveTripSession`); only the first committed one decides the game's outcome. An end without
 * a `gameInstanceId` counts as first.
 */
function isFirstGameEndOfItsGame(
  doc: admin.firestore.QueryDocumentSnapshot,
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[]
): boolean {
  const gameInstanceId = stringifyPayload(
    doc.data().payload as Record<string, unknown> | undefined
  )[PK.gameInstanceId];
  if (!gameInstanceId) return true;
  return !activityEventDocs.some((other) => {
    if (other.id === doc.id) return false;
    const data = other.data();
    if (data.kind !== KIND_GAME_ENDED) return false;
    const otherGameId = stringifyPayload(data.payload as Record<string, unknown> | undefined)[
      PK.gameInstanceId
    ];
    return otherGameId === gameInstanceId && committedBefore(other, doc);
  });
}

/**
 * pc12: whether the event `eventId` is a `game_ended` that is NOT the first committed end of its
 * game. False when `eventId` is missing or not in `activityEventDocs` (the trigger always finds
 * its own committed document; only pure-function callers omit it), for any other kind, and for an
 * end without a `gameInstanceId`.
 */
export function isLaterGameEndOfItsGame(
  eventId: string | undefined,
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[]
): boolean {
  if (!eventId) return false;
  const doc = activityEventDocs.find((d) => d.id === eventId);
  if (!doc || doc.data().kind !== KIND_GAME_ENDED) return false;
  return !isFirstGameEndOfItsGame(doc, activityEventDocs);
}

/**
 * Order in which Firestore COMMITTED two event documents (`createTime`, then the document id so
 * equal times still give one order). Event `timestamp`s are not used: they say when a thing
 * happened, not when the server stored it. A document without `createTime` sorts last.
 *
 * The document-id tie-break is load-bearing for a trip the SERVER ends (`endLiveTripSession`,
 * tripRosterWrites.ts): it writes `game-ended-<gameId>` for each open game and the
 * `trip-ended-…` event in ONE batch, so they share one commit time, and "game-ended-…" sorting
 * before "trip-ended-…" is what makes the trip end count those game ends (none of them is then a
 * late decider of "Trip victory"). `endLiveTripSession` refuses an event id without the
 * `trip-ended-` prefix for this reason.
 *
 * The same order decides which of several `game_ended` of one game is its first end, the only one
 * that pays a placement, a win or counts for "Trip victory" (pc12, `isFirstGameEndOfItsGame`).
 */
function committedBefore(
  a: admin.firestore.QueryDocumentSnapshot,
  b: admin.firestore.QueryDocumentSnapshot
): boolean {
  const ta = a.createTime;
  const tb = b.createTime;
  const sa = ta ? ta.seconds : Number.POSITIVE_INFINITY;
  const sb = tb ? tb.seconds : Number.POSITIVE_INFINITY;
  if (sa !== sb) return sa < sb;
  const na = ta ? ta.nanoseconds : 0;
  const nb = tb ? tb.nanoseconds : 0;
  if (na !== nb) return na < nb;
  return a.id < b.id;
}

/**
 * SRS L32 (pc10, owner 2026-12-11): "Trip victory" needs at least one Competitive game of the
 * trip that had two or more trip members at ITS OWN end — read from that game's `game_ended`
 * stamp, not from the members when the trip ends. So a game that is Competitive and played
 * alone never leads to "Trip victory", even when someone joins the trip later.
 *
 * With `tripEndDoc` (the trip end being handled), only game ends COMMITTED before it count: a
 * game end committed after it decides "Trip victory" itself (`isLateGameEndThatDecidesTripVictory`),
 * so exactly one event decides, never two with different reads of the finds.
 * LIMIT: that holds while the trip has ONE `trip_ended`. The resolver accepts more than one (any
 * member may send it; there is no already-ended check), and a second `trip_ended` counts every
 * qualifying game end committed before IT, so it can decide again. Not changed here; on the
 * later list.
 */
export function tripHasCompetitiveGameWithTwoMembersAtItsEnd(
  gameDocs: admin.firestore.QueryDocumentSnapshot[],
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[],
  tripEndDoc?: admin.firestore.QueryDocumentSnapshot
): boolean {
  return qualifyingCompetitiveGameEnds(gameDocs, activityEventDocs).some(
    (ge) => !tripEndDoc || committedBefore(ge, tripEndDoc)
  );
}

/**
 * SRS L32 (pc10): whether this `game_ended` (already known to qualify) is the one event that
 * decides "Trip victory" because it was COMMITTED after the trip end, so the trip end did not
 * count it. It decides only when no qualifying game end was committed before the trip end (the
 * trip end decided then) and no other qualifying game end was committed between the trip end and
 * it (that one decided). In the ordinary End Trip flow the game end commits before the trip end,
 * so the trip end stays the only decider. Unknown document: no decision here (fails closed).
 * A later end of the same game never gets here (pc12: the caller returns before), and later ends
 * are not in `qualifyingCompetitiveGameEnds`, so they never block a first end from deciding.
 */
function isLateGameEndThatDecidesTripVictory(
  gameEndDoc: admin.firestore.QueryDocumentSnapshot | undefined,
  gameDocs: admin.firestore.QueryDocumentSnapshot[],
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[]
): boolean {
  if (!gameEndDoc) return false;
  let tripEndDoc: admin.firestore.QueryDocumentSnapshot | undefined;
  for (const doc of activityEventDocs) {
    if (doc.data().kind !== KIND_TRIP_ENDED) continue;
    if (!tripEndDoc || committedBefore(doc, tripEndDoc)) tripEndDoc = doc;
  }
  if (!tripEndDoc || !committedBefore(tripEndDoc, gameEndDoc)) return false;
  return !qualifyingCompetitiveGameEnds(gameDocs, activityEventDocs).some(
    (ge) => ge.id !== gameEndDoc.id && committedBefore(ge, gameEndDoc)
  );
}

/**
 * FR-28h: a competitive OUTCOME (placement, winner, weighted points) is frozen at trip
 * end, so server-stamped late replays are excluded from it. Their per-find XP and their
 * lifetime-stats contribution are untouched — only the podium is frozen.
 */
export function outcomeEligibleDiscoveries(rows: DiscoveryRow[]): DiscoveryRow[] {
  return rows.filter((d) => d.isLateReplay !== true);
}

/**
 * SRS L32 (owner, 2026-12-05): a Competitive game pays a placement and a win only when at least
 * two people are trip members when the server handles the end event. ("Trip victory" reads the
 * same fact from the game's own `game_ended` stamp since pc10: see
 * `tripHasCompetitiveGameWithTwoMembersAtItsEnd`.)
 * No plate condition: a member who found nothing still counts and still gets a place.
 * KNOWN POTENTIAL CHEAT, accepted for now, to investigate later: a second account that joins
 * the trip and finds nothing turns the win bonus back on.
 */
export function hasCompetitiveOpponentAtEnd(memberUserIds: string[]): boolean {
  return new Set(memberUserIds.filter((id) => id.length > 0)).size >= 2;
}

/**
 * Who the XP trigger may PAY for one event: ids that are trip members and have planned
 * components, minus deleted-user placeholder ids (`deleted-user-<hash>`, account deletion). A
 * placeholder row has no account behind it; paying it would create
 * `user_progression/deleted-user-<hash>` (it did at a deletion trip end, and the server's
 * `game_ended` for open games, 2026-12-13, would add to that).
 *
 * Only PAYOUTS are withheld. The member list used to COUNT and RANK (`memberUserIds` into
 * `previewProgressionComponentsForActivityEvent`) keeps the placeholder: it still counts as a
 * member and keeps its rank, so a placeholder in first place means nobody is paid first place
 * and the others are not moved up.
 */
export function payableMemberIds(
  plannedUserIds: readonly string[],
  memberUserIds: readonly string[]
): string[] {
  const members = new Set(memberUserIds);
  return plannedUserIds.filter((uid) => members.has(uid) && !isDeletedUserTombstoneId(uid));
}

function tripLevelContributions(input: {
  memberUserIds: string[];
  gameDocs: admin.firestore.QueryDocumentSnapshot[];
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[];
}): ParticipantContribution[] {
  const allDiscoveries = outcomeEligibleDiscoveries(replayAllDiscoveries(input.activityEventDocs));
  const gamesById = new Map(input.gameDocs.map((d) => [d.id, d]));
  const credits: GameCredit[] = [];

  const byGame = new Map<string, DiscoveryRow[]>();
  for (const d of allDiscoveries) {
    const arr = byGame.get(d.gameInstanceId) || [];
    arr.push(d);
    byGame.set(d.gameInstanceId, arr);
  }

  for (const [gameId, gameDisco] of byGame) {
    const gameDoc = gamesById.get(gameId);
    if (!gameDoc) continue;
    const data = gameDoc.data();
    const mode = parseCommonConfigGameMode(data.commonConfigDataBase64 as string | undefined);
    const teams = parseTeamsDataBase64(data.teamsDataBase64 as string | undefined);
    const byTarget = new Map<string, DiscoveryRow[]>();
    for (const d of gameDisco) {
      const arr = byTarget.get(d.targetId) || [];
      arr.push(d);
      byTarget.set(d.targetId, arr);
    }
    credits.push(...creditsForGameDiscoveries(mode, byTarget, teams));
  }

  const raw = contributionSummary(allDiscoveries, credits);
  return mergeWithRoster(input.memberUserIds, raw);
}

/**
 * "Trip victory" (+25) for rank 1 of the whole trip. The caller has already checked that a
 * Competitive game qualifies. Who plans it: the trip end, from the game ends committed before
 * it; a `game_ended` committed after the trip end is the ONLY planner for that game (the trip end
 * did not count it). The scope key (one per user and trip) only stops the SAME user being paid
 * twice (a second delivery); what stops two DIFFERENT users each being paid from two different
 * reads of the finds is the commit-order rule (`committedBefore`), not the scope key.
 */
function appendTripVictory(
  input: {
    memberUserIds: string[];
    sessionId: string;
    gameDocs: admin.firestore.QueryDocumentSnapshot[];
    activityEventDocs: admin.firestore.QueryDocumentSnapshot[];
  },
  push: (uid: string, components: ProgressionComponentGrant[]) => void
): void {
  // FR-28h: a trip whose competitive finds were ALL late replays has no frozen result
  // to award. Without this every participant ties at zero and everyone takes first.
  if (outcomeEligibleDiscoveries(replayAllDiscoveries(input.activityEventDocs)).length === 0) {
    return;
  }
  const merged = tripLevelContributions({
    memberUserIds: input.memberUserIds,
    gameDocs: input.gameDocs,
    activityEventDocs: input.activityEventDocs,
  });
  for (const uid of participantsAtRank(merged, 1)) {
    push(uid, [
      {
        scopeKey: tripCompetitiveFirstScopeKey(uid, input.sessionId),
        amount: XP_AMOUNTS.tripCompetitiveFirstPlaceBonusXp,
        reason: XP_GRANT_REASON.TRIP_COMPETITIVE_FIRST,
      },
    ]);
  }
}

/**
 * One game's scores over `rows`, the roster included at zero. Placement, wins and the game facts
 * all rank from this.
 */
function gameStandings(
  gameDoc: admin.firestore.QueryDocumentSnapshot,
  rows: DiscoveryRow[],
  memberUserIds: string[]
): ParticipantContribution[] {
  const data = gameDoc.data();
  const byTarget = new Map<string, DiscoveryRow[]>();
  for (const d of rows) {
    byTarget.set(d.targetId, [...(byTarget.get(d.targetId) || []), d]);
  }
  const credits = creditsForGameDiscoveries(
    parseCommonConfigGameMode(data.commonConfigDataBase64 as string | undefined),
    byTarget,
    parseTeamsDataBase64(data.teamsDataBase64 as string | undefined)
  );
  return mergeWithRoster(memberUserIds, contributionSummary(rows, credits));
}

/**
 * Outcome-eligible finds of one game in discovery order. The same plate logged twice by one player
 * in one game counts once, at its earliest time (owner 2026-12-04, `platesFoundByParticipant`).
 */
function eligibleGameFinds(allDiscoveries: DiscoveryRow[], gameInstanceId: string): DiscoveryRow[] {
  const seen = new Set<string>();
  return outcomeEligibleDiscoveries(
    allDiscoveries.filter((d) => d.gameInstanceId === gameInstanceId)
  )
    .sort(discoveryOrderingAscending)
    .filter((d) => {
      const key = JSON.stringify([d.participantId, d.targetId]);
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    });
}

/** Achievement facts of every member at the first committed end of a game. */
function gameEndFactsByUser(
  gameDoc: admin.firestore.QueryDocumentSnapshot,
  memberUserIds: string[],
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[]
): Record<string, AchievementFactGrant | undefined> {
  const isCompetitive =
    parseCommonConfigGameMode(gameDoc.data().commonConfigDataBase64 as string | undefined) ===
    "competitive";
  const rows = eligibleGameFinds(replayAllDiscoveries(activityEventDocs), gameDoc.id);
  const hasResult =
    isCompetitive && hasCompetitiveOpponentAtEnd(memberUserIds) && rows.length > 0;
  const finalScores = hasResult ? gameStandings(gameDoc, rows, memberUserIds) : [];
  const halfScores =
    hasResult && rows.length >= COMEBACK_MIN_FINDS
      ? gameStandings(gameDoc, rows.slice(0, Math.floor(rows.length / 2)), memberUserIds)
      : null;

  const dayKeyByEventId = new Map(
    activityEventDocs.map((doc) => [
      doc.id,
      normalizeXpDayKey(
        stringifyPayload(doc.data().payload as Record<string, unknown> | undefined)[PK.xpDayKey]
      ),
    ])
  );
  const finds: GameFind[] = rows.map((d) => ({
    participantId: d.participantId,
    regionId: d.targetId,
    atMs: d.discoveredAt.seconds * 1000 + Math.floor(d.discoveredAt.nanoseconds / 1e6),
    dayKey: dayKeyByEventId.get(d.id) ?? null,
  }));

  return Object.fromEntries(
    memberUserIds.map((uid) => [
      uid,
      gameEndFacts({
        uid,
        isCompetitive,
        memberCount: new Set(memberUserIds.filter((id) => id.length > 0)).size,
        finds,
        winners: competitiveFirstPlaceParticipantIds(finalScores),
        finalScores,
        halfScores,
      }),
    ])
  );
}

/**
 * Achievement facts of every member at the trip end. Reads every event the trigger can see, so a
 * game end or full clear committed just after the trip end still counts when it is there in time.
 * "Cleared" is read from the `game_completed` events, not from the user's full-clear scopes: those
 * are written by other trigger runs that may not have finished. A member who joined after a game
 * was completed was not paid for it and does not have it.
 */
function tripEndFactsByUser(input: {
  memberUserIds: string[];
  gameDocs: admin.firestore.QueryDocumentSnapshot[];
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[];
  memberJoinedAt?: Record<string, unknown>;
  familyIdByUserId?: Record<string, string>;
}): Record<string, AchievementFactGrant | undefined> {
  const { memberUserIds, gameDocs, activityEventDocs } = input;
  const gameIdOf = (doc: admin.firestore.QueryDocumentSnapshot): string =>
    stringifyPayload(doc.data().payload as Record<string, unknown> | undefined)[
      PK.gameInstanceId
    ] ?? "";

  const allDiscoveries = replayAllDiscoveries(activityEventDocs);
  const endedGameIds = new Set(qualifyingCompetitiveGameEnds(gameDocs, activityEventDocs).map(gameIdOf));
  const winnersByCompetitiveGame = gameDocs
    .filter((g) => endedGameIds.has(g.id))
    .map((g) => {
      const rows = eligibleGameFinds(allDiscoveries, g.id);
      return rows.length === 0
        ? []
        : competitiveFirstPlaceParticipantIds(gameStandings(g, rows, memberUserIds));
    });

  const completions = activityEventDocs.filter((doc) => doc.data().kind === KIND_GAME_COMPLETED);
  const clearedGameIdsOf = (uid: string): Set<string> => {
    const joinedAt = input.memberJoinedAt?.[uid] as admin.firestore.Timestamp | undefined;
    return new Set(
      completions
        .filter(
          (doc) =>
            typeof joinedAt?.seconds !== "number" ||
            !doc.createTime ||
            joinedAt.seconds <= doc.createTime.seconds
        )
        .map(gameIdOf)
    );
  };

  return Object.fromEntries(
    memberUserIds.map((uid) => [
      uid,
      tripEndFacts({
        uid,
        winnersByCompetitiveGame,
        tripGameIds: gameDocs.map((g) => g.id),
        clearedGameIds: clearedGameIdsOf(uid),
        memberUserIds,
        familyIdByUserId: input.familyIdByUserId ?? {},
      }),
    ])
  );
}

/**
 * Planned component grants for one activity event (caller filters already-applied scopes).
 */
export function previewProgressionComponentsForActivityEvent(input: {
  kind: string;
  actorId: string | null | undefined;
  payload: Record<string, unknown> | null | undefined;
  memberUserIds: string[];
  sessionId: string;
  eventTimestampSeconds?: number;
  /**
   * Id of the event document being handled, found in `activityEventDocs` for its commit time
   * (L32 Trip victory, pc10). Without it a trip end counts every game end and a game end never
   * plans "Trip victory".
   */
  eventId?: string;
  gameDocs: admin.firestore.QueryDocumentSnapshot[];
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[];
  /** Trip end only: `members/{uid}.joinedAt`. A member without one counts as there all along. */
  memberJoinedAt?: Record<string, unknown>;
  /** Trip end only: `users/{uid}.activeFamilyId` of the members who are in a family. */
  familyIdByUserId?: Record<string, string>;
}): Record<string, ProgressionComponentGrant[]> {
  const payload = stringifyPayload(input.payload);
  const out: Record<string, ProgressionComponentGrant[]> = {};
  const push = (uid: string, components: ProgressionComponentGrant[]) => {
    if (!uid || components.length === 0) return;
    out[uid] = [...(out[uid] || []), ...components];
  };

  const dayKeyFromPayload =
    normalizeXpDayKey(payload.xpDayKey) ||
    (typeof input.eventTimestampSeconds === "number"
      ? utcDayKeyFromUnixSeconds(input.eventTimestampSeconds)
      : null);

  if (input.kind === KIND_REGION_FOUND) {
    const participantId = payload[PK.participantId] || (input.actorId ?? "");
    if (!participantId) return {};
    const gameInstanceId = payload[PK.gameInstanceId];
    const gameDoc = gameInstanceId
      ? input.gameDocs.find((d) => d.id === gameInstanceId)
      : undefined;
    const mode = gameDoc
      ? parseCommonConfigGameMode(gameDoc.data().commonConfigDataBase64 as string | undefined)
      : "collaborative";
    const components: ProgressionComponentGrant[] = [];
    appendFindBonuses({
      uid: participantId,
      sessionId: input.sessionId,
      payload,
      includeFirstFinder: mode === "competitive",
      dayKey: dayKeyFromPayload,
      components,
    });
    push(participantId, components);
    return out;
  }

  if (input.kind === KIND_DISCOVERY_REJECTED) {
    if (!rejectionPaysFind(payload)) {
      return {};
    }
    const participantId = payload[PK.participantId] || (input.actorId ?? "");
    if (!participantId) return {};
    const components: ProgressionComponentGrant[] = [];
    appendFindBonuses({
      uid: participantId,
      sessionId: input.sessionId,
      payload,
      includeFirstFinder: false,
      dayKey: dayKeyFromPayload,
      components,
    });
    push(participantId, components);
    return out;
  }

  if (input.kind === KIND_GAME_COMPLETED) {
    const gameInstanceId = payload[PK.gameInstanceId];
    if (!gameInstanceId) return {};
    for (const uid of input.memberUserIds) {
      push(uid, [
        {
          scopeKey: gameFullClearScopeKey(uid, gameInstanceId),
          amount: XP_AMOUNTS.gameFullClearBonusXp,
          reason: XP_GRANT_REASON.GAME_FULL_CLEAR,
        },
      ]);
    }
    return out;
  }

  if (input.kind === KIND_GAME_ENDED) {
    const gameInstanceId = payload[PK.gameInstanceId];
    if (!gameInstanceId) return {};

    const gameDoc = input.gameDocs.find((d) => d.id === gameInstanceId);
    if (!gameDoc) return {};

    // Achievement facts, like placements, come from the first committed end only (pc12).
    const isLaterEnd = isLaterGameEndOfItsGame(input.eventId, input.activityEventDocs);
    const factsByUser = isLaterEnd
      ? {}
      : gameEndFactsByUser(gameDoc, input.memberUserIds, input.activityEventDocs);

    for (const uid of input.memberUserIds) {
      push(uid, [
        {
          scopeKey: gameEndedScopeKey(uid, gameInstanceId),
          amount: XP_AMOUNTS.gameEndedBonusXp,
          reason: XP_GRANT_REASON.GAME_ENDED,
          facts: factsByUser[uid],
          factsOncePerEvent: true,
        },
      ]);
    }

    // pc12: a LATER end of the same game (another `game_ended` of this game was committed first)
    // keeps only the +50 above, which its scope key pays once per user and game, so a member
    // already paid gets nothing and a member the first end did not pay gets it, as before. It
    // plans no placement, no win and no "Trip victory": only the first committed end decides
    // those. Its event id is still recorded for every planned member, which retires the phones'
    // pending XP for it.
    if (isLaterEnd) {
      return out;
    }

    const data = gameDoc.data();
    const mode = parseCommonConfigGameMode(data.commonConfigDataBase64 as string | undefined);
    if (mode !== "competitive") {
      return out;
    }
    // L32 (pc10): when this end was COMMITTED after the trip end (an upload retried out of
    // order), the trip end did not count it, and this end alone decides "Trip victory", with the
    // same scope key the trip end uses. A game end committed before the trip end never plans it
    // here: the trip end does, so one event decides, never two with different reads. That holds
    // while the trip has ONE `trip_ended`: a second one (accepted from any member, no
    // already-ended check) counts every qualifying game end committed before it and can decide
    // again. Not changed here; on the later list.
    if (
      gameEndHadTwoOrMoreMembers(payload) &&
      isLateGameEndThatDecidesTripVictory(
        input.activityEventDocs.find((d) => d.id === input.eventId),
        input.gameDocs,
        input.activityEventDocs
      )
    ) {
      appendTripVictory(input, push);
    }
    // L32: a player alone keeps "game ended" (above) and their find XP; no placement, no win.
    if (!hasCompetitiveOpponentAtEnd(input.memberUserIds)) {
      return out;
    }

    const allDiscoveries = replayAllDiscoveries(input.activityEventDocs);
    // FR-28h: placement is an OUTCOME — late replays are excluded from BOTH the discovery
    // set and the credits built from it. Filtering only the discoveries would leave
    // `weightedScore` (which comes entirely from credits) still moving.
    const gameDisco = outcomeEligibleDiscoveries(
      allDiscoveries.filter((d) => d.gameInstanceId === gameInstanceId)
    );
    if (gameDisco.length === 0) {
      // No frozen result to award: everyone would tie at zero and all take first place.
      return out;
    }
    const merged = gameStandings(gameDoc, gameDisco, input.memberUserIds);

    const placeAmounts: Record<1 | 2 | 3, { amount: number; reason: XpGrantReason }> = {
      1: {
        amount: XP_AMOUNTS.competitiveFirstPlaceFinishBonusXp,
        reason: XP_GRANT_REASON.COMPETITIVE_FIRST_PLACE,
      },
      2: {
        amount: XP_AMOUNTS.competitiveSecondPlaceFinishBonusXp,
        reason: XP_GRANT_REASON.COMPETITIVE_SECOND_PLACE,
      },
      3: {
        amount: XP_AMOUNTS.competitiveThirdPlaceFinishBonusXp,
        reason: XP_GRANT_REASON.COMPETITIVE_THIRD_PLACE,
      },
    };

    for (const place of [1, 2, 3] as const) {
      const ids = participantsAtRank(merged, place);
      for (const uid of ids) {
        push(uid, [
          {
            scopeKey: competitivePlaceScopeKey(uid, gameInstanceId, place),
            amount: placeAmounts[place].amount,
            reason: placeAmounts[place].reason,
            competitiveFirstPlaceFinishes: place === 1 ? 1 : 0,
            awardEverCompetitiveFirstPlace: place === 1,
          },
        ]);
      }
    }
    return out;
  }

  if (input.kind === KIND_TRIP_ENDED) {
    const sessionId = input.sessionId;
    const factsByUser = tripEndFactsByUser(input);
    for (const uid of input.memberUserIds) {
      push(uid, [
        {
          scopeKey: tripEndedScopeKey(uid, sessionId),
          amount: XP_AMOUNTS.tripEndedBonusXp,
          reason: XP_GRANT_REASON.TRIP_ENDED,
          facts: factsByUser[uid],
        },
      ]);
    }

    const allDiscoveries = replayAllDiscoveries(input.activityEventDocs);
    const finders = new Set(allDiscoveries.map((d) => d.participantId));
    for (const uid of input.memberUserIds) {
      if (!finders.has(uid)) continue;
      push(uid, [
        {
          scopeKey: tripParticipationScopeKey(uid, sessionId),
          amount: XP_AMOUNTS.tripParticipationBonusXp,
          reason: XP_GRANT_REASON.TRIP_PARTICIPATION,
        },
      ]);
    }

    // L32 (pc10, owner 2026-12-11): "Trip victory" needs a Competitive game that had two or
    // more trip members at its own end; the members when the trip ends no longer decide it.
    // Only game ends committed before this trip end count (a later one decides by itself).
    if (
      tripHasCompetitiveGameWithTwoMembersAtItsEnd(
        input.gameDocs,
        input.activityEventDocs,
        input.activityEventDocs.find((d) => d.id === input.eventId)
      )
    ) {
      appendTripVictory(input, push);
    }
    return out;
  }

  return {};
}

/**
 * Per-user Firestore field increments for one new activity event (caller enforces idempotency per user doc).
 * Totals assume all planned components apply (tests); production trigger filters scopes.
 */
export function previewProgressionDeltasForActivityEvent(input: {
  kind: string;
  actorId: string | null | undefined;
  payload: Record<string, unknown> | null | undefined;
  memberUserIds: string[];
  gameDocs: admin.firestore.QueryDocumentSnapshot[];
  activityEventDocs: admin.firestore.QueryDocumentSnapshot[];
  sessionId?: string;
  eventTimestampSeconds?: number;
  eventId?: string;
}): Record<string, ProgressionUserDelta> {
  const componentsByUser = previewProgressionComponentsForActivityEvent({
    ...input,
    sessionId: input.sessionId ?? "session",
  });
  const out: Record<string, ProgressionUserDelta> = {};
  for (const [uid, components] of Object.entries(componentsByUser)) {
    out[uid] = sumComponents(components);
  }
  return out;
}
