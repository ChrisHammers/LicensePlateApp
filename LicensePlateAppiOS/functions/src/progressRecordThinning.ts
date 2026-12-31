/**
 * SRS L140, stage 1 (owner 2026-12-30): `user_progression/{uid}` must stay under Firestore's
 * limit of 1 MiB for one document.
 *
 * The record keeps one mark per paid award in `appliedProgressionScopes`. Most of its size is the
 * marks that exist once per FIND (`xp_scope|v1|<uid>|<trip>|<game>|<region>|base_region_discovery`
 * and `…|competitive_first_finder`), about 160 bytes per find. Every one of them is also inside its
 * payment document (`user_progression/{uid}/xp_grants/*`, field `idempotencyKey`), written in the
 * same transaction as the mark.
 *
 * So old per-find marks fall off the record, and whoever needs one asks the payment documents:
 *
 * - `thinFindMarksIfDue`: which marks leave. Its own small step AFTER a payment, so it can never
 *   delay or fail one. A mark leaves only after its payment document was read.
 * - `askPaymentDocuments` (before the transaction) + `scopesWithPaidMarks` (inside it): the "paid
 *   once only" check for a mark that is not on a thinned record. Without it a find sent again
 *   under a new event id would be paid a second time.
 * - `loadPaidFindMarks`: all per-find marks of a player, for the milestones that count them.
 *
 * NO payment document is ever read inside a paying transaction. A query there holds the
 * transaction open on the player's one record, and many finds at the same moment then time out
 * sooner (measured on the emulator, 2026-12-30). The answers are safe to take from outside: a
 * payment document is never changed or deleted, and a payment that is being made at this very
 * moment writes its mark on the record, which the transaction does read.
 *
 * Nothing else is thinned: not the event marks (`appliedProgressionEvents`; the phone stops
 * counting a find by them) and not the marks that exist once per day, game, trip, state or
 * milestone. The phone completes its own list the same way (`PaidFindMarks.swift`).
 */

import * as admin from "firebase-admin";
import * as functions from "firebase-functions/v1";
import { xpGrantCollectionRef } from "./xpGrantLedgerCore";

const DAY_MS = 24 * 60 * 60 * 1000;

export type FindMarkThinningRule = {
  /** A per-find mark older than this may leave the record. */
  keepDays: number;
  /** More per-find marks than this start a clean-up, whatever their age above the floor. */
  keepAtMost: number;
  /** A mark younger than this never leaves. */
  neverYoungerThanDays: number;
  /** One clean-up removes at most this many, so a large record is thinned over several finds. */
  removeAtMostPerWrite: number;
  /**
   * One clean-up looks at no more than this many marks. A mark without a payment document stays
   * (it cannot happen by construction); it must not use up the room of the others.
   */
  examineAtMostPerWrite: number;
  /**
   * A longer mark never leaves: the id of its payment document is cut at 700 characters
   * (`activityEventComponentXpGrantId`), so two very long marks could share one document.
   */
  longestRemovableMark: number;
  /**
   * Old marks leave in groups: a clean-up for age starts only when at least this many are due.
   * Otherwise a player who plays at the hour they played a month ago would start one at every
   * find. A handful of old marks that never reach the group simply stay (a few kilobytes).
   */
  thinWhenDue: number;
  /** A clean-up for the cap goes this far below it, so the next one is that many finds away. */
  capSlack: number;
  /**
   * A clean-up starts only when the record was last written at least this long ago. Many finds
   * at the same moment (a phone that uploads a whole trip) each run this code; without the pause
   * each of them would start its own clean-up on the one record, and the payments beside them
   * would time out sooner (measured on the emulator, 2026-12-30). The first find after a pause
   * does the clean-up; the others of the burst see a record that was just written and leave it.
   */
  quietSeconds: number;
  /**
   * With more per-find marks than this the pause is not waited for: a player whose finds only
   * ever arrive in bursts (played offline, uploaded at once) would otherwise never be cleaned
   * up. To keep such a burst from starting a clean-up at every find, only about one find in
   * `forcedOneIn` does (`isForcedCleanUpTurn`).
   */
  forceAboveMarks: number;
  forcedOneIn: number;
};

/** The owner's numbers (2026-12-30): 30 days, at most 1,000, never under 7 days. */
export const FIND_MARK_THINNING: FindMarkThinningRule = {
  keepDays: 30,
  keepAtMost: 1000,
  neverYoungerThanDays: 7,
  removeAtMostPerWrite: 200,
  examineAtMostPerWrite: 600,
  longestRemovableMark: 300,
  thinWhenDue: 25,
  capSlack: 100,
  quietSeconds: 30,
  forceAboveMarks: 2000,
  forcedOneIn: 8,
};

/**
 * On the record once a per-find mark has left it: the time of the newest mark taken off so far.
 * Server and phone read only whether it is there ("ask the payment documents too").
 */
export const THINNED_FIELD = "fastMarksPrunedBefore";

/** A warning goes to the log when a record passes this size, and again every step above it. */
export const RECORD_SIZE_WARNING_BYTES = 500 * 1024;
export const RECORD_SIZE_WARNING_STEP_BYTES = 50 * 1024;

/**
 * The switch (functions env `FIND_MARK_THINNING=on`). Unset, empty or anything else is OFF: no
 * mark leaves a record. The checks that read the payment documents do not depend on it; they
 * follow `THINNED_FIELD`, so a record thinned earlier stays correct after a switch-off.
 */
export function findMarkThinningIsOn(): boolean {
  return (process.env.FIND_MARK_THINNING ?? "").trim().toLowerCase() === "on";
}

const FIND_MARK_KINDS = new Set(["base_region_discovery", "competitive_first_finder"]);

/** `xp_scope|v1|<uid>|<sessionId>|<gameId>|<regionId>|<kind>`, the shape `findScopes` reads. */
export function isFindMark(key: string): boolean {
  const parts = key.split("|");
  return (
    parts.length === 7 && parts[0] === "xp_scope" && parts[1] === "v1" && FIND_MARK_KINDS.has(parts[6])
  );
}

export function recordIsThinned(docData: Readonly<Record<string, unknown>> | undefined): boolean {
  return docData?.[THINNED_FIELD] != null;
}

function markMillis(value: unknown): number | null {
  const toMillis = (value as { toMillis?: unknown } | null | undefined)?.toMillis;
  if (typeof toMillis !== "function") return null;
  const ms = (toMillis as () => number).call(value);
  return Number.isFinite(ms) ? ms : null;
}

/**
 * Every per-find mark that may leave the record now, oldest first; empty when no clean-up is
 * due. Pure. A mark without a readable time, a mark that is too long and a mark younger than the
 * floor never leave. How many of them one clean-up takes is `thinFindMarksIfDue`'s part.
 *
 * A clean-up is due when at least `thinWhenDue` marks are older than `keepDays`, or when the
 * record holds more than `keepAtMost` per-find marks. The second kind goes `capSlack` below the
 * cap. Either kind takes every mark that is older than `keepDays` with it.
 */
export function findMarksToThin(
  scopes: Readonly<Record<string, unknown>>,
  nowMs: number,
  rule: FindMarkThinningRule = FIND_MARK_THINNING
): { key: string; atMs: number }[] {
  let findMarkCount = 0;
  const removable: { key: string; atMs: number }[] = [];
  for (const [key, value] of Object.entries(scopes)) {
    if (!isFindMark(key)) continue;
    findMarkCount += 1;
    const atMs = markMillis(value);
    if (atMs === null || key.length > rule.longestRemovableMark) continue;
    removable.push({ key, atMs });
  }
  removable.sort((a, b) => a.atMs - b.atMs || (a.key < b.key ? -1 : a.key > b.key ? 1 : 0));

  const ageCutoff = nowMs - rule.keepDays * DAY_MS;
  const floorCutoff = nowMs - rule.neverYoungerThanDays * DAY_MS;
  let dueByAge = 0;
  while (dueByAge < removable.length && removable[dueByAge].atMs < ageCutoff) dueByAge += 1;
  const overTheCap = findMarkCount - rule.keepAtMost;
  if (overTheCap <= 0 && dueByAge < rule.thinWhenDue) return [];

  const take = Math.max(dueByAge, overTheCap > 0 ? overTheCap + rule.capSlack : 0);
  const out: { key: string; atMs: number }[] = [];
  for (let i = 0; i < removable.length && i < take; i++) {
    if (removable[i].atMs >= floorCutoff) break;
    out.push(removable[i]);
  }
  return out;
}

/** About one event in `forcedOneIn`, the same answer for the same event at every delivery. */
export function isForcedCleanUpTurn(eventId: string, rule: FindMarkThinningRule = FIND_MARK_THINNING): boolean {
  let sum = 0;
  for (let i = 0; i < eventId.length; i++) sum += eventId.charCodeAt(i);
  return sum % rule.forcedOneIn === 0;
}

/** Firestore allows 30 values in one `in`. */
const IN_QUERY_SIZE = 30;

/**
 * Which of `keys` a payment document of the player carries. NOT inside a transaction (see the
 * header): a payment document, once written, is never changed or deleted.
 */
async function marksCarriedByPaymentDocuments(
  db: admin.firestore.Firestore,
  uid: string,
  keys: readonly string[]
): Promise<Set<string>> {
  const found = new Set<string>();
  if (keys.length === 0) return found;
  const grants = xpGrantCollectionRef(db, uid);
  const chunks: string[][] = [];
  for (let i = 0; i < keys.length; i += IN_QUERY_SIZE) chunks.push(keys.slice(i, i + IN_QUERY_SIZE));
  const snaps = await Promise.all(
    chunks.map((chunk) => grants.where("idempotencyKey", "in", chunk).select("idempotencyKey").get())
  );
  for (const snap of snaps) {
    for (const doc of snap.docs) {
      const key = doc.get("idempotencyKey");
      if (typeof key === "string") found.add(key);
    }
  }
  return found;
}

// MARK: paid once only

/** What the payment documents said about some marks, asked outside the transaction. */
export type PaidMarkAnswers = {
  asked: ReadonlySet<string>;
  /** The asked marks that a payment document carries. */
  paid: ReadonlySet<string>;
};

/**
 * Asks the payment documents for the per-find marks among `plannedKeys`, BEFORE the paying
 * transaction and outside it. One small query for a find (none for an event that plans no
 * per-find mark, such as a game end). It is asked for every player, thinned or not: whether the
 * record is thinned is only known inside the transaction, and finding it out there would mean a
 * second run of the transaction or a query inside it, and both make a burst of finds time out
 * sooner (measured on the emulator, 2026-12-30).
 *
 * Throws when the query fails. Right for a caller whose own caller tries again (the refused late
 * find: the phone sends it again); the trigger uses `askPaymentDocumentsOrNothing`.
 */
export async function askPaymentDocuments(
  db: admin.firestore.Firestore,
  uid: string,
  plannedKeys: readonly string[]
): Promise<PaidMarkAnswers> {
  const asked = [...new Set(plannedKeys.filter(isFindMark))];
  if (asked.length === 0) return { asked: new Set(), paid: new Set() };
  return { asked: new Set(asked), paid: await marksCarriedByPaymentDocuments(db, uid, asked) };
}

/**
 * `askPaymentDocuments` for the trigger, which nobody runs a second time: the question must
 * never cost a payment. Without an answer a record that was never thinned is paid exactly as
 * before; a thinned one stops in `scopesWithPaidMarks`, which is the right outcome there: it
 * must not be paid blind.
 */
export async function askPaymentDocumentsOrNothing(
  db: admin.firestore.Firestore,
  uid: string,
  plannedKeys: readonly string[]
): Promise<PaidMarkAnswers> {
  try {
    return await askPaymentDocuments(db, uid, plannedKeys);
  } catch (error) {
    functions.logger.warn("progress record: the payment documents could not be asked", {
      uid,
      error: String(error),
    });
    return { asked: new Set(), paid: new Set() };
  }
}

/**
 * Inside the paying transaction, after it has read the record: the marks to check an award
 * against.
 *
 * A record that was never thinned gets its own map back, whatever the answers: it is read
 * exactly as before. For a thinned one, a per-find mark that is not on it counts as there when a
 * payment document carries it. A per-find mark that was never asked about is a programming
 * error and stops the payment: better no payment (the phone keeps its row) than a second one.
 */
export function scopesWithPaidMarks(
  docData: Readonly<Record<string, unknown>>,
  recordScopes: Readonly<Record<string, unknown>>,
  plannedKeys: readonly string[],
  answers: PaidMarkAnswers
): Readonly<Record<string, unknown>> {
  if (!recordIsThinned(docData)) return recordScopes;
  const absent = [...new Set(plannedKeys)].filter((key) => recordScopes[key] == null && isFindMark(key));
  if (absent.some((key) => !answers.asked.has(key))) {
    throw new Error("progress record is thinned and a per-find mark was not asked from the payment documents");
  }
  const paid = absent.filter((key) => answers.paid.has(key));
  if (paid.length === 0) return recordScopes;
  const merged: Record<string, unknown> = { ...recordScopes };
  for (const key of paid) merged[key] = true;
  return merged;
}

// MARK: the clean-up

/**
 * Takes old per-find marks off the record when a clean-up is due. Call it AFTER the payment has
 * been committed, with the record as the payment read it. Returns how many marks left.
 *
 * - Decided from data already in hand: when nothing is due, or the record was written a moment
 *   ago (`quietSeconds`; see `forceAboveMarks` for the one exception), nothing is read or written.
 * - A mark leaves only if its payment document was read here, so the record's marks plus the
 *   payment documents are always the complete list.
 * - Its own short transaction on the record, and only when this payment was alone: if another
 *   event was paid for the player meanwhile (a burst of finds), it steps back. If it fails, the
 *   marks simply stay for the next time: the caller catches the error, the payment stands.
 * - Only the nested map is thinned. The reader's fallback for top-level
 *   `appliedProgressionScopes.<key>` fields of an old encoding is left alone.
 */
export async function thinFindMarksIfDue(
  db: admin.firestore.Firestore,
  uid: string,
  docDataSeen: Readonly<Record<string, unknown>>,
  eventId: string,
  nowMs: number = Date.now(),
  rule: FindMarkThinningRule = FIND_MARK_THINNING
): Promise<number> {
  if (!findMarkThinningIsOn()) return 0;
  const scopes = nestedScopes(docDataSeen);
  const lastWrittenMs = markMillis(docDataSeen.lastUpdatedAt);
  const quiet = lastWrittenMs === null || nowMs - lastWrittenMs >= rule.quietSeconds * 1000;
  if (!quiet) {
    if (!isForcedCleanUpTurn(eventId, rule)) return 0;
    let findMarkCount = 0;
    for (const key of Object.keys(scopes)) if (isFindMark(key)) findMarkCount += 1;
    if (findMarkCount <= rule.forceAboveMarks) return 0;
  }
  const candidates = findMarksToThin(scopes, nowMs, rule);
  if (candidates.length === 0) return 0;

  // Oldest first, until the clean-up is full. One round when every mark has its document (the
  // rule); a mark without one is passed over and the next candidates are asked instead.
  const leaving: { key: string; atMs: number }[] = [];
  let examined = 0;
  while (
    leaving.length < rule.removeAtMostPerWrite &&
    examined < candidates.length &&
    examined < rule.examineAtMostPerWrite
  ) {
    const room = Math.min(
      rule.removeAtMostPerWrite - leaving.length,
      rule.examineAtMostPerWrite - examined
    );
    const asked = candidates.slice(examined, examined + room);
    examined += asked.length;
    const carried = await marksCarriedByPaymentDocuments(
      db,
      uid,
      asked.map((c) => c.key)
    );
    for (const mark of asked) if (carried.has(mark.key)) leaving.push(mark);
  }
  if (leaving.length < examined) {
    // Cannot happen by construction (mark and payment document are one transaction). Kept and said.
    functions.logger.warn("progress record: per-find marks without a payment document are kept", {
      uid,
      kept: examined - leaving.length,
    });
  }
  if (leaving.length === 0) return 0;

  // Not alone? If another event was paid for this player since the payment read the record, a
  // burst is running, and a clean-up would only stand in its way: leave it to a quieter find.
  // Looked at first with a plain read (no lock on the record), then again where it counts.
  const ref = db.collection("user_progression").doc(uid);
  const eventsSeen = eventMarkCount(docDataSeen);
  if (eventMarkCount((await ref.get()).data() ?? {}) > eventsSeen + 1) return 0;

  const removed = await db.runTransaction(async (tx) => {
    const current = (await tx.get(ref)).data() ?? {};
    if (eventMarkCount(current) > eventsSeen + 1) return 0;
    const currentScopes = nestedScopes(current);
    const deletes: Record<string, admin.firestore.FieldValue> = {};
    let newestMs = markMillis(current[THINNED_FIELD]) ?? 0;
    let count = 0;
    for (const mark of leaving) {
      // Still the very mark that was checked: same key, same time.
      if (markMillis(currentScopes[mark.key]) !== mark.atMs) continue;
      deletes[mark.key] = admin.firestore.FieldValue.delete();
      newestMs = Math.max(newestMs, mark.atMs);
      count += 1;
    }
    // Never an empty map: in a merge write it would replace every mark.
    if (count === 0) return 0;
    tx.set(
      ref,
      {
        lastUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
        appliedProgressionScopes: deletes,
        [THINNED_FIELD]: admin.firestore.Timestamp.fromMillis(newestMs),
      },
      { merge: true }
    );
    return count;
  });
  return removed;
}

/** How many events the record has handled (its `appliedProgressionEvents`). */
function eventMarkCount(docData: Readonly<Record<string, unknown>>): number {
  const events = docData.appliedProgressionEvents;
  if (events === null || events === undefined || Array.isArray(events) || typeof events !== "object") return 0;
  return Object.keys(events).length;
}

function nestedScopes(docData: Readonly<Record<string, unknown>>): Record<string, unknown> {
  const nested = docData.appliedProgressionScopes;
  if (nested === null || nested === undefined || Array.isArray(nested) || typeof nested !== "object") {
    return {};
  }
  return nested as Record<string, unknown>;
}

/** `thinFindMarksIfDue` for a caller that has just paid: a failure is logged, never thrown. */
export async function thinFindMarksAfterPayment(
  db: admin.firestore.Firestore,
  uid: string,
  docDataSeen: Readonly<Record<string, unknown>> | undefined,
  eventId: string
): Promise<void> {
  if (!docDataSeen) return;
  try {
    await thinFindMarksIfDue(db, uid, docDataSeen, eventId);
  } catch (error) {
    functions.logger.warn(
      "progress record: clean-up of old per-find marks did not run (the next find tries again)",
      { uid, error: String(error) }
    );
  }
}

// MARK: the milestones

/**
 * Every per-find mark the player was ever paid for, from the payment documents. One read per
 * find of a lifetime: only for a milestone that counts finds and is not recorded yet.
 */
export async function loadPaidFindMarks(db: admin.firestore.Firestore, uid: string): Promise<string[]> {
  const prefix = `xp_scope|v1|${uid}|`;
  const snap = await xpGrantCollectionRef(db, uid)
    .where("idempotencyKey", ">=", prefix)
    // "}" is the character after "|": every key that starts with the prefix, and no other.
    .where("idempotencyKey", "<", `xp_scope|v1|${uid}}`)
    .select("idempotencyKey")
    .get();
  const out: string[] = [];
  for (const doc of snap.docs) {
    const key = doc.get("idempotencyKey");
    if (typeof key === "string" && isFindMark(key)) out.push(key);
  }
  return out;
}

// MARK: the size watch

/** Firestore's own size rule, near enough for a warning: names and strings in UTF-8 + 1, numbers and times 8. */
export function approximateFirestoreBytes(value: unknown): number {
  if (value === null || value === undefined) return 1;
  if (typeof value === "string") return Buffer.byteLength(value, "utf8") + 1;
  if (typeof value === "boolean") return 1;
  if (typeof value === "number") return 8;
  if (Array.isArray(value)) return value.reduce((sum: number, item) => sum + approximateFirestoreBytes(item), 0);
  if (typeof value === "object") {
    if (typeof (value as { toMillis?: unknown }).toMillis === "function") return 8;
    let sum = 0;
    for (const [name, inner] of Object.entries(value as Record<string, unknown>)) {
      sum += Buffer.byteLength(name, "utf8") + 1 + approximateFirestoreBytes(inner);
    }
    return sum;
  }
  return 8;
}

/** True when a write takes the record over the warning size, or over a further step above it. */
export function recordSizeCrossesWarningStep(bytesBefore: number, bytesAfter: number): boolean {
  if (bytesAfter < RECORD_SIZE_WARNING_BYTES) return false;
  if (bytesBefore < RECORD_SIZE_WARNING_BYTES) return true;
  return (
    Math.floor(bytesAfter / RECORD_SIZE_WARNING_STEP_BYTES) >
    Math.floor(bytesBefore / RECORD_SIZE_WARNING_STEP_BYTES)
  );
}

/**
 * The size watch (S4): says in the log when a record gets large, so the next step (the event
 * marks) is scoped before a player reaches the limit. Never throws.
 */
export function warnIfRecordIsLarge(
  uid: string,
  docData: Readonly<Record<string, unknown>>,
  addedKeys: readonly string[]
): void {
  try {
    const before = approximateFirestoreBytes(docData);
    const added = addedKeys.reduce((sum, key) => sum + Buffer.byteLength(key, "utf8") + 1 + 8, 0);
    if (recordSizeCrossesWarningStep(before, before + added)) {
      functions.logger.warn("progress record is large (limit 1 MiB): scope the next thinning step", {
        uid,
        approximateBytes: before + added,
        thinned: recordIsThinned(docData),
      });
    }
  } catch {
    // A watch must never fail a payment.
  }
}
