/**
 * SRS L32 (pc10, owner 2026-12-11) — "Trip victory" is decided per game.
 *
 * The resolver stamps every accepted `game_ended` with `membersAtGameEnd`: how many people were
 * trip members when the server accepted the end, read in the same transaction. `progressionCore`
 * reads the stamp at trip end (see `progressionCore.test.ts`, "pc10 Trip victory is decided per
 * game"). The stamp is server-owned: a client value is stripped, and a retry stays idempotent.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const h = vi.hoisted(() => ({ nowSec: 1_800_000_000 }));

vi.mock("firebase-admin", () => {
  const ts = (seconds: number, nanoseconds = 0) => ({ seconds, nanoseconds });
  const firestore: any = () => {
    throw new Error("these tests pass the Firestore instance explicitly");
  };
  firestore.FieldValue = { serverTimestamp: () => "__serverTimestamp__" };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ts(Math.floor(ms / 1000), Math.round(ms % 1000) * 1e6),
    now: () => ts(h.nowSec),
  };
  return { default: { firestore }, firestore };
});

import type * as admin from "firebase-admin";
import { FakeFirestore } from "./testSupport/fakeFirestore";
import { resolveGameplayAppendTransaction, PK } from "./gameplayEventResolver";
import { KIND_GAME_ENDED, SERVER_STAMPED_PAYLOAD_KEYS, sanitizeIncomingEventPayload } from "./payloadKeys";

const SESSION = "sess-pc10";
const GAME = "game-pc10";

describe("pc10 — the server stamps the members on each game end", () => {
  let db: FakeFirestore;

  function seedTrip(members: string[]) {
    db.seed(`trip_sessions/${SESSION}`, { createdBy: members[0] });
    for (const uid of members) {
      db.seed(`trip_sessions/${SESSION}/members/${uid}`, {
        role: uid === members[0] ? "owner" : "member",
        joinedAt: { seconds: 1_700_000_000, nanoseconds: 0 },
      });
    }
    db.seed(`trip_sessions/${SESSION}/games/${GAME}`, {
      commonConfigDataBase64: Buffer.from(
        JSON.stringify({ gameMode: "competitive", lifecycleState: "ended" })
      ).toString("base64"),
      startedAt: { seconds: 1_700_000_000, nanoseconds: 0 },
      endedAt: { seconds: 1_700_000_500, nanoseconds: 0 },
    });
  }

  function endGame(userId: string, payload: Record<string, string>, eventId = "ge-1") {
    return resolveGameplayAppendTransaction(
      db as unknown as admin.firestore.Firestore,
      SESSION,
      userId,
      {
        id: eventId,
        sessionId: SESSION,
        kind: KIND_GAME_ENDED,
        timestamp: 1_700_000_500,
        actorId: userId,
        payload,
      }
    );
  }

  function storedPayload(eventId = "ge-1"): Record<string, string> {
    const doc = db.store.get(`trip_sessions/${SESSION}/activity_events/${eventId}`);
    return (doc?.payload ?? {}) as Record<string, string>;
  }

  beforeEach(() => {
    db = new FakeFirestore();
  });

  it("the game is Competitive and played alone: the end is stamped with one member", async () => {
    seedTrip(["u1"]);
    const result = await endGame("u1", { [PK.gameInstanceId]: GAME });
    expect(result.success).toBe(true);
    expect(storedPayload()).toEqual({ [PK.gameInstanceId]: GAME, [PK.membersAtGameEnd]: "1" });
  });

  it("two members at game end: the end is stamped with two", async () => {
    seedTrip(["u1", "u2"]);
    await endGame("u1", { [PK.gameInstanceId]: GAME });
    expect(storedPayload()[PK.membersAtGameEnd]).toBe("2");
  });

  it("a client cannot send its own count: the stamp is the server's", async () => {
    seedTrip(["u1"]);
    await endGame("u1", { [PK.gameInstanceId]: GAME, [PK.membersAtGameEnd]: "5" });
    expect(storedPayload()[PK.membersAtGameEnd]).toBe("1");
    expect(SERVER_STAMPED_PAYLOAD_KEYS).toContain(PK.membersAtGameEnd);
    expect(
      sanitizeIncomingEventPayload({
        kind: KIND_GAME_ENDED,
        payload: { [PK.gameInstanceId]: GAME, [PK.membersAtGameEnd]: "5" },
        actorIsChild: false,
      })
    ).toEqual({ [PK.gameInstanceId]: GAME });
  });

  it("a retry of the same end is accepted and keeps the first stamp", async () => {
    seedTrip(["u1", "u2"]);
    await endGame("u1", { [PK.gameInstanceId]: GAME });
    // u2 leaves before the retry arrives: the stored end keeps the count of its own moment.
    db.store.delete(`trip_sessions/${SESSION}/members/u2`);
    const retry = await endGame("u1", { [PK.gameInstanceId]: GAME });
    expect(retry.success).toBe(true);
    expect(storedPayload()[PK.membersAtGameEnd]).toBe("2");
  });

  // pc12 locks: the resolver still accepts and stores a LATER end of an already-ended game,
  // exactly as before; only the XP trigger treats it as a later end (progressionCore.ts,
  // `isLaterGameEndOfItsGame`). No new payload key is stamped.
  it("pc12 R1: a second device's end of an already-ended game is accepted and stored with its stamp", async () => {
    seedTrip(["u1", "u2"]);
    await endGame("u1", { [PK.gameInstanceId]: GAME }, "ge-1");
    const second = await endGame("u1", { [PK.gameInstanceId]: GAME }, "ge-2");
    expect(second).toEqual({ success: true, resolution: "passthrough", appliedEventId: "ge-2" });
    expect(storedPayload("ge-2")).toEqual({ [PK.gameInstanceId]: GAME, [PK.membersAtGameEnd]: "2" });
  });

  it("pc12 R2: another member's later end is a success, never an error", async () => {
    seedTrip(["u1", "u2"]);
    await endGame("u1", { [PK.gameInstanceId]: GAME }, "ge-1");
    const later = await endGame("u2", { [PK.gameInstanceId]: GAME }, "ge-2");
    expect(later).toEqual({ success: true, resolution: "passthrough", appliedEventId: "ge-2" });
    expect(storedPayload("ge-2")[PK.membersAtGameEnd]).toBe("2");
  });

  it("pc12 R3: a retry of that later end with the same id stays idempotent", async () => {
    seedTrip(["u1", "u2"]);
    await endGame("u1", { [PK.gameInstanceId]: GAME }, "ge-1");
    await endGame("u2", { [PK.gameInstanceId]: GAME }, "ge-2");
    const before = JSON.stringify(db.store.get(`trip_sessions/${SESSION}/activity_events/ge-2`));
    const retry = await endGame("u2", { [PK.gameInstanceId]: GAME }, "ge-2");
    expect(retry.success).toBe(true);
    expect(JSON.stringify(db.store.get(`trip_sessions/${SESSION}/activity_events/ge-2`))).toBe(before);
  });
});
