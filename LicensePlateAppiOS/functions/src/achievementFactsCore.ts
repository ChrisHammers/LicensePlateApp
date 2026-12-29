/**
 * `user_progression/{uid}.achievementFacts`: what an achievement needs that neither a counter nor
 * an `appliedProgressionScopes` key already says. Pure: no Firestore.
 *
 * A fact is never written on its own. It rides on an XP component (`ProgressionComponentGrant.facts`)
 * and lands in the same transaction as that component, so a replayed event cannot count it twice.
 * A fact never goes down when a find is later undone, like the XP it rides on.
 */

import { normalizeXpDayKey, normalizeXpLocalHour } from "./xpDayKey";

const FACT_COUNTERS = [
  "voiceFinds",
  "photoFinishes",
  "comebacks",
  "fullCarGames",
  "collabGames",
  "quickFiveGames",
  "longDayGames",
  "flawlessTrips",
  "familyTrips",
  "tripsAllCleared",
] as const;
export type AchievementFactCounter = (typeof FACT_COUNTERS)[number];

const FACT_MAXIMUMS = ["bestGameDayHaul", "gamesWonInTripBest"] as const;
export type AchievementFactMaximum = (typeof FACT_MAXIMUMS)[number];

/** `user_progression/{uid}.achievementFacts`, every field present. */
export type AchievementFacts = Record<AchievementFactCounter | AchievementFactMaximum, number> & {
  currentWinStreak: number;
  bestWinStreak: number;
  /** Phone-local hours "0".."23" with at least one find. */
  hoursSeen: Record<string, true>;
  /** Device day keys with at least one find in a night hour. */
  nightDays: Record<string, true>;
};

/** What one XP component adds to the facts of the user it pays. */
export type AchievementFactGrant = {
  /** Each named counter grows by 1. */
  counters?: AchievementFactCounter[];
  /** Kept only when higher than the stored value. */
  maximums?: Partial<Record<AchievementFactMaximum, number>>;
  hourSeen?: string;
  nightDay?: string;
  /** Result of a Competitive game with an opponent: a win extends the streak, a loss ends it. */
  competitiveResult?: "won" | "lost";
};

/** 22:00 to 03:59, phone time. */
const NIGHT_HOURS: ReadonlySet<string> = new Set(["22", "23", "0", "1", "2", "3"]);

export const QUICK_FIVE_FINDS = 5;
export const QUICK_FIVE_WINDOW_MS = 10 * 60 * 1000;
export const DAY_HAUL_WINDOW_MS = 24 * 60 * 60 * 1000;
export const LONG_DAY_GAP_MS = 12 * 60 * 60 * 1000;
export const PHOTO_FINISH_MIN_SCORE = 10;
export const PHOTO_FINISH_MAX_LEAD = 1;
export const COMEBACK_MIN_FINDS = 20;
export const FULL_CAR_MIN_MEMBERS = 3;
/** A solo game is collaborative too, and nobody was there to play with. */
export const COLLAB_MIN_MEMBERS = 2;
export const FLAWLESS_MIN_GAMES = 3;
export const FAMILY_TRIP_MIN_MEMBERS = 3;
export const ALL_CLEARED_MIN_GAMES = 2;

function asRecord(value: unknown): Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : {};
}

function countOf(value: unknown): number {
  return typeof value === "number" && Number.isFinite(value) ? Math.max(0, Math.floor(value)) : 0;
}

function markedKeys(
  value: unknown,
  normalize: (raw: string) => string | null
): Record<string, true> {
  const out: Record<string, true> = {};
  for (const [key, marked] of Object.entries(asRecord(value))) {
    if (marked === true && normalize(key) !== null) out[key] = true;
  }
  return out;
}

/** Absent or malformed fields read as zero / empty. */
export function parseAchievementFacts(raw: unknown): AchievementFacts {
  const data = asRecord(raw);
  const numbers = Object.fromEntries(
    [...FACT_COUNTERS, ...FACT_MAXIMUMS].map((name) => [name, countOf(data[name])])
  ) as Record<AchievementFactCounter | AchievementFactMaximum, number>;
  return {
    ...numbers,
    currentWinStreak: countOf(data.currentWinStreak),
    bestWinStreak: countOf(data.bestWinStreak),
    hoursSeen: markedKeys(data.hoursSeen, normalizeXpLocalHour),
    nightDays: markedKeys(data.nightDays, normalizeXpDayKey),
  };
}

/**
 * The `achievementFacts` value to merge into the progression document, or null for no change.
 *
 * Absolute values, so call it only inside the transaction that read `stored`. Holds only the
 * fields that change: an EMPTY map in a merge write would erase the stored map.
 */
export function achievementFactsUpdate(
  stored: unknown,
  grants: readonly AchievementFactGrant[]
): Record<string, unknown> | null {
  const facts = parseAchievementFacts(stored);
  const update: Record<string, unknown> = {};
  const hoursSeen: Record<string, true> = {};
  const nightDays: Record<string, true> = {};

  for (const grant of grants) {
    for (const name of grant.counters ?? []) {
      facts[name] += 1;
      update[name] = facts[name];
    }
    for (const name of FACT_MAXIMUMS) {
      const value = grant.maximums?.[name] ?? 0;
      if (value > facts[name]) {
        facts[name] = value;
        update[name] = value;
      }
    }
    if (grant.hourSeen !== undefined) hoursSeen[grant.hourSeen] = true;
    if (grant.nightDay !== undefined) nightDays[grant.nightDay] = true;
    if (grant.competitiveResult !== undefined) {
      facts.currentWinStreak = grant.competitiveResult === "won" ? facts.currentWinStreak + 1 : 0;
      facts.bestWinStreak = Math.max(facts.bestWinStreak, facts.currentWinStreak);
      update.currentWinStreak = facts.currentWinStreak;
      update.bestWinStreak = facts.bestWinStreak;
    }
  }

  if (Object.keys(hoursSeen).length > 0) update.hoursSeen = hoursSeen;
  if (Object.keys(nightDays).length > 0) update.nightDays = nightDays;
  return Object.keys(update).length > 0 ? update : null;
}

/** Undefined instead of an empty grant, so a component without facts stays as it was. */
function grantOrUndefined(grant: AchievementFactGrant): AchievementFactGrant | undefined {
  return Object.keys(grant).length > 0 ? grant : undefined;
}

/**
 * Facts of one paid find. The hour is the PHONE's (`xpLocalHour`) and the day is the PHONE's
 * (`xpDayKey`): absent or malformed gives no fact, never a guess from the server's clock.
 */
export function findFacts(payload: {
  inputMethod?: string;
  xpLocalHour?: string;
  xpDayKey?: string;
}): AchievementFactGrant | undefined {
  const grant: AchievementFactGrant = {};
  if (payload.inputMethod === "voice") grant.counters = ["voiceFinds"];
  const hour = normalizeXpLocalHour(payload.xpLocalHour);
  if (hour !== null) {
    grant.hourSeen = hour;
    const dayKey = normalizeXpDayKey(payload.xpDayKey);
    if (NIGHT_HOURS.has(hour) && dayKey !== null) grant.nightDay = dayKey;
  }
  return grantOrUndefined(grant);
}

/** One outcome-eligible find of a game: at most one per player and region (the earliest). */
export type GameFind = {
  participantId: string;
  regionId: string;
  atMs: number;
  /** The find's own well-formed `xpDayKey`, else null. */
  dayKey: string | null;
};

export type GameScore = { participantId: string; weightedScore: number };

/** Most finds in any window of `windowMs`, both ends included. `times` ascending. */
export function mostFindsWithin(times: readonly number[], windowMs: number): number {
  let best = 0;
  let start = 0;
  for (let end = 0; end < times.length; end++) {
    while (times[end] - times[start] > windowMs) start++;
    best = Math.max(best, end - start + 1);
  }
  return best;
}

function hasLongDay(finds: readonly GameFind[]): boolean {
  const firstOfDay = new Map<string, number>();
  for (const find of finds) {
    if (find.dayKey === null) continue;
    const first = firstOfDay.get(find.dayKey);
    if (first === undefined) firstOfDay.set(find.dayKey, find.atMs);
    else if (find.atMs - first >= LONG_DAY_GAP_MS) return true;
  }
  return false;
}

function isPhotoFinish(uid: string, scores: readonly GameScore[]): boolean {
  const own = scores.find((s) => s.participantId === uid)?.weightedScore ?? 0;
  if (own < PHOTO_FINISH_MIN_SCORE) return false;
  return scores.some(
    (s) => s.participantId !== uid && s.weightedScore >= own - PHOTO_FINISH_MAX_LEAD
  );
}

/** Behind the leader; with three or more members also nobody lower (a tie for last counts). */
function wasBehindAtHalf(uid: string, scores: readonly GameScore[], memberCount: number): boolean {
  const own = scores.find((s) => s.participantId === uid)?.weightedScore ?? 0;
  const all = scores.map((s) => s.weightedScore);
  if (own >= Math.max(...all)) return false;
  return memberCount < 3 || own <= Math.min(...all);
}

/**
 * Facts of one member at the FIRST committed end of a game.
 *
 * `winners` is empty when the game has no result: fewer than two members, not Competitive, or no
 * outcome-eligible find (the case in which no placement is paid either).
 */
export function gameEndFacts(input: {
  uid: string;
  isCompetitive: boolean;
  /** Members at the end of the game. */
  memberCount: number;
  /** Every player's finds, in discovery order. */
  finds: readonly GameFind[];
  winners: readonly string[];
  finalScores: readonly GameScore[];
  /** Scores after the first floor(n/2) finds; null below `COMEBACK_MIN_FINDS`. */
  halfScores: readonly GameScore[] | null;
}): AchievementFactGrant | undefined {
  const { uid } = input;
  const grant: AchievementFactGrant = {};
  const counters: AchievementFactCounter[] = [];

  if (!input.isCompetitive && input.memberCount >= COLLAB_MIN_MEMBERS) counters.push("collabGames");
  if (input.isCompetitive && input.memberCount >= FULL_CAR_MIN_MEMBERS) counters.push("fullCarGames");

  if (input.winners.length > 0) {
    const won = input.winners.includes(uid);
    grant.competitiveResult = won ? "won" : "lost";
    if (won && isPhotoFinish(uid, input.finalScores)) counters.push("photoFinishes");
    if (won && input.halfScores && wasBehindAtHalf(uid, input.halfScores, input.memberCount)) {
      counters.push("comebacks");
    }
  }

  const own = input.finds.filter((f) => f.participantId === uid);
  const times = own.map((f) => f.atMs);
  if (mostFindsWithin(times, QUICK_FIVE_WINDOW_MS) >= QUICK_FIVE_FINDS) {
    counters.push("quickFiveGames");
  }
  if (hasLongDay(own)) counters.push("longDayGames");
  const dayHaul = mostFindsWithin(times, DAY_HAUL_WINDOW_MS);
  if (dayHaul > 0) grant.maximums = { bestGameDayHaul: dayHaul };

  if (counters.length > 0) grant.counters = counters;
  return grantOrUndefined(grant);
}

/** Facts of one member at the trip end. */
export function tripEndFacts(input: {
  uid: string;
  /** Winners of each Competitive game that had two or more members at its own end. */
  winnersByCompetitiveGame: readonly (readonly string[])[];
  tripGameIds: readonly string[];
  /** Games whose full clear this member was paid for. */
  clearedGameIds: ReadonlySet<string>;
  memberUserIds: readonly string[];
  /** `users/{uid}.activeFamilyId` per member; a missing entry is no family. */
  familyIdByUserId: Readonly<Record<string, string>>;
}): AchievementFactGrant | undefined {
  const grant: AchievementFactGrant = {};
  const counters: AchievementFactCounter[] = [];

  const games = input.winnersByCompetitiveGame;
  const won = games.filter((winners) => winners.includes(input.uid)).length;
  if (won > 0) grant.maximums = { gamesWonInTripBest: won };
  if (games.length >= FLAWLESS_MIN_GAMES && won === games.length) counters.push("flawlessTrips");

  const familyId = input.familyIdByUserId[input.uid];
  if (familyId) {
    const relatives = new Set(
      input.memberUserIds.filter((id) => input.familyIdByUserId[id] === familyId)
    );
    if (relatives.size >= FAMILY_TRIP_MIN_MEMBERS) counters.push("familyTrips");
  }

  if (
    input.tripGameIds.length >= ALL_CLEARED_MIN_GAMES &&
    input.tripGameIds.every((id) => input.clearedGameIds.has(id))
  ) {
    counters.push("tripsAllCleared");
  }

  if (counters.length > 0) grant.counters = counters;
  return grantOrUndefined(grant);
}
