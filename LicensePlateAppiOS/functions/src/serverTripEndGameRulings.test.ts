/**
 * Server trip end rules the open games (owner 2026-12-13: "By normal, I mean the server closing
 * it should give points to the first place." ... "Make the fix").
 *
 * When the SERVER ends a live trip (`endLiveTripSession`: the FR-69 child rule, and account
 * deletion of the Driver) every game that has no `game_ended` event yet gets one,
 * `game-ended-<gameId>`, stamped with `membersAtGameEnd`, in the same batch as the trip end. The
 * XP trigger then pays it like a game end a phone sent (+50, placements, and the trip end can pay
 * "Trip victory", SRS L32 / pc10).
 */

import { describe, it, expect, beforeEach } from "vitest";
import type * as admin from "firebase-admin";
import { FakeFirestore } from "./testSupport/fakeFirestore";
import { endLiveTripSession, serverGameEndedEventId } from "./tripRosterWrites";
import { deidentifyUserResidue } from "./accountDeletionDeidentify";
import { deletedUserTombstoneIdFor } from "./accountDeletionDeidentifyCore";
import {
  CHILD_TRIP_LEAVE_REASON_FLAG_SET,
  sweepChildTripsAfterFlagSet,
} from "./childTripRosterInvariants";

function asFirestore(db: FakeFirestore): admin.firestore.Firestore {
  return db as unknown as admin.firestore.Firestore;
}

const TRIP = "trip-1";
const DRIVER = "driver-uid";
const RIDER = "rider-uid";
const END_ID = "trip-ended-test_reason-driver-uid";

function eventPath(tripId: string, eventId: string): string {
  return `trip_sessions/${tripId}/activity_events/${eventId}`;
}

function gameEndedPaths(db: FakeFirestore, tripId: string): string[] {
  return db.docPathsMatching(
    (path, data) =>
      path.startsWith(`trip_sessions/${tripId}/activity_events/`) && data.kind === "game_ended"
  );
}

function competitiveConfig(): string {
  return Buffer.from(JSON.stringify({ gameMode: "competitive" }), "utf8").toString("base64");
}

/** Every string leaf anywhere in a value. */
function stringLeaves(value: unknown, out: string[] = []): string[] {
  if (typeof value === "string") out.push(value);
  else if (Array.isArray(value)) value.forEach((v) => stringLeaves(v, out));
  else if (value && typeof value === "object") {
    Object.values(value).forEach((v) => stringLeaves(v, out));
  }
  return out;
}

describe("endLiveTripSession writes a game_ended for every game without one", () => {
  let db: FakeFirestore;

  beforeEach(() => {
    db = new FakeFirestore();
    db.seed(`trip_sessions/${TRIP}`, { createdBy: DRIVER, canonicalStatus: "active" });
    db.seed(`trip_sessions/${TRIP}/members/${DRIVER}`, { role: "owner" });
    db.seed(`trip_sessions/${TRIP}/members/${RIDER}`, { role: "member" });
    // Two open games and one already ended by a phone (its game_ended is in the log).
    db.seed(`trip_sessions/${TRIP}/games/gA`, { commonConfigDataBase64: competitiveConfig() });
    db.seed(`trip_sessions/${TRIP}/games/gB`, { definitionId: "license_plate" });
    db.seed(`trip_sessions/${TRIP}/games/gDone`, { endedAt: 100 });
    db.seed(eventPath(TRIP, "phone-end-gDone"), {
      sessionId: TRIP,
      kind: "game_ended",
      actorId: DRIVER,
      payload: { gameInstanceId: "gDone", membersAtGameEnd: "2" },
    });
  });

  function end(eventId = END_ID): Promise<void> {
    return endLiveTripSession(asFirestore(db), {
      tripSessionId: TRIP,
      endedBy: DRIVER,
      reason: "test_reason",
      eventId,
    });
  }

  it("two open games and one already ended: exactly two new game_ended documents", async () => {
    await end();

    expect(gameEndedPaths(db, TRIP).sort()).toEqual(
      [
        eventPath(TRIP, "game-ended-gA"),
        eventPath(TRIP, "game-ended-gB"),
        eventPath(TRIP, "phone-end-gDone"),
      ].sort()
    );
    expect(serverGameEndedEventId("gA")).toBe("game-ended-gA");
    for (const gameId of ["gA", "gB"]) {
      expect(db.store.get(eventPath(TRIP, `game-ended-${gameId}`))).toMatchObject({
        sessionId: TRIP,
        kind: "game_ended",
        actorId: DRIVER,
        payload: { gameInstanceId: gameId, membersAtGameEnd: "2" },
      });
    }
    // The phone's game end is left exactly as it was; no second one for that game.
    expect(db.store.get(eventPath(TRIP, "game-ended-gDone"))).toBeUndefined();
    // The trip end itself, as before.
    expect(db.store.get(`trip_sessions/${TRIP}`)).toMatchObject({
      canonicalStatus: "ended",
      canonicalEndedBy: DRIVER,
    });
    expect(db.store.get(eventPath(TRIP, END_ID))).toMatchObject({
      kind: "trip_ended",
      actorId: DRIVER,
      payload: { reason: "test_reason" },
    });
    // End stamps on open games, the already-ended one keeps its own.
    expect(db.store.get(`trip_sessions/${TRIP}/games/gA`)?.endedAt).toBeTruthy();
    expect(db.store.get(`trip_sessions/${TRIP}/games/gB`)?.endedAt).toBeTruthy();
    expect(db.store.get(`trip_sessions/${TRIP}/games/gDone`)?.endedAt).toBe(100);
  });

  it("is one batch: when the commit fails, neither the game ends nor the trip end exist", async () => {
    db.failNextCommit();
    await expect(end()).rejects.toThrow("simulated commit failure");
    expect(gameEndedPaths(db, TRIP)).toEqual([eventPath(TRIP, "phone-end-gDone")]);
    expect(db.store.get(eventPath(TRIP, END_ID))).toBeUndefined();
    expect(db.store.get(`trip_sessions/${TRIP}`)?.canonicalStatus).toBe("active");

    // And when it succeeds, all of them land in that single commit (one batch of ops).
    db.writeCount = 0;
    await end();
    // gA: event + endedAt, gB: event + endedAt, session, trip_ended.
    expect(db.writeCount).toBe(6);
  });

  it("makes exactly ONE commit, and that commit holds the game ends and the trip end together", async () => {
    // writeCount alone cannot tell one batch from two (review 2026-12-13): count the commits
    // and look at what exists right after the first one. The commit-order rule (game ends
    // sort before the trip end by document id at ONE commit time) depends on this.
    const afterEachCommit: { gameEnds: string[]; tripEnd: boolean }[] = [];
    const originalBatch = db.batch.bind(db);
    (db as unknown as { batch: () => unknown }).batch = () => {
      const batch = originalBatch();
      const originalCommit = batch.commit.bind(batch);
      batch.commit = async () => {
        await originalCommit();
        afterEachCommit.push({
          gameEnds: gameEndedPaths(db, TRIP).sort(),
          tripEnd: db.store.has(eventPath(TRIP, END_ID)),
        });
      };
      return batch;
    };

    await end();

    expect(afterEachCommit).toHaveLength(1);
    expect(afterEachCommit[0].tripEnd).toBe(true);
    expect(afterEachCommit[0].gameEnds).toEqual(
      [
        eventPath(TRIP, "game-ended-gA"),
        eventPath(TRIP, "game-ended-gB"),
        eventPath(TRIP, "phone-end-gDone"),
      ].sort()
    );
  });

  it("a game with endedAt but no game_ended still gets one; a game never started gets one too", async () => {
    db.seed(`trip_sessions/${TRIP}/games/gStampedOnly`, { endedAt: 200 });
    db.seed(`trip_sessions/${TRIP}/games/gNeverStarted`, { startedAt: null });

    await end();

    expect(db.store.get(eventPath(TRIP, "game-ended-gStampedOnly"))).toMatchObject({
      kind: "game_ended",
      payload: { gameInstanceId: "gStampedOnly", membersAtGameEnd: "2" },
    });
    expect(db.store.get(eventPath(TRIP, "game-ended-gNeverStarted"))).toMatchObject({
      kind: "game_ended",
      payload: { gameInstanceId: "gNeverStarted", membersAtGameEnd: "2" },
    });
    // Its own end stamp is not overwritten.
    expect(db.store.get(`trip_sessions/${TRIP}/games/gStampedOnly`)?.endedAt).toBe(200);
  });

  it("a re-run uses the same ids and adds no documents", async () => {
    await end();
    const pathsAfterFirst = db.docPathsMatching(() => true).sort();

    await end();

    expect(db.docPathsMatching(() => true).sort()).toEqual(pathsAfterFirst);
    expect(gameEndedPaths(db, TRIP)).toHaveLength(3);
  });

  it("refuses an eventId that does not start with trip-ended- and writes nothing", async () => {
    const before = JSON.stringify([...db.store.entries()].sort());
    await expect(end("a-trip-end")).rejects.toThrow(/trip-ended-/);
    await expect(end("ended-trip-ended-x")).rejects.toThrow(/trip-ended-/);
    expect(JSON.stringify([...db.store.entries()].sort())).toBe(before);
  });
});

describe("account deletion of the Driver of a live trip with an open Competitive game", () => {
  const DELETED = "uid_deleted_driver_00000000000";
  const OTHER = "uid_other_rider_000000000000";
  const TOMB = deletedUserTombstoneIdFor(DELETED);

  it("writes the game_ended after the member swap, actor = placeholder, and never names the uid", async () => {
    const db = new FakeFirestore();
    db.seed("trip_sessions/live", {
      name: "Active trip",
      createdBy: DELETED,
      canonicalStatus: "active",
      canonicalParticipants: [
        { userId: DELETED, role: "owner" },
        { userId: OTHER, role: "member" },
      ],
    });
    db.seed(`trip_sessions/live/members/${DELETED}`, { role: "owner" });
    db.seed(`trip_sessions/live/members/${OTHER}`, { role: "member" });
    db.seed("trip_sessions/live/games/gC", {
      sessionId: "live",
      commonConfigDataBase64: competitiveConfig(),
    });
    db.seed("trip_sessions/live/activity_events/f1", {
      sessionId: "live",
      kind: "region_found",
      actorId: DELETED,
      payload: { gameInstanceId: "gC", regionId: "CA", participantId: DELETED },
    });

    // Record the roster at the moment the game end is first committed.
    const gameEndPath = eventPath("live", "game-ended-gC");
    let rosterWhenWritten: { realRow: boolean; placeholderRow: boolean } | null = null;
    const originalBatch = db.batch.bind(db);
    (db as unknown as { batch: () => unknown }).batch = () => {
      const batch = originalBatch();
      const originalCommit = batch.commit.bind(batch);
      batch.commit = async () => {
        await originalCommit();
        if (rosterWhenWritten === null && db.store.has(gameEndPath)) {
          rosterWhenWritten = {
            realRow: db.store.has(`trip_sessions/live/members/${DELETED}`),
            placeholderRow: db.store.has(`trip_sessions/live/members/${TOMB}`),
          };
        }
      };
      return batch;
    };

    await deidentifyUserResidue(asFirestore(db), DELETED);

    expect(rosterWhenWritten).toEqual({ realRow: false, placeholderRow: true });
    const gameEnd = db.store.get(gameEndPath);
    expect(gameEnd).toMatchObject({
      kind: "game_ended",
      actorId: TOMB,
      payload: { gameInstanceId: "gC", membersAtGameEnd: "2" },
    });
    expect(db.store.get(eventPath("live", `trip-ended-${TOMB}`))).toMatchObject({
      kind: "trip_ended",
      actorId: TOMB,
    });
    for (const path of gameEndedPaths(db, "live")) {
      expect(path.includes(DELETED)).toBe(false);
      expect(stringLeaves(db.store.get(path))).not.toContain(DELETED);
    }
    expect(
      db.docPathsMatching(
        (path, data) => path.includes(DELETED) || stringLeaves(data).includes(DELETED)
      )
    ).toEqual([]);
  });
});

describe("FR-69 child rule ending a trip writes game_ended for open games", () => {
  const KID = "kid";
  const PARENT = "parent";
  const STRANGER = "stranger";

  function seedFamily(db: FakeFirestore): void {
    db.seed("families/fam1", { name: "Testers", creatorId: PARENT, status: "active" });
    db.seed(`families/fam1/members/${PARENT}`, { role: "creator" });
    db.seed(`families/fam1/members/${KID}`, { role: "scout", isChild: true });
    db.seed(`users/${PARENT}`, { activeFamilyId: "fam1", userName: "Parent" });
    db.seed(`users/${KID}`, { activeFamilyId: "fam1", userName: "KidUser", isChildAccount: true });
    db.seed(`users/${STRANGER}`, { userName: "Stranger" });
  }

  function seedTrip(db: FakeFirestore, id: string, owner: string, members: string[]): void {
    const roster = [owner, ...members.filter((m) => m !== owner)];
    db.seed(`trip_sessions/${id}`, {
      name: id,
      createdBy: owner,
      canonicalStatus: "active",
      canonicalParticipants: roster.map((userId) => ({
        userId,
        role: userId === owner ? "owner" : "member",
      })),
    });
    for (const userId of roster) {
      db.seed(`trip_sessions/${id}/members/${userId}`, {
        role: userId === owner ? "owner" : "member",
        joinedAt: 1,
      });
      db.seed(`trip_sessions/${id}/activity_events/join-${userId}`, {
        sessionId: id,
        kind: "participant_joined",
        actorId: userId,
        payload: {},
      });
    }
    db.seed(`trip_sessions/${id}/games/g1`, { commonConfigDataBase64: competitiveConfig() });
    db.seed(`trip_sessions/${id}/games/g2`, { definitionId: "license_plate" });
  }

  it("the subject owns the trip: open games get game_ended, the Driver counted in the members", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    seedTrip(db, "kidowned", KID, [STRANGER]);

    const result = await sweepChildTripsAfterFlagSet(asFirestore(db), KID);

    expect(result.endedSessionCount).toBe(1);
    for (const gameId of ["g1", "g2"]) {
      expect(db.store.get(eventPath("kidowned", `game-ended-${gameId}`))).toMatchObject({
        kind: "game_ended",
        actorId: KID,
        payload: { gameInstanceId: gameId, membersAtGameEnd: "2" },
      });
    }
    expect(
      db.store.get(eventPath("kidowned", `trip-ended-${CHILD_TRIP_LEAVE_REASON_FLAG_SET}-${KID}`))
    ).toMatchObject({ kind: "trip_ended", actorId: KID });
  });

  it("the subject does not own the trip: still only removed, no game_ended written", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    seedTrip(db, "mixed", PARENT, [KID, STRANGER]);

    const result = await sweepChildTripsAfterFlagSet(asFirestore(db), KID);

    expect(result).toMatchObject({ removedFromSessionCount: 1, endedSessionCount: 0 });
    expect(db.store.get("trip_sessions/mixed")?.canonicalStatus).toBe("active");
    expect(gameEndedPaths(db, "mixed")).toEqual([]);
  });
});
