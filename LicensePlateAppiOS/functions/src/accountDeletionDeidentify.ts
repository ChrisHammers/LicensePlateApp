/**
 * Remove a deleted user's residue in trip data (COPPA G2 / FR-50).
 *
 * `deleteAccount` erases everything that is the user's alone. Trips need their own rule,
 * because a multiplayer trip's append-only `activity_events` belong to the trip, not to one
 * player:
 *
 * - A SOLO trip (the user created it and no member row, settings row, roster entry or event
 *   names anyone else) is the user's alone. Its games, events, side documents, settings and
 *   member rows are deleted, live or ended, and the session document is replaced by a bare
 *   marker that holds only the placeholder id (`isSoloSessionOf`, `deleteSoloSession`). The
 *   marker is what refuses a late upload from a phone that is still signed in: with no
 *   document there, `publishTripCanonicalState` would take it for a first publish and build
 *   the trip again under the real uid.
 * - A SHARED trip is de-identified: the shared docs are rewritten so nothing left behind
 *   names the uid, and the uid-keyed docs that carry no shared value are deleted. This keeps
 *   the Privacy Policy §9 promise ("retained de-identified") for the other players.
 *
 * Takes `uid` + `db` and nothing else, so `requestChildDataDeletion` can reuse it verbatim.
 *
 * ## Query strategy
 *
 * Trip subcollections are keyed by uid (`members/{uid}`), so for most of this module's life
 * membership itself was un-queryable and there was no single query that found every session the
 * user touched. §3.1.1 item 19 changed that: member docs now carry their own id as
 * `memberUserId` (`tripRosterWrites.ts`), indexed at collection-group scope. Discovery uses it
 * alongside the older signals rather than instead of them — the older ones still reach sessions
 * the user has already LEFT, where no member doc survives.
 *
 * 1. **Discover** the affected session ids with collection-group queries over the fields that
 *    *are* queryable — `members.memberUserId`, `activity_events.actorId`,
 *    `activity_events.payload.participantId` (covers events another member wrote *about* this
 *    user, e.g. an owner kick), and `participant_prefs.userId` — plus
 *    `trip_sessions.createdBy` / `.canonicalEndedBy` and the user's `trip_invites`. Every
 *    membership path writes at least one of these: joining writes a `participant_joined` event
 *    with `actorId = uid`, and trip creation stamps `createdBy`. The `members` query is what
 *    stops that invariant from being load-bearing: once the user can SEE a trip because their
 *    member doc names them, deletion and FR-61 review must be able to reach it by the same
 *    fact. (Collection-group scope needs explicit `fieldOverrides` — see firestore.indexes.json.)
 * 2. **Sweep** each discovered session directly by doc id (`members/{uid}` etc.), which needs no
 *    index at all: a solo trip is deleted, a shared one has its `activity_events` paged and the
 *    ones naming the uid rewritten.
 * 3. **Sweep** the flat collections by field equality (`invites`, `trip_invites`, `share_codes`,
 *    `plate_found_notify_buffers`, and `private.userId` for the per-doc client_metadata sidecars).
 *
 * ## Idempotency & resumability
 *
 * Every write is an unconditional delete or a full-field overwrite, and every predicate is
 * self-clearing: once an event's `actorId` is the tombstone the discovery query no longer
 * returns it, and the marker of a deleted solo trip carries no signal discovery reads. A
 * second run therefore writes nothing.
 *
 * For resumability the per-session order is deliberate: the discovery signals are cleared
 * *last*. In a solo trip the parent doc is replaced last, because its `createdBy` is the
 * signal that finds the trip again after a stop and is what still marks the trip as the
 * user's own; the delete never falls back to de-identifying, which would erase that
 * `createdBy`. In a shared trip the cheap uid-keyed docs (`members`, `participant_prefs`,
 * watermarks) go first and the `activity_events` rewrite goes last, so a crash at any point
 * leaves at least one event still carrying the uid — which re-discovers the session on the
 * next run. Flat-collection sweeps run after the per-session work for the same reason
 * (`trip_invites` is itself a discovery source).
 */

import * as admin from "firebase-admin";
import {
  deletedUserTombstoneIdFor,
  deidentifyEventFields,
  deidentifySessionFields,
  UID_PAYLOAD_KEYS,
} from "./accountDeletionDeidentifyCore";
import {
  endLiveTripSession,
  isLiveTripSessionData,
  TRIP_MEMBER_USER_ID_FIELD,
} from "./tripRosterWrites";

/** Stay under Firestore's 500-op batch cap (mirrors accountDeletion.ts). */
const DEIDENTIFY_BATCH_LIMIT = 450;

/** Page size for scanning one session's activity_events. */
const EVENT_PAGE_SIZE = 400;

type Firestore = admin.firestore.Firestore;
type DocumentReference = admin.firestore.DocumentReference;

type PendingWrite =
  | { kind: "delete"; ref: DocumentReference }
  | { kind: "update"; ref: DocumentReference; data: Record<string, unknown> }
  | { kind: "setMerge"; ref: DocumentReference; data: Record<string, unknown> }
  | { kind: "set"; ref: DocumentReference; data: Record<string, unknown> };

export interface DeidentifySummary {
  sessionCount: number;
  rewrittenEventCount: number;
  removedMemberCount: number;
  removedPrefsCount: number;
  removedWatermarkCount: number;
  removedClientMetadataCount: number;
  removedInviteCount: number;
  tombstonedShareCodeCount: number;
  removedNotifyBufferCount: number;
  endedOwnedSessionCount: number;
  deletedSoloSessionCount: number;
}

async function commitWrites(db: Firestore, writes: PendingWrite[]): Promise<void> {
  for (let start = 0; start < writes.length; start += DEIDENTIFY_BATCH_LIMIT) {
    const batch = db.batch();
    for (const write of writes.slice(start, start + DEIDENTIFY_BATCH_LIMIT)) {
      if (write.kind === "delete") {
        batch.delete(write.ref);
      } else if (write.kind === "setMerge") {
        batch.set(write.ref, write.data, { merge: true });
      } else if (write.kind === "set") {
        batch.set(write.ref, write.data);
      } else {
        batch.update(write.ref, write.data);
      }
    }
    await batch.commit();
  }
}

/** Session ids reachable from every queryable signal the user leaves behind.
 *  Exported for FR-61: the review inventory discovers a child's trips with the SAME
 *  queries the deletion sweep uses, so review coverage can never lag deletion's. */
export async function discoverAffectedSessionIds(
  db: Firestore,
  userId: string
): Promise<string[]> {
  const ids = new Set<string>();

  const [
    byMembership,
    byActor,
    byPayloadParticipant,
    byPrefs,
    byCreator,
    byEnder,
    invitesFrom,
    invitesTo,
  ] = await Promise.all([
      // REQUIRES the `members` / `memberUserId` COLLECTION_GROUP fieldOverride in
      // firestore.indexes.json. Without it this throws FAILED_PRECONDITION — and this
      // function is shared by deleteAccount, the FR-61 child inventory and the FR-69 child
      // roster sweep (incl. scheduled jobs), so DEPLOY INDEXES BEFORE FUNCTIONS and wait for
      // the index to report Enabled. Fail-loud is deliberate: never swallow that error here.
      db.collectionGroup("members").where(TRIP_MEMBER_USER_ID_FIELD, "==", userId).get(),
      db.collectionGroup("activity_events").where("actorId", "==", userId).get(),
      db.collectionGroup("activity_events").where("payload.participantId", "==", userId).get(),
      db.collectionGroup("participant_prefs").where("userId", "==", userId).get(),
      db.collection("trip_sessions").where("createdBy", "==", userId).get(),
      db.collection("trip_sessions").where("canonicalEndedBy", "==", userId).get(),
      db.collection("trip_invites").where("fromUserId", "==", userId).get(),
      db.collection("trip_invites").where("toUserId", "==", userId).get(),
    ]);

  // `members` is a collection group shared with `families/{familyId}/members` (the only other
  // one in the database). Family member docs carry no `memberUserId`, so the filter already
  // excludes them — the path guard makes that structural rather than incidental, so a stray
  // stamp on a family doc could never inject a familyId into a list of TRIP session ids.
  for (const doc of byMembership.docs) {
    const sessionDoc = doc.ref.parent.parent;
    if (sessionDoc && sessionDoc.parent.id === "trip_sessions") {
      ids.add(sessionDoc.id);
    }
  }
  for (const snap of [byActor, byPayloadParticipant, byPrefs]) {
    for (const doc of snap.docs) {
      const sessionId = doc.ref.parent.parent?.id;
      if (sessionId) ids.add(sessionId);
    }
  }
  for (const snap of [byCreator, byEnder]) {
    for (const doc of snap.docs) {
      ids.add(doc.id);
    }
  }
  for (const snap of [invitesFrom, invitesTo]) {
    for (const doc of snap.docs) {
      const sessionId = doc.data()?.tripSessionId;
      if (typeof sessionId === "string" && sessionId) ids.add(sessionId);
    }
  }

  return [...ids].sort();
}

/**
 * Rewrite every activity_event in one session that names the uid.
 * Paged by document id so a large trip never loads at once.
 */
async function deidentifySessionEvents(
  db: Firestore,
  sessionRef: DocumentReference,
  userId: string
): Promise<number> {
  const events = sessionRef.collection("activity_events");
  let cursor: string | null = null;
  let rewritten = 0;

  // eslint-disable-next-line no-constant-condition
  while (true) {
    let query = events
      .orderBy(admin.firestore.FieldPath.documentId())
      .limit(EVENT_PAGE_SIZE);
    if (cursor) {
      query = query.startAfter(cursor);
    }
    const snap = await query.get();
    if (snap.empty) break;

    const writes: PendingWrite[] = [];
    for (const doc of snap.docs) {
      const update = deidentifyEventFields(doc.data(), userId);
      if (update) {
        writes.push({ kind: "update", ref: doc.ref, data: { ...update } });
      }
    }
    await commitWrites(db, writes);
    rewritten += writes.length;

    if (snap.docs.length < EVENT_PAGE_SIZE) break;
    cursor = snap.docs[snap.docs.length - 1].id;
  }

  return rewritten;
}

/**
 * Delete the deleted user's per-game fairness watermarks.
 * Blind deletes by doc id — a delete on a missing doc is a no-op, so this needs no reads
 * beyond listing the session's games and is trivially idempotent.
 */
async function deleteSessionWatermarks(
  db: Firestore,
  sessionRef: DocumentReference,
  userId: string
): Promise<number> {
  const gameRefs = await sessionRef.collection("games").listDocuments();
  const writes: PendingWrite[] = gameRefs.map((gameRef) => ({
    kind: "delete" as const,
    ref: gameRef.collection("fairness_ack_watermarks").doc(userId),
  }));
  await commitWrites(db, writes);
  return writes.length;
}

/** A non-empty string that is neither the deleted uid nor its placeholder id. */
function namesAnotherPerson(value: unknown, self: readonly string[]): boolean {
  return typeof value === "string" && value.length > 0 && !self.includes(value);
}

/**
 * True when the trip is the deleted user's alone: they created it (`createdBy` is exactly the
 * uid), and no member row id, settings row id, `canonicalParticipants[].userId`, trip invite,
 * event `actorId` or uid payload value names anyone but the uid or its placeholder id. Only
 * a non-empty string counts as another person; a missing, null, empty or non-string value
 * never does. An invitee (named by the invite row, which outlives a cancelled trip's events,
 * or by the invite event), a placeholder id of an earlier deleted account, and a player who
 * joined and left all count, so those trips are shared. Reads only; stops at the first
 * other person.
 */
async function isSoloSessionOf(
  db: Firestore,
  sessionRef: DocumentReference,
  sessionData: Record<string, unknown>,
  userId: string,
  tombstoneId: string
): Promise<boolean> {
  if (sessionData.createdBy !== userId) return false;
  const self = [userId, tombstoneId];

  const [memberRefs, prefsRefs] = await Promise.all([
    sessionRef.collection("members").listDocuments(),
    sessionRef.collection("participant_prefs").listDocuments(),
  ]);
  if ([...memberRefs, ...prefsRefs].some((ref) => namesAnotherPerson(ref.id, self))) return false;

  const invites = await db.collection("trip_invites").where("tripSessionId", "==", sessionRef.id).get();
  for (const invite of invites.docs) {
    const data = invite.data() ?? {};
    if (namesAnotherPerson(data.fromUserId, self) || namesAnotherPerson(data.toUserId, self)) {
      return false;
    }
  }

  const participants = sessionData.canonicalParticipants;
  if (Array.isArray(participants)) {
    for (const participant of participants) {
      const participantId = participant && typeof participant === "object"
        ? (participant as { userId?: unknown }).userId
        : undefined;
      if (namesAnotherPerson(participantId, self)) return false;
    }
  }

  const events = sessionRef.collection("activity_events");
  let cursor: string | null = null;
  // eslint-disable-next-line no-constant-condition
  while (true) {
    let query = events
      .orderBy(admin.firestore.FieldPath.documentId())
      .limit(EVENT_PAGE_SIZE);
    if (cursor) {
      query = query.startAfter(cursor);
    }
    const snap = await query.get();
    for (const doc of snap.docs) {
      const data = doc.data() ?? {};
      if (namesAnotherPerson(data.actorId, self)) return false;
      const payload = data.payload;
      if (payload && typeof payload === "object" && !Array.isArray(payload)) {
        const values = payload as Record<string, unknown>;
        if (UID_PAYLOAD_KEYS.some((key) => namesAnotherPerson(values[key], self))) {
          return false;
        }
      }
    }
    if (snap.docs.length < EVENT_PAGE_SIZE) break;
    cursor = snap.docs[snap.docs.length - 1].id;
  }

  return true;
}

/**
 * Delete everything under a solo trip and replace its session document with a bare marker
 * (`createdBy` = the placeholder id). Safe to run again after a stop at any point: each
 * `private/client_metadata` side document is deleted in the same batch as its game or event,
 * and the session document is replaced last, so its `createdBy` finds the trip again until
 * nothing else is left. The member rows go before the watermark rows: the watermark callable
 * needs the member row, and while the deletion mark refuses the two upload callables
 * (`assertMayUploadTripState`) nothing writes that row again. The scheduled deletions set no
 * mark; their accounts are inactive or have no consent.
 */
async function deleteSoloSession(
  db: Firestore,
  sessionRef: DocumentReference,
  userId: string,
  tombstoneId: string
): Promise<void> {
  const gameRefs = await sessionRef.collection("games").listDocuments();
  await commitWrites(
    db,
    gameRefs.flatMap((gameRef) => [
      { kind: "delete" as const, ref: gameRef.collection("private").doc("client_metadata") },
      { kind: "delete" as const, ref: gameRef },
    ])
  );

  const events = sessionRef.collection("activity_events");
  // eslint-disable-next-line no-constant-condition
  while (true) {
    const snap = await events
      .orderBy(admin.firestore.FieldPath.documentId())
      .limit(EVENT_PAGE_SIZE)
      .get();
    if (snap.empty) break;
    await commitWrites(
      db,
      snap.docs.flatMap((doc) => [
        { kind: "delete" as const, ref: doc.ref.collection("private").doc("client_metadata") },
        { kind: "delete" as const, ref: doc.ref },
      ])
    );
  }

  const [prefsRefs, memberRefs] = await Promise.all([
    sessionRef.collection("participant_prefs").listDocuments(),
    sessionRef.collection("members").listDocuments(),
  ]);
  await commitWrites(
    db,
    [...prefsRefs, ...memberRefs].map((ref) => ({ kind: "delete" as const, ref }))
  );
  // A game whose own document is gone is still listed while a row sits under it.
  await deleteSessionWatermarks(db, sessionRef, userId);
  await commitWrites(db, [
    { kind: "set", ref: sessionRef, data: { createdBy: tombstoneId, tombstone: true } },
  ]);
}

/**
 * Delete `userId`'s solo trips (a bare marker stays) and de-identify all shared residue.
 * Safe to call repeatedly and safe to re-run after a partial failure.
 */
export async function deidentifyUserResidue(
  db: Firestore,
  userId: string
): Promise<DeidentifySummary> {
  const summary: DeidentifySummary = {
    sessionCount: 0,
    rewrittenEventCount: 0,
    removedMemberCount: 0,
    removedPrefsCount: 0,
    removedWatermarkCount: 0,
    removedClientMetadataCount: 0,
    removedInviteCount: 0,
    tombstonedShareCodeCount: 0,
    removedNotifyBufferCount: 0,
    endedOwnedSessionCount: 0,
    deletedSoloSessionCount: 0,
  };

  const tombstoneId = deletedUserTombstoneIdFor(userId);
  const sessionIds = await discoverAffectedSessionIds(db, userId);
  summary.sessionCount = sessionIds.length;

  for (const sessionId of sessionIds) {
    const sessionRef = db.collection("trip_sessions").doc(sessionId);

    // 0. A trip nobody else played is deleted, before anything below can end it or rewrite
    // its `createdBy`. A failed delete throws like every other step.
    const soloSnap = await sessionRef.get();
    if (
      soloSnap.exists &&
      (await isSoloSessionOf(db, sessionRef, soloSnap.data() ?? {}, userId, tombstoneId))
    ) {
      await deleteSoloSession(db, sessionRef, userId, tombstoneId);
      summary.deletedSoloSessionCount += 1;
      continue;
    }

    // 1. uid-keyed docs that carry no shared value — drop them outright.
    const memberRef = sessionRef.collection("members").doc(userId);
    const prefsRef = sessionRef.collection("participant_prefs").doc(userId);
    const [memberSnap, prefsSnap] = await Promise.all([memberRef.get(), prefsRef.get()]);
    const uidKeyedWrites: PendingWrite[] = [];
    if (memberSnap.exists) {
      uidKeyedWrites.push({ kind: "delete", ref: memberRef });
      // Preserve the roster's historical shape: participant hydration
      // (fetchTripBootstrapForMember) and canonicalParticipants rebuilds both
      // derive from `members`, so the deleted participant must survive as a
      // tombstone row or trips visibly lose a participant. The id is unique per
      // deleted user (hash-suffixed), so multiple deleted users keep distinct
      // rows on rosters and leaderboards. It never matches a real auth uid, so
      // it grants no access under isTripSessionMember.
      //
      // §3.1.1 item 19: this row deliberately does NOT carry `memberUserId`, which is why it
      // does not use `tripMemberDocFields`. Two reasons, either sufficient. (1) Discovery is a
      // "memberUserId == my uid" query, so an ABSENT field is already the correct behaviour for
      // a row that belongs to nobody — there is nothing to gain. (2) `deletedUserTombstoneIdFor`
      // is an UNSALTED sha256 prefix of the deleted uid; today that value exists only as a
      // document id readable by the trip's co-members, and writing it into a
      // collection-group-INDEXED field would make a deterministic function of a deleted user's
      // uid queryable database-wide. Never "simplify" this to reuse the helper with the
      // deleted user's uid — that would re-expose the very uid this function exists to erase.
      // `tripMemberUserIdStamp.test.ts` pins the absence.
      const memberData = memberSnap.data() ?? {};
      uidKeyedWrites.push({
        kind: "setMerge",
        ref: sessionRef.collection("members").doc(tombstoneId),
        data: {
          role: "member",
          joinedAt: memberData.joinedAt ?? admin.firestore.FieldValue.serverTimestamp(),
          ...(memberData.teamId ? { teamId: memberData.teamId } : {}),
          tombstone: true,
        },
      });
      summary.removedMemberCount += 1;
    }
    if (prefsSnap.exists) {
      uidKeyedWrites.push({ kind: "delete", ref: prefsRef });
      summary.removedPrefsCount += 1;
    }
    await commitWrites(db, uidKeyedWrites);

    summary.removedWatermarkCount += await deleteSessionWatermarks(db, sessionRef, userId);

    // 2. Parent doc: createdBy / canonicalEndedBy / the canonicalParticipants roster.
    const sessionSnap = await sessionRef.get();
    if (sessionSnap.exists) {
      const sessionData = sessionSnap.data() ?? {};

      // 2a. End any still-live trip the deleted user OWNS. Ending is owner-gated
      // client-side and one-active-trip blocks new trips, so an orphaned active
      // session would strand every survivor. The trip_ended event doc id is
      // deterministic, so re-runs are idempotent and the members-notify trigger
      // fires exactly once; survivors get the normal remote-end + recap flow.
      // The write set itself lives in `tripRosterWrites.ts` — FR-69's sweeps end
      // orphaned live trips for their own reason and must not fork a second copy.
      //
      // Game rulings (2026-12-13): the trip end also writes a `game_ended` for every game
      // still open, so those games pay +50, placements and "Trip victory" as if the Driver
      // had ended them. Order of operations, on purpose: they run INSIDE this trip end, so
      // AFTER the member row above became the placeholder row and AFTER the user's own XP
      // documents were deleted (`executeAccountDeletionForUser` deletes user_progression
      // before calling this function), and BEFORE the session and its events are
      // de-identified below and before `users/{uid}` and the sign-in are deleted. Not run
      // earlier: the XP trigger is asynchronous and reads the members when IT runs, so a
      // game end written while the real member row still existed could be processed after
      // the deletion and re-create `user_progression/{uid}` of the deleted account. Here the
      // trigger sees only the placeholder id, which counts and ranks but is never paid
      // (`payableMemberIds`, progressionCore.ts); `actorId` is the placeholder id too.
      if (
        String(sessionData.createdBy ?? "") === userId &&
        isLiveTripSessionData(sessionData)
      ) {
        await endLiveTripSession(db, {
          tripSessionId: sessionId,
          endedBy: tombstoneId,
          reason: "owner_account_deleted",
          eventId: `trip-ended-${tombstoneId}`,
        });
        summary.endedOwnedSessionCount += 1;
      }

      const update = deidentifySessionFields(sessionData, userId);
      if (update) {
        await commitWrites(db, [{ kind: "update", ref: sessionRef, data: update }]);
      }
    }

    // 3. Shared events last — they are the discovery signal that makes a re-run complete.
    summary.rewrittenEventCount += await deidentifySessionEvents(db, sessionRef, userId);
  }

  // Per-doc client_metadata sidecars ({userId, clientMetadata}) under games / activity_events.
  const clientMetadataSnap = await db
    .collectionGroup("private")
    .where("userId", "==", userId)
    .get();
  await commitWrites(
    db,
    clientMetadataSnap.docs.map((doc) => ({ kind: "delete" as const, ref: doc.ref }))
  );
  summary.removedClientMetadataCount = clientMetadataSnap.size;

  // Coalesced push buffers addressed to the deleted user.
  const buffersSnap = await db
    .collection("plate_found_notify_buffers")
    .where("recipientUid", "==", userId)
    .get();
  await commitWrites(
    db,
    buffersSnap.docs.map((doc) => ({ kind: "delete" as const, ref: doc.ref }))
  );
  summary.removedNotifyBufferCount = buffersSnap.size;

  // Share codes: tombstone the author and revoke, so redeeming can never mint a *new*
  // invite naming the deleted user (redeemShareCode copies createdBy into fromUserId).
  const shareCodesSnap = await db
    .collection("share_codes")
    .where("createdBy", "==", userId)
    .get();
  await commitWrites(
    db,
    shareCodesSnap.docs.map((doc) => ({
      kind: "update" as const,
      ref: doc.ref,
      data: { createdBy: deletedUserTombstoneIdFor(userId), isRevoked: true },
    }))
  );
  summary.tombstonedShareCodeCount = shareCodesSnap.size;

  // Invites last: trip_invites is a session-discovery source.
  const inviteRefs = new Map<string, DocumentReference>();
  for (const collectionId of ["invites", "trip_invites"]) {
    const [from, to] = await Promise.all([
      db.collection(collectionId).where("fromUserId", "==", userId).get(),
      db.collection(collectionId).where("toUserId", "==", userId).get(),
    ]);
    for (const doc of [...from.docs, ...to.docs]) {
      inviteRefs.set(doc.ref.path, doc.ref);
    }
  }
  await commitWrites(
    db,
    [...inviteRefs.values()].map((ref) => ({ kind: "delete" as const, ref }))
  );
  summary.removedInviteCount = inviteRefs.size;

  return summary;
}
