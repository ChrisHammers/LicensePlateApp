/**
 * Shared by the emulator suites of SRS L140: a trip, finds, and the REAL progression trigger
 * (`CloudFunction.run` is the raw handler in firebase-functions v1) against the Firestore emulator.
 */
import * as admin from "firebase-admin";
import { KIND_DISCOVERY_REJECTED, KIND_REGION_FOUND, PK } from "../src/gameplayEventResolver";
import { REJECTION_SERVER_LATE_COMPETITIVE } from "../src/gameplayEventResolver";
import { onActivityEventUpdateUserProgression } from "../src/progressionOnActivityEvent";
import { THINNED_FIELD, isFindMark } from "../src/progressRecordThinning";

export const DAY_MS = 24 * 60 * 60 * 1000;

export const db = () => admin.firestore();

let counter = 0;
/** Every test gets its own ids, so the suites never see each other's documents. */
export function unique(prefix: string): string {
  counter += 1;
  return `${prefix}-${Date.now().toString(36)}-${counter}`;
}

export async function seedTrip(input: {
  sessionId: string;
  gameId: string;
  members: string[];
  gameMode?: "competitive" | "collaborative";
}): Promise<void> {
  const session = db().collection("trip_sessions").doc(input.sessionId);
  await session.set({ createdBy: input.members[0] });
  for (const uid of input.members) {
    await session.collection("members").doc(uid).set({ userId: uid });
  }
  await session
    .collection("games")
    .doc(input.gameId)
    .set({
      commonConfigDataBase64: Buffer.from(
        JSON.stringify({ gameMode: input.gameMode ?? "collaborative" }),
        "utf8"
      ).toString("base64"),
      teamsDataBase64: null,
    });
}

export type FindInput = {
  sessionId: string;
  gameId: string;
  uid: string;
  regionId: string;
  eventId?: string;
  inputMethod?: string;
  /** The device's day; one fixed day by default so "first find of the day" is paid once. */
  dayKey?: string;
  /** Writes a paying rejection (a late Competitive find) instead of an accepted find. */
  asLateCompetitiveRejection?: boolean;
};

/** Writes the event document and runs the trigger for it, as its `onCreate` would. Returns the event id. */
export async function find(input: FindInput): Promise<string> {
  const eventId = input.eventId ?? unique("ev");
  const ref = db()
    .collection("trip_sessions")
    .doc(input.sessionId)
    .collection("activity_events")
    .doc(eventId);
  const payload: Record<string, string> = {
    [PK.gameInstanceId]: input.gameId,
    [PK.regionId]: input.regionId,
    [PK.participantId]: input.uid,
    [PK.inputMethod]: input.inputMethod ?? "list",
    [PK.xpDayKey]: input.dayKey ?? "2026-06-01",
  };
  if (input.asLateCompetitiveRejection) payload[PK.rejectionReason] = REJECTION_SERVER_LATE_COMPETITIVE;
  await ref.set({
    kind: input.asLateCompetitiveRejection ? KIND_DISCOVERY_REJECTED : KIND_REGION_FOUND,
    actorId: input.uid,
    timestamp: admin.firestore.Timestamp.now(),
    payload,
  });
  await fire(input.sessionId, eventId);
  return eventId;
}

/** Runs the trigger for an event document that is already stored. */
export async function fire(sessionId: string, eventId: string): Promise<void> {
  const snap = await db()
    .collection("trip_sessions")
    .doc(sessionId)
    .collection("activity_events")
    .doc(eventId)
    .get();
  await (
    onActivityEventUpdateUserProgression as unknown as {
      run: (snap: unknown, context: unknown) => Promise<void>;
    }
  ).run(snap, { params: { sessionId, eventId } });
}

export async function record(uid: string): Promise<Record<string, any>> {
  return (await db().collection("user_progression").doc(uid).get()).data() ?? {};
}

export function scopeKeys(data: Record<string, any>): string[] {
  return Object.keys(data.appliedProgressionScopes ?? {}).sort();
}

export function findMarks(data: Record<string, any>): string[] {
  return scopeKeys(data).filter(isFindMark);
}

export function isThinned(data: Record<string, any>): boolean {
  return data[THINNED_FIELD] != null;
}

export async function grants(uid: string): Promise<Record<string, any>[]> {
  const snap = await db().collection("user_progression").doc(uid).collection("xp_grants").get();
  return snap.docs.map((d) => d.data());
}

/**
 * Moves the time of every per-find mark on the record back, as if `days` had passed. The record's
 * own last write goes back an hour as well: a clean-up starts only on a record that was quiet for
 * 30 seconds (`quietSeconds`).
 */
export async function ageFindMarks(uid: string, days: number): Promise<void> {
  const ref = db().collection("user_progression").doc(uid);
  const data = (await ref.get()).data() ?? {};
  const scopes: Record<string, unknown> = { ...(data.appliedProgressionScopes ?? {}) };
  for (const [key, value] of Object.entries(scopes)) {
    if (!isFindMark(key)) continue;
    const ms = (value as admin.firestore.Timestamp).toMillis() - days * DAY_MS;
    scopes[key] = admin.firestore.Timestamp.fromMillis(ms);
  }
  // `update` replaces the whole map: every key is written back, none is lost.
  await ref.update({ appliedProgressionScopes: scopes, lastUpdatedAt: anHourAgo() });
}

function anHourAgo(): admin.firestore.Timestamp {
  return admin.firestore.Timestamp.fromMillis(Date.now() - 60 * 60 * 1000);
}

/** As if the player had paused: the next find may start a clean-up. */
export async function pause(uid: string): Promise<void> {
  await db().collection("user_progression").doc(uid).update({ lastUpdatedAt: anHourAgo() });
}

export function baseMark(uid: string, sessionId: string, gameId: string, regionId: string): string {
  return `xp_scope|v1|${uid}|${sessionId}|${gameId}|${regionId}|base_region_discovery`;
}

export function firstFinderMark(uid: string, sessionId: string, gameId: string, regionId: string): string {
  return `xp_scope|v1|${uid}|${sessionId}|${gameId}|${regionId}|competitive_first_finder`;
}

/**
 * Writes per-find marks and their payment documents straight into the database, the way the
 * trigger leaves them, for the suites that need hundreds of old marks. `ageDays(n)` is the age
 * of mark `n`.
 */
export async function seedPaidFinds(input: {
  uid: string;
  sessionId: string;
  gameId: string;
  count: number;
  ageDays: (n: number) => number;
  startTotalXp?: number;
}): Promise<string[]> {
  const now = Date.now();
  const ref = db().collection("user_progression").doc(input.uid);
  const scopes: Record<string, admin.firestore.Timestamp> = {};
  const events: Record<string, admin.firestore.Timestamp> = {};
  const keys: string[] = [];
  let batch = db().batch();
  let inBatch = 0;
  for (let n = 0; n < input.count; n++) {
    const key = baseMark(input.uid, input.sessionId, input.gameId, `us-r${n}`);
    // One millisecond apart, so "oldest first" has one answer.
    const at = admin.firestore.Timestamp.fromMillis(now - input.ageDays(n) * DAY_MS + n);
    const eventId = `seed-${input.sessionId}-${n}`;
    scopes[key] = at;
    events[eventId] = at;
    keys.push(key);
    batch.set(ref.collection("xp_grants").doc(`activity|${eventId}|${input.uid}|${key}`), {
      schemaVersion: 1,
      grantId: `activity|${eventId}|${input.uid}|${key}`,
      amount: 10,
      reason: "region_found_base_discovery",
      sourceType: "activity_event",
      sourceId: eventId,
      idempotencyKey: key,
      sessionId: input.sessionId,
      grantedAt: at,
    });
    inBatch += 1;
    if (inBatch === 400) {
      await batch.commit();
      batch = db().batch();
      inBatch = 0;
    }
  }
  if (inBatch > 0) await batch.commit();
  await ref.set(
    {
      schemaVersion: 1,
      totalXp: (input.startTotalXp ?? 0) + input.count * 10,
      acceptedRegionFindCount: input.count,
      lastUpdatedAt: anHourAgo(),
      appliedProgressionEvents: events,
      appliedProgressionScopes: scopes,
    },
    { merge: true }
  );
  return keys;
}

/**
 * Old marks leave in groups of at least 25 (`thinWhenDue`). The suites that look at one or two
 * marks give the player this "ballast" first: 26 paid finds of 90 days ago in a trip of their
 * own, so that a clean-up is due. It must be seeded BEFORE the player's own finds (it sets the
 * total and the count). 26 plates in one trip: below every milestone the suites test.
 */
export const BALLAST_COUNT = 26;
export const BALLAST_XP = BALLAST_COUNT * 10;

export async function seedBallast(uid: string): Promise<string[]> {
  const sessionId = unique("ballast-trip");
  const gameId = unique("ballast-game");
  await seedTrip({ sessionId, gameId, members: [uid] });
  return seedPaidFinds({ uid, sessionId, gameId, count: BALLAST_COUNT, ageDays: () => 90 });
}

export function thinningOn(): void {
  process.env.FIND_MARK_THINNING = "on";
}

export function thinningOff(): void {
  delete process.env.FIND_MARK_THINNING;
}
