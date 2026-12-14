/**
 * pc12 (owner 2026-12-13, "game ended can be counted more than once"), run through the REAL
 * progression trigger (`onActivityEventUpdateUserProgression`; `CloudFunction.run` is the raw
 * handler in firebase-functions v1) with `firebase-admin` replaced by a `FakeFirestore`.
 *
 * Two `game_ended` documents for the same Competitive game: only the first committed one pays
 * placements. A later end keeps only the +50 "game ended" (paid once per user and game by its
 * scope key, so a member the first end already paid gets nothing), and its event id MUST still be
 * recorded in `appliedProgressionEvents` for every real member: each phone keeps "game ended" XP
 * pending by event id and retires it when the server records that id. A deleted-user placeholder
 * member never gets a `user_progression` document, at the first end or at a later one.
 *
 * FakeDocumentSnapshot has no `createTime`, so commit order falls back to the document id here:
 * "ge-a" is the first end, "ge-b" the later one. Commit-time ordering is covered by the pure
 * tests in progressionCore.test.ts ("pc12 — a game end pays once, the first committed").
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    increment: (n: number) => ({ __increment__: n }),
    delete: () => "__delete__",
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ({ seconds: Math.floor(ms / 1000), nanoseconds: 0 }),
    now: () => ({ seconds: 1_786_755_660, nanoseconds: 0 }),
  };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { onActivityEventUpdateUserProgression } from "./progressionOnActivityEvent";
import { KIND_GAME_ENDED, KIND_REGION_FOUND, PK } from "./gameplayEventResolver";
import { competitivePlaceScopeKey, gameEndedScopeKey } from "./progressionCore";
import { deletedUserTombstoneIdFor } from "./accountDeletionDeidentifyCore";
import { XP_AMOUNTS } from "./progressionXpAmounts";

const SESSION = "sess-later-end-trigger";
const GAME = "game-later-end-trigger";
const U_DRIVER = "u-driver";
const U_MEMBER = "u-member";
const U_NEW = "u-new";
const PLACEHOLDER = deletedUserTombstoneIdFor("deleted-account-uid");
const FIRST_END_ID = "ge-a";
const LATER_END_ID = "ge-b";
const START_TOTAL_XP = 150;

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

function eventPath(eventId: string): string {
  return `trip_sessions/${SESSION}/activity_events/${eventId}`;
}

function endEvent(actorId: string, seconds: number, membersAtGameEnd: number): Record<string, unknown> {
  return {
    kind: KIND_GAME_ENDED,
    actorId,
    timestamp: { seconds, nanoseconds: 0 },
    payload: { [PK.gameInstanceId]: GAME, [PK.membersAtGameEnd]: String(membersAtGameEnd) },
  };
}

function seedFind(id: string, seconds: number, participantId: string, regionId: string): void {
  db().seed(eventPath(id), {
    kind: KIND_REGION_FOUND,
    actorId: participantId,
    timestamp: { seconds, nanoseconds: 0 },
    payload: {
      [PK.gameInstanceId]: GAME,
      [PK.regionId]: regionId,
      [PK.participantId]: participantId,
      [PK.inputMethod]: "list",
    },
  });
}

function seedMember(uid: string): void {
  db().seed(`trip_sessions/${SESSION}/members/${uid}`, { userId: uid });
}

/** Fires the trigger body exactly as the onCreate would for the stored event. */
async function fireCreate(eventId: string): Promise<void> {
  const data = db().store.get(eventPath(eventId));
  await (onActivityEventUpdateUserProgression as unknown as {
    run: (snap: unknown, context: unknown) => Promise<void>;
  }).run(
    { id: eventId, exists: !!data, data: () => (data ? JSON.parse(JSON.stringify(data)) : undefined) },
    { params: { sessionId: SESSION, eventId } }
  );
}

function progression(uid: string): Record<string, unknown> {
  return db().store.get(`user_progression/${uid}`) ?? {};
}

function scopes(uid: string): string[] {
  return Object.keys((progression(uid).appliedProgressionScopes as Record<string, unknown>) ?? {}).sort();
}

function applied(uid: string): Record<string, unknown> {
  return (progression(uid).appliedProgressionEvents as Record<string, unknown>) ?? {};
}

function xpGrantPaths(uid: string): string[] {
  return db().docPathsMatching((path) => path.startsWith(`user_progression/${uid}/xp_grants/`));
}

function placeholderProgressionPaths(): string[] {
  return db().docPathsMatching((path) => path.startsWith("user_progression/deleted-user-"));
}

/** The progression document without the fields every trigger run touches. */
function paidFields(uid: string): Record<string, unknown> {
  const { appliedProgressionEvents: _a, lastUpdatedAt: _l, ...rest } = progression(uid);
  return rest;
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  db().seed(`trip_sessions/${SESSION}`, { createdBy: U_DRIVER });
  for (const uid of [U_DRIVER, U_MEMBER, PLACEHOLDER]) seedMember(uid);
  for (const uid of [U_DRIVER, U_MEMBER, U_NEW]) {
    db().seed(`user_progression/${uid}`, { schemaVersion: 1, totalXp: START_TOTAL_XP });
  }
  db().seed(`trip_sessions/${SESSION}/games/${GAME}`, {
    commonConfigDataBase64: Buffer.from(JSON.stringify({ gameMode: "competitive" }), "utf8").toString(
      "base64"
    ),
    teamsDataBase64: null,
  });
  // Driver two finds, member one: Driver first, member second, the placeholder (no finds) third.
  seedFind("f1", 1_786_720_001, U_DRIVER, "US-CA");
  seedFind("f2", 1_786_720_002, U_DRIVER, "US-NV");
  seedFind("f3", 1_786_720_003, U_MEMBER, "US-OR");
  db().seed(eventPath(FIRST_END_ID), endEvent(U_DRIVER, 1_786_720_010, 3));
});

/** A second device / another member ends the same game later, after U_NEW joined and found most. */
function seedNewMemberAndLaterEnd(): void {
  seedMember(U_NEW);
  seedFind("f4", 1_786_720_020, U_NEW, "US-TX");
  seedFind("f5", 1_786_720_021, U_NEW, "US-WA");
  seedFind("f6", 1_786_720_022, U_NEW, "US-ID");
  db().seed(eventPath(LATER_END_ID), endEvent(U_MEMBER, 1_786_720_030, 4));
}

describe("progression trigger: a later \"game ended\" of the same game (pc12)", () => {
  it("T2 control: the first end pays +50 and the places, with grants; the placeholder gets no document", async () => {
    await fireCreate(FIRST_END_ID);

    expect(applied(U_DRIVER)[FIRST_END_ID]).toBe("__serverTimestamp__");
    expect(scopes(U_DRIVER)).toEqual(
      [gameEndedScopeKey(U_DRIVER, GAME), competitivePlaceScopeKey(U_DRIVER, GAME, 1)].sort()
    );
    expect(progression(U_DRIVER).totalXp).toEqual({
      __increment__: XP_AMOUNTS.gameEndedBonusXp + XP_AMOUNTS.competitiveFirstPlaceFinishBonusXp,
    });
    expect(xpGrantPaths(U_DRIVER)).toHaveLength(2);
    expect(scopes(U_MEMBER)).toEqual(
      [gameEndedScopeKey(U_MEMBER, GAME), competitivePlaceScopeKey(U_MEMBER, GAME, 2)].sort()
    );
    expect(placeholderProgressionPaths()).toEqual([]);
  });

  it("T1: the later end records its id for every real member, pays the already-paid nothing, and pays the new member only +50", async () => {
    await fireCreate(FIRST_END_ID);
    const driverBefore = paidFields(U_DRIVER);
    const memberBefore = paidFields(U_MEMBER);
    const driverGrants = xpGrantPaths(U_DRIVER);
    const memberGrants = xpGrantPaths(U_MEMBER);

    seedNewMemberAndLaterEnd();
    await fireCreate(LATER_END_ID);

    for (const uid of [U_DRIVER, U_MEMBER, U_NEW]) {
      expect(applied(uid)[LATER_END_ID], `appliedProgressionEvents[later] for ${uid}`).toBe(
        "__serverTimestamp__"
      );
    }
    // Already paid by the first end: nothing new (no total, no scope, no grant).
    expect(paidFields(U_DRIVER)).toEqual(driverBefore);
    expect(paidFields(U_MEMBER)).toEqual(memberBefore);
    expect(xpGrantPaths(U_DRIVER)).toEqual(driverGrants);
    expect(xpGrantPaths(U_MEMBER)).toEqual(memberGrants);
    // U_NEW found the most: a fresh ranking would pay first place. Only +50 is paid.
    expect(scopes(U_NEW)).toEqual([gameEndedScopeKey(U_NEW, GAME)]);
    expect(progression(U_NEW).totalXp).toEqual({ __increment__: XP_AMOUNTS.gameEndedBonusXp });
    expect(progression(U_NEW).competitiveFirstPlaceFinishes).toBeUndefined();
    expect(progression(U_NEW).everCompetitiveFirstPlace).toBeUndefined();
    expect(xpGrantPaths(U_NEW)).toHaveLength(1);
  });

  it("T3: a placeholder member gets no document at the first end nor at a later end; the real members still get the id", async () => {
    await fireCreate(FIRST_END_ID);
    expect(placeholderProgressionPaths()).toEqual([]);

    seedNewMemberAndLaterEnd();
    await fireCreate(LATER_END_ID);
    expect(placeholderProgressionPaths()).toEqual([]);
    expect(applied(U_DRIVER)[LATER_END_ID]).toBe("__serverTimestamp__");
    expect(applied(U_MEMBER)[LATER_END_ID]).toBe("__serverTimestamp__");
  });

  it("T4: the later end's trigger delivered twice changes nothing the second time", async () => {
    await fireCreate(FIRST_END_ID);
    seedNewMemberAndLaterEnd();
    await fireCreate(LATER_END_ID);
    const snapshot = JSON.stringify([...db().store.entries()].sort());

    await fireCreate(LATER_END_ID);
    expect(JSON.stringify([...db().store.entries()].sort())).toBe(snapshot);
  });

  it("T5: the later end's trigger runs BEFORE the first end's: the first end still pays the places, the later end none", async () => {
    db().seed(eventPath(LATER_END_ID), endEvent(U_MEMBER, 1_786_720_030, 3));

    await fireCreate(LATER_END_ID);
    // The later end plans only +50 (no one was paid yet, so +50 lands here, once per user and game).
    expect(scopes(U_DRIVER)).toEqual([gameEndedScopeKey(U_DRIVER, GAME)]);
    expect(scopes(U_MEMBER)).toEqual([gameEndedScopeKey(U_MEMBER, GAME)]);

    await fireCreate(FIRST_END_ID);
    expect(scopes(U_DRIVER)).toEqual(
      [gameEndedScopeKey(U_DRIVER, GAME), competitivePlaceScopeKey(U_DRIVER, GAME, 1)].sort()
    );
    expect(scopes(U_MEMBER)).toEqual(
      [gameEndedScopeKey(U_MEMBER, GAME), competitivePlaceScopeKey(U_MEMBER, GAME, 2)].sort()
    );
    for (const uid of [U_DRIVER, U_MEMBER]) {
      expect(applied(uid)[FIRST_END_ID]).toBe("__serverTimestamp__");
      expect(applied(uid)[LATER_END_ID]).toBe("__serverTimestamp__");
    }
    expect(placeholderProgressionPaths()).toEqual([]);
  });
});
