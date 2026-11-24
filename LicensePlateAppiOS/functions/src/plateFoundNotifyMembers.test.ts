/**
 * SRS v3 item 41 — the plate-found push is never sent for an ended trip or a late replay.
 *
 * The push names the finder ("<name> found <region>"). An ended trip keeps every member row,
 * and a find made offline is accepted into an ended multiplayer trip as a late replay, so
 * without this gate an adult who has since left a child's family could be sent the child's
 * name. These run the REAL trigger and scheduler bodies against `FakeFirestore` (the house
 * harness from `activeFamilyIdServerWrites.test.ts`), so they pin both call sites: the
 * buffering trigger and the flush, which re-reads the game state before any name leaves.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({
  db: undefined as any,
  sent: [] as { token: string; title: string; body: string; data: Record<string, string> }[],
}));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
    arrayUnion: (...values: unknown[]) => ({ __arrayUnion__: values }),
    increment: (n: number) => ({ __increment__: n }),
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  const messaging: any = () => ({ send: async () => "sent" });
  return { default: { firestore, messaging }, firestore, messaging };
});

vi.mock("./utils/notifications", () => ({
  getFCMTokenForPush: async (uid: string) => `token-${uid}`,
  sendPushNotification: async (
    token: string,
    title: string,
    body: string,
    data: Record<string, string>
  ) => {
    holder.sent.push({ token, title, body, data });
  },
}));

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  flushPlateFoundNotifyBuffers,
  onRegionFoundNotifyMembers,
} from "./plateFoundNotifyMembers";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

const BUFFER_PREFIX = "plate_found_notify_buffers/";

function commonConfig(lifecycleState: string | undefined): string {
  const o: Record<string, string> = { gameMode: "collaborative" };
  if (lifecycleState !== undefined) o.lifecycleState = lifecycleState;
  return Buffer.from(JSON.stringify(o), "utf8").toString("base64");
}

/** A two-member trip: a child finder and an adult. `state` is the game's lifecycleState. */
function seedTrip(state: string | undefined | "__no_config__" | "__no_game__"): void {
  const store = db();
  store.seed("trip_sessions/s1", { name: "Road Trip", canonicalStatus: "active" });
  store.seed("trip_sessions/s1/members/kid", { role: "owner" });
  store.seed("trip_sessions/s1/members/aunt", { role: "member" });
  store.seed("users/kid", { userName: "KidUser", isChildAccount: true });
  store.seed("users/aunt", { userName: "Aunt" });
  if (state === "__no_game__") return;
  if (state === "__no_config__") {
    store.seed("trip_sessions/s1/games/g1", { definitionId: "license_plate" });
    return;
  }
  store.seed("trip_sessions/s1/games/g1", {
    definitionId: "license_plate",
    commonConfigDataBase64: commonConfig(state),
  });
}

function setGameState(state: string): void {
  db().seed("trip_sessions/s1/games/g1", {
    definitionId: "license_plate",
    commonConfigDataBase64: commonConfig(state),
  });
}

async function fireFind(payloadExtras: Record<string, string> = {}): Promise<void> {
  const data = {
    kind: "region_found",
    actorId: "kid",
    sessionId: "s1",
    payload: { gameInstanceId: "g1", regionId: "US-CA", participantId: "kid", ...payloadExtras },
  };
  await (onRegionFoundNotifyMembers as unknown as Runnable).run(
    { data: () => data },
    { params: { sessionId: "s1", eventId: "e1" } }
  );
}

function bufferPaths(): string[] {
  return [...db().store.keys()].filter((p) => p.startsWith(BUFFER_PREFIX));
}

async function runFlush(): Promise<void> {
  await (flushPlateFoundNotifyBuffers as unknown as Runnable).run({}, {});
}

/** Make every buffer due now. */
function makeBuffersDue(): void {
  for (const p of bufferPaths()) {
    const row = db().store.get(p)!;
    db().seed(p, { ...row, flushAtMs: Date.now() - 1 });
  }
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  holder.sent.length = 0;
});

describe("item 41: onRegionFoundNotifyMembers buffers only live finds in a live game", () => {
  it("control: a live find in a started game buffers for the other member", async () => {
    seedTrip("started");
    await fireFind();
    expect(bufferPaths()).toEqual([`${BUFFER_PREFIX}s1__aunt`]);
  });

  it("a late replay (server-stamped lateReplay) buffers nothing", async () => {
    seedTrip("started");
    await fireFind({ lateReplay: "true" });
    expect(bufferPaths()).toEqual([]);
  });

  it.each(["ended", "completed", "created"])("a game in state %j buffers nothing", async (state) => {
    seedTrip(state);
    await fireFind();
    expect(bufferPaths()).toEqual([]);
  });

  it("fails closed: no game config, absent lifecycleState, or no game doc buffers nothing", async () => {
    for (const state of ["__no_config__", undefined, "__no_game__"] as const) {
      db().store.clear();
      seedTrip(state);
      await fireFind();
      expect(bufferPaths()).toEqual([]);
    }
  });
});

describe("item 41: the event's own game and the trip session decide", () => {
  /** Round 1 ended (its id sorts first), round 2 started: the normal multi-round trip. */
  function seedTwoRounds(): void {
    seedTrip("__no_game__");
    db().seed("trip_sessions/s1/games/0aaa-old", {
      definitionId: "license_plate",
      commonConfigDataBase64: commonConfig("ended"),
    });
    db().seed("trip_sessions/s1/games/ffff-new", {
      definitionId: "license_plate",
      commonConfigDataBase64: commonConfig("started"),
    });
  }

  it("a live find in round 2 buffers and is sent, though an ended round 1 sorts first", async () => {
    seedTwoRounds();
    await fireFind({ gameInstanceId: "ffff-new" });
    expect(bufferPaths()).toEqual([`${BUFFER_PREFIX}s1__aunt`]);
    makeBuffersDue();
    await runFlush();
    expect(holder.sent.map((s) => s.body)).toEqual(["KidUser found US-CA"]);
  });

  it("a find in the ended round buffers nothing, though round 2 is started", async () => {
    seedTwoRounds();
    await fireFind({ gameInstanceId: "0aaa-old" });
    expect(bufferPaths()).toEqual([]);
  });

  it("a find whose game doc does not exist buffers nothing", async () => {
    seedTwoRounds();
    await fireFind({ gameInstanceId: "missing" });
    expect(bufferPaths()).toEqual([]);
  });

  it("at flush, only the finds whose own game is still started are sent", async () => {
    seedTwoRounds();
    db().seed("trip_sessions/s1/games/0aaa-old", {
      definitionId: "license_plate",
      commonConfigDataBase64: commonConfig("started"),
    });
    await fireFind({ gameInstanceId: "0aaa-old", regionId: "US-NV" });
    await fireFind({ gameInstanceId: "ffff-new" });
    db().seed("trip_sessions/s1/games/0aaa-old", {
      definitionId: "license_plate",
      commonConfigDataBase64: commonConfig("ended"),
    });
    makeBuffersDue();
    await runFlush();
    expect(holder.sent.map((s) => s.body)).toEqual(["KidUser found US-CA"]);
  });

  it.each(["ended", "cancelled", undefined])(
    "a session whose canonicalStatus is %j buffers nothing, though its game reads started",
    async (status) => {
      seedTrip("started");
      db().seed("trip_sessions/s1", { name: "Road Trip", canonicalStatus: status });
      await fireFind();
      expect(bufferPaths()).toEqual([]);
    }
  );

  it("a session server-ended inside the coalesce window (game still started): dropped at flush", async () => {
    seedTrip("started");
    await fireFind();
    db().seed("trip_sessions/s1", { name: "Road Trip", canonicalStatus: "ended" });
    makeBuffersDue();
    await runFlush();
    expect(holder.sent).toEqual([]);
    expect(bufferPaths()).toEqual([]);
  });

  it("fails closed at flush when the session document is gone", async () => {
    seedTrip("started");
    await fireFind();
    db().store.delete("trip_sessions/s1");
    makeBuffersDue();
    await runFlush();
    expect(holder.sent).toEqual([]);
  });
});

describe("item 41: flushPlateFoundNotifyBuffers re-checks the game before any name leaves", () => {
  it("control: a due buffer on a still-started game is sent", async () => {
    seedTrip("started");
    await fireFind();
    makeBuffersDue();
    await runFlush();
    expect(holder.sent).toHaveLength(1);
    expect(holder.sent[0]!.body).toBe("KidUser found US-CA");
    expect(bufferPaths()).toEqual([]);
  });

  it("a game that ended inside the coalesce window: dropped silently, buffer deleted", async () => {
    seedTrip("started");
    await fireFind();
    setGameState("ended");
    makeBuffersDue();
    await runFlush();
    expect(holder.sent).toEqual([]);
    expect(bufferPaths()).toEqual([]);
  });

  it("fails closed when the game document is gone at flush time", async () => {
    seedTrip("started");
    await fireFind();
    db().store.delete("trip_sessions/s1/games/g1");
    makeBuffersDue();
    await runFlush();
    expect(holder.sent).toEqual([]);
    expect(bufferPaths()).toEqual([]);
  });
});
