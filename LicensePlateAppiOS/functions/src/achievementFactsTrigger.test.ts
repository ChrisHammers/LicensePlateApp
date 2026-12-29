/**
 * `achievementFacts` through the REAL progression trigger and the late-refusal payment, over a
 * `FakeFirestore`: what lands, and that a replayed event lands it once. FakeDocumentSnapshot has
 * no `createTime`, so commit order falls back to the event id.
 */
import { beforeEach, describe, expect, it, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any, nowSec: 1_786_800_000 }));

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
    now: () => ({ seconds: holder.nowSec, nanoseconds: 0 }),
  };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { onActivityEventUpdateUserProgression } from "./progressionOnActivityEvent";
import {
  KIND_DISCOVERY_REJECTED,
  KIND_GAME_COMPLETED,
  KIND_GAME_ENDED,
  KIND_REGION_FOUND,
  KIND_TRIP_ENDED,
  PK,
} from "./payloadKeys";
import {
  REJECTION_SERVER_LATE_COMPETITIVE,
  REJECTION_SUPERSEDED_BY_EARLIER_TIMESTAMP,
} from "./gameplayEventResolver";
import { appendGameplayEventPayingShownLateFindXp } from "./refusedLateFindXp";

const SESSION = "sess";
const START = 1_786_700_000;
const DAY = "2026-08-14";

const db = () => holder.db as FakeFirestore;
const eventPath = (id: string) => `trip_sessions/${SESSION}/activity_events/${id}`;
const facts = (uid: string) =>
  (db().store.get(`user_progression/${uid}`)?.achievementFacts ?? {}) as Record<string, unknown>;

function seedGame(id: string, gameMode: string): void {
  db().seed(`trip_sessions/${SESSION}/games/${id}`, {
    commonConfigDataBase64: Buffer.from(
      JSON.stringify({ gameMode, lifecycleState: "ended" })
    ).toString("base64"),
    startedAt: { seconds: START, nanoseconds: 0 },
    endedAt: { seconds: START + 10_000, nanoseconds: 0 },
  });
}

function seedMembers(...uids: string[]): void {
  for (const uid of uids) db().seed(`trip_sessions/${SESSION}/members/${uid}`, { role: "member" });
}

function seedEvent(id: string, kind: string, seconds: number, actorId: string, payload: Record<string, string>): void {
  db().seed(eventPath(id), { kind, actorId, timestamp: { seconds, nanoseconds: 0 }, payload });
}

let findCount = 0;
function seedFind(uid: string, game: string, offset: number, extra: Record<string, string> = {}): string {
  const id = `f${String(findCount++).padStart(3, "0")}`;
  seedEvent(id, KIND_REGION_FOUND, START + offset, uid, {
    [PK.gameInstanceId]: game,
    [PK.regionId]: `us-${id}`,
    [PK.participantId]: uid,
    [PK.inputMethod]: "list",
    ...extra,
  });
  return id;
}

function seedGameEnd(id: string, game: string, members: number): void {
  seedEvent(id, KIND_GAME_ENDED, START + 10_000, "a", {
    [PK.gameInstanceId]: game,
    [PK.membersAtGameEnd]: String(members),
  });
}

async function fire(eventId: string): Promise<void> {
  const data = db().store.get(eventPath(eventId))!;
  await (onActivityEventUpdateUserProgression as unknown as {
    run: (snap: unknown, context: unknown) => Promise<void>;
  }).run(
    { id: eventId, exists: true, data: () => JSON.parse(JSON.stringify(data)) },
    { params: { sessionId: SESSION, eventId } }
  );
}

beforeEach(() => {
  db().store.clear();
  findCount = 0;
  db().seed(`trip_sessions/${SESSION}`, { createdBy: "a" });
});

describe("find facts", () => {
  it("land with the find, once per event and once per base scope, and add up over finds", async () => {
    seedMembers("a");
    seedGame("g", "collaborative");
    const night = { [PK.inputMethod]: "voice", [PK.xpDayKey]: DAY, [PK.xpLocalHour]: "23" };
    const first = seedFind("a", "g", 1, night);
    await fire(first);
    await fire(first);
    const expected = { voiceFinds: 1, hoursSeen: { "23": true }, nightDays: { [DAY]: true } };
    expect(facts("a")).toEqual(expected);

    // The same plate found again in the same game (undone, then refound): no new base award.
    const again = seedFind("a", "g", 2, { ...night, [PK.regionId]: `us-${first}` });
    await fire(again);
    expect(facts("a")).toEqual(expected);

    await fire(seedFind("a", "g", 3, { ...night, [PK.xpLocalHour]: "9" }));
    expect(facts("a")).toEqual({
      voiceFinds: 2,
      hoursSeen: { "9": true, "23": true },
      nightDays: { [DAY]: true },
    });
  });

  it("no hour, or a malformed one, writes no fact at all", async () => {
    seedMembers("a");
    seedGame("g", "collaborative");
    await fire(seedFind("a", "g", 1, { [PK.xpDayKey]: DAY }));
    await fire(seedFind("a", "g", 2, { [PK.xpDayKey]: DAY, [PK.xpLocalHour]: "25" }));
    expect(db().store.get("user_progression/a")).not.toHaveProperty("achievementFacts");
  });

  it("a paid late rejection carries them, a superseded one does not", async () => {
    seedMembers("a", "b");
    seedGame("g", "competitive");
    const payload = {
      [PK.gameInstanceId]: "g",
      [PK.regionId]: "us-ca",
      [PK.participantId]: "a",
      [PK.inputMethod]: "voice",
    };
    seedEvent("r1", KIND_DISCOVERY_REJECTED, START, "a", {
      ...payload,
      [PK.rejectionReason]: REJECTION_SUPERSEDED_BY_EARLIER_TIMESTAMP,
    });
    await fire("r1");
    expect(facts("a")).toEqual({});
    seedEvent("r2", KIND_DISCOVERY_REJECTED, START, "a", {
      ...payload,
      [PK.rejectionReason]: REJECTION_SERVER_LATE_COMPETITIVE,
    });
    await fire("r2");
    expect(facts("a")).toEqual({ voiceFinds: 1 });
  });
});

describe("game end facts", () => {
  /** `order` is one letter per find, in time order, an hour apart from each other. */
  function seedOrder(game: string, order: string, extra: Record<string, string> = {}): void {
    [...order].forEach((uid, i) => seedFind(uid, game, i * 3600, extra));
  }

  it("comeback at 20 finds, not at 19; the loser gets neither", async () => {
    seedMembers("a", "b");
    seedGame("g20", "competitive");
    // First 10: a 4, b 6. End: a 11, b 9 (two ahead: no photo finish).
    seedOrder("g20", "bbbbbbaaaa" + "aaaaaaabbb");
    seedGameEnd("ge-20", "g20", 2);
    await fire("ge-20");
    expect(facts("a")).toMatchObject({ comebacks: 1, currentWinStreak: 1, bestWinStreak: 1 });
    expect(facts("a").photoFinishes).toBeUndefined();
    expect(facts("b")).toMatchObject({ currentWinStreak: 0, bestWinStreak: 0 });
    expect(facts("b").comebacks).toBeUndefined();

    seedGame("g19", "competitive");
    seedOrder("g19", "bbbbbbaaaa" + "aaaaaaabb");
    seedGameEnd("ge-19", "g19", 2);
    await fire("ge-19");
    expect(facts("a")).toMatchObject({ comebacks: 1, currentWinStreak: 2 });
  });

  it("a tie at 10 points is a photo finish and a win for both", async () => {
    seedMembers("a", "b");
    seedGame("g", "competitive");
    seedOrder("g", "ab".repeat(10));
    seedGameEnd("ge", "g", 2);
    await fire("ge");
    for (const uid of ["a", "b"]) {
      expect(facts(uid)).toMatchObject({ photoFinishes: 1, currentWinStreak: 1 });
    }
  });

  it("late replays do not count for the result, the haul or the five quick finds", async () => {
    seedMembers("a", "b");
    seedGame("g", "competitive");
    seedFind("a", "g", 0);
    for (let i = 1; i <= 5; i++) seedFind("b", "g", i, { [PK.lateReplay]: "true" });
    seedGameEnd("ge", "g", 2);
    await fire("ge");
    expect(facts("a")).toEqual({ currentWinStreak: 1, bestWinStreak: 1, bestGameDayHaul: 1 });
    expect(facts("b")).toEqual({ currentWinStreak: 0, bestWinStreak: 0 });
  });

  it("the same plate logged twice by one player counts once in the five quick finds", async () => {
    seedMembers("a");
    seedGame("g", "collaborative");
    for (let i = 0; i < 4; i++) seedFind("a", "g", i);
    seedFind("a", "g", 5, { [PK.regionId]: "us-f000" });
    seedGameEnd("ge", "g", 1);
    await fire("ge");
    expect(facts("a")).toEqual({ bestGameDayHaul: 4 });
  });

  it("a collaborative game counts for both members, a solo one for nobody", async () => {
    seedMembers("a");
    seedGame("solo", "collaborative");
    seedGameEnd("ge-1", "solo", 1);
    await fire("ge-1");
    expect(facts("a")?.collabGames ?? 0).toBe(0);
    seedMembers("b");
    seedGame("pair", "collaborative");
    seedGameEnd("ge-2", "pair", 2);
    await fire("ge-2");
    expect(facts("a").collabGames).toBe(1);
    expect(facts("b").collabGames).toBe(1);
  });

  it("alone, or without a counted find, a Competitive game does not touch the streak", async () => {
    db().seed("user_progression/a", { achievementFacts: { currentWinStreak: 3, bestWinStreak: 3 } });
    seedMembers("a");
    seedGame("alone", "competitive");
    seedFind("a", "alone", 0);
    seedGameEnd("ge-1", "alone", 1);
    await fire("ge-1");
    seedMembers("b", "c");
    seedGame("empty", "competitive");
    seedGameEnd("ge-2", "empty", 3);
    await fire("ge-2");
    expect(facts("a")).toMatchObject({ currentWinStreak: 3, bestWinStreak: 3, fullCarGames: 1 });
    expect(facts("b")).toEqual({ fullCarGames: 1 });
  });

  it("long day reads each find's own device day", async () => {
    seedMembers("a");
    seedGame("g", "collaborative");
    seedFind("a", "g", 0, { [PK.xpDayKey]: DAY });
    seedFind("a", "g", 12 * 3600, { [PK.xpDayKey]: DAY });
    seedGameEnd("ge", "g", 1);
    await fire("ge");
    expect(facts("a").longDayGames).toBe(1);
  });

  it("counts once: the end replayed, and a later end of the same game handled FIRST", async () => {
    seedMembers("a", "b");
    seedGame("g", "competitive");
    seedFind("a", "g", 0);
    seedGameEnd("ge-a", "g", 2);
    seedGameEnd("ge-b", "g", 2);
    await fire("ge-b");
    expect(facts("a")).toEqual({});
    await fire("ge-a");
    await fire("ge-a");
    await fire("ge-b");
    expect(facts("a")).toEqual({ currentWinStreak: 1, bestWinStreak: 1, bestGameDayHaul: 1 });
  });
});

describe("trip end facts", () => {
  function seedWonGame(id: string, members: number): void {
    seedGame(id, "competitive");
    seedFind("a", id, 0);
    seedGameEnd(`ge-${id}`, id, members);
  }

  it("flawless, family trip, best won and all cleared, once over two trip ends", async () => {
    seedMembers("a", "b", "c");
    for (const uid of ["a", "b", "c"]) db().seed(`users/${uid}`, { activeFamilyId: "fam" });
    for (const id of ["g1", "g2", "g3"]) {
      seedWonGame(id, 3);
      seedEvent(`gc-${id}`, KIND_GAME_COMPLETED, START, "a", { [PK.gameInstanceId]: id });
    }
    seedEvent("te-1", KIND_TRIP_ENDED, START + 20_000, "a", {});
    seedEvent("te-2", KIND_TRIP_ENDED, START + 20_001, "b", {});
    await fire("te-1");
    await fire("te-1");
    await fire("te-2");
    expect(facts("a")).toEqual({
      flawlessTrips: 1,
      familyTrips: 1,
      tripsAllCleared: 1,
      gamesWonInTripBest: 3,
    });
    expect(facts("b")).toEqual({ familyTrips: 1, tripsAllCleared: 1 });
  });

  it("a game that ended with one member does not count towards flawless", async () => {
    seedMembers("a", "b");
    seedWonGame("g1", 2);
    seedWonGame("g2", 2);
    seedWonGame("g3", 1);
    seedEvent("te", KIND_TRIP_ENDED, START + 20_000, "a", {});
    await fire("te");
    expect(facts("a")).toEqual({ gamesWonInTripBest: 2 });
  });
});

describe("a find refused as too late", () => {
  const submit = (eventId: string) =>
    appendGameplayEventPayingShownLateFindXp(holder.db, SESSION, "a", {
      id: eventId,
      sessionId: SESSION,
      kind: KIND_REGION_FOUND,
      timestamp: START + 10_060,
      actorId: "a",
      payload: {
        [PK.gameInstanceId]: "g",
        [PK.regionId]: "us-ca",
        [PK.participantId]: "a",
        [PK.inputMethod]: "voice",
        [PK.xpDayKey]: DAY,
        [PK.xpLocalHour]: "23",
      },
    });

  beforeEach(() => {
    seedMembers("a", "b");
    seedGame("g", "competitive");
  });

  it("keeps its facts, once over retries", async () => {
    await expect(submit("late")).rejects.toMatchObject({ code: "failed-precondition" });
    await expect(submit("late")).rejects.toMatchObject({ code: "failed-precondition" });
    expect(facts("a")).toEqual({
      voiceFinds: 1,
      hoursSeen: { "23": true },
      nightDays: { [DAY]: true },
    });
  });

  it("stores no hour for a child", async () => {
    db().seed("users/a", { isChildAccount: true, activeFamilyId: "fam" });
    await expect(submit("late")).rejects.toMatchObject({ code: "failed-precondition" });
    expect(facts("a")).toEqual({ voiceFinds: 1 });
  });
});
