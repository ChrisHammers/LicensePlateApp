/**
 * SRS §3.1.1 item 27, cases 1 and 2 — the server pays the find XP the phone already showed for a
 * find it refuses as too late.
 *
 * THE CASE: the device records a find while it believes the game is live and shows its XP at once
 * (base + new plate + first of the day; the +5 First Finder only after the server confirms). When
 * the find reaches the server it is refused for good: (1) its timestamp is outside the game's
 * played window — `replay outside game window` — or (2) a multiplayer game ended more than 14 days
 * ago — `replay horizon expired`. Nothing is written, so nothing was ever paid, and the shown XP
 * lived on that one device only (it drops on reinstall, sign-out or the other device).
 *
 * OWNER RULING 2026-11-16 ("a for case 1,2"): the server pays the FIND XP the device showed —
 * base + new plate + first of the day under the device's `xpDayKey`, never the +5 — while the find
 * still does not count in the game. PINNED here: the refusal the phone receives is unchanged, the
 * game gets no event, the payment is exactly-once per award (retry, second device), and a find the
 * phone never showed XP for (no device day stamp) is paid nothing.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const DAY = 24 * 60 * 60;
const GAME_STARTED_SEC = 1_786_700_000; // 2026-08-14T09:33:20Z
const GAME_ENDED_SEC = GAME_STARTED_SEC + 4 * 60 * 60;

/** The server's clock. Each test sets it. */
const h = vi.hoisted(() => ({ nowSec: 0 }));

vi.mock("firebase-admin", () => {
  const ts = (seconds: number, nanoseconds = 0) => ({ seconds, nanoseconds });
  const firestore: any = () => {
    throw new Error("these tests pass the Firestore instance explicitly");
  };
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    increment: (n: number) => ({ __increment__: n }),
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ts(Math.floor(ms / 1000), Math.round(ms % 1000) * 1e6),
    now: () => ts(h.nowSec),
  };
  return { default: { firestore }, firestore };
});

import type * as admin from "firebase-admin";
import { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  PK,
  KIND_REGION_FOUND,
  MESSAGE_GAME_NOT_STARTED,
  MESSAGE_REPLAY_OUT_OF_WINDOW,
  MESSAGE_REPLAY_HORIZON_EXPIRED,
} from "./gameplayEventResolver";
import {
  baseRegionDiscoveryScopeKey,
  lifetimeUniqueRegionScopeKey,
  firstFindOfDayScopeKey,
  XP_AMOUNTS,
} from "./progressionCore";
import { XP_GRANT_REASON } from "./xpGrantLedgerCore";
import { appendGameplayEventPayingShownLateFindXp } from "./refusedLateFindXp";

const SESSION = "sess-late-find";
const GAME = "game-late-find";
const U_ME = "u-me";
const U_PEER = "u-peer";
const REGION = "US-CA";
/** The DEVICE's day for the find (an evening in the Americas: not the UTC day of anything). */
const DEVICE_DAY = "2026-08-14";

const SHOWN_XP =
  XP_AMOUNTS.baseDiscoveryXp + XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp + XP_AMOUNTS.firstFindOfDayBonusXp;

describe("SRS item 27 (cases 1 and 2) — a find refused as too late is still paid the XP the phone showed", () => {
  let db: FakeFirestore;

  function seedTrip(opts: {
    players: "solo" | "multiplayer";
    gameMode: "competitive" | "collaborative";
    lifecycleState?: string;
  }) {
    db.seed(`trip_sessions/${SESSION}`, { createdBy: U_ME });
    const members = opts.players === "solo" ? [U_ME] : [U_ME, U_PEER];
    for (const uid of members) {
      db.seed(`trip_sessions/${SESSION}/members/${uid}`, {
        role: uid === U_ME ? "owner" : "member",
        joinedAt: { seconds: GAME_STARTED_SEC, nanoseconds: 0 },
      });
    }
    db.seed(`trip_sessions/${SESSION}/games/${GAME}`, {
      commonConfigDataBase64: Buffer.from(
        JSON.stringify({ gameMode: opts.gameMode, lifecycleState: opts.lifecycleState ?? "ended" })
      ).toString("base64"),
      startedAt: { seconds: GAME_STARTED_SEC, nanoseconds: 0 },
      endedAt: { seconds: GAME_ENDED_SEC, nanoseconds: 0 },
    });
  }

  function findPayload(extra: Record<string, string> = {}): Record<string, string> {
    return {
      [PK.regionId]: REGION,
      [PK.gameInstanceId]: GAME,
      [PK.participantId]: U_ME,
      [PK.inputMethod]: "list",
      [PK.xpDayKey]: DEVICE_DAY,
      ...extra,
    };
  }

  function submitFind(eventId: string, timestampSec: number, payload = findPayload()) {
    return appendGameplayEventPayingShownLateFindXp(
      db as unknown as admin.firestore.Firestore,
      SESSION,
      U_ME,
      { id: eventId, sessionId: SESSION, kind: KIND_REGION_FOUND, timestamp: timestampSec, actorId: U_ME, payload }
    );
  }

  /** The refusal exactly as the phone receives it today: `failed-precondition` + the message. */
  async function expectRefusal(promise: Promise<unknown>, message: string) {
    await expect(promise).rejects.toMatchObject({ code: "failed-precondition", message });
  }

  function progression(): Record<string, any> | undefined {
    return db.store.get(`user_progression/${U_ME}`) as Record<string, any> | undefined;
  }

  function grants(): Record<string, any>[] {
    const prefix = `user_progression/${U_ME}/xp_grants/`;
    return [...db.store.entries()]
      .filter(([path]) => path.startsWith(prefix))
      .map(([, data]) => data as Record<string, any>);
  }

  function expectShownFindXpPaid(eventId: string) {
    const rows = grants();
    expect(rows.map((g) => g.idempotencyKey).sort()).toEqual(
      [
        baseRegionDiscoveryScopeKey({ userId: U_ME, sessionId: SESSION, payload: findPayload() })!,
        lifetimeUniqueRegionScopeKey(U_ME, REGION),
        firstFindOfDayScopeKey(U_ME, DEVICE_DAY),
      ].sort()
    );
    expect(rows.some((g) => g.reason === XP_GRANT_REASON.COMPETITIVE_FIRST_FINDER)).toBe(false);
    expect(rows.reduce((sum, g) => sum + g.amount, 0)).toBe(SHOWN_XP);
    for (const g of rows) {
      expect(g.sourceType).toBe("activity_event");
      expect(g.sourceId).toBe(eventId);
      expect(g.sessionId).toBe(SESSION);
    }

    const p = progression()!;
    // `totalXp` moves by exactly what the grants hold, so `reconcileXpGrantLedger` still reads
    // `totalXpMatchesGrants`.
    expect(p.totalXp).toEqual({ __increment__: SHOWN_XP });
    expect(Object.keys(p.appliedProgressionScopes).sort()).toEqual(rows.map((g) => g.idempotencyKey).sort());
    // The phone retires its own rows for this find on the event id (LedgerPendingXpTotals, join 1)
    // in the same snapshot that the payment lands in `totalXp`, so its total does not move.
    expect(Object.keys(p.appliedProgressionEvents)).toEqual([eventId]);
    // The phone stops counting this find locally once its id is stamped, so the server count
    // carries it (with the base award) and the shown find count does not drop.
    expect(p.acceptedRegionFindCount).toEqual({ __increment__: 1 });
  }

  /** The game is untouched: no find, no rejection, nothing for any device to pull. */
  function expectGameUntouched() {
    const events = [...db.store.keys()].filter((p) => p.startsWith(`trip_sessions/${SESSION}/activity_events/`));
    expect(events).toEqual([]);
  }

  beforeEach(() => {
    db = new FakeFirestore();
  });

  for (const players of ["solo", "multiplayer"] as const) {
    for (const gameMode of ["competitive", "collaborative"] as const) {
      it(`case 1, ${players} ${gameMode}: a find timed after the game ended is refused AND paid the shown XP`, async () => {
        seedTrip({ players, gameMode });
        h.nowSec = GAME_ENDED_SEC + DAY;

        await expectRefusal(submitFind("evt-after-end", GAME_ENDED_SEC + 60), MESSAGE_REPLAY_OUT_OF_WINDOW);

        expectShownFindXpPaid("evt-after-end");
        expectGameUntouched();
      });
    }
  }

  it("case 1: a find timed before the game started is refused AND paid the shown XP", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    h.nowSec = GAME_ENDED_SEC + DAY;

    await expectRefusal(submitFind("evt-before-start", GAME_STARTED_SEC - 60), MESSAGE_REPLAY_OUT_OF_WINDOW);

    expectShownFindXpPaid("evt-before-start");
    expectGameUntouched();
  });

  it("case 2: an in-window find arriving past the 14-day limit is refused AND paid the shown XP", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    h.nowSec = GAME_ENDED_SEC + 14 * DAY + 1;

    await expectRefusal(submitFind("evt-day-15", GAME_ENDED_SEC - 60), MESSAGE_REPLAY_HORIZON_EXPIRED);

    expectShownFindXpPaid("evt-day-15");
    expectGameUntouched();
  });

  it("a replay of the same refused find pays nothing more and writes nothing", async () => {
    seedTrip({ players: "multiplayer", gameMode: "collaborative" });
    h.nowSec = GAME_ENDED_SEC + 14 * DAY + 1;
    await expectRefusal(submitFind("evt-retry", GAME_ENDED_SEC - 60), MESSAGE_REPLAY_HORIZON_EXPIRED);
    const writesAfterFirst = db.writeCount;

    await expectRefusal(submitFind("evt-retry", GAME_ENDED_SEC - 60), MESSAGE_REPLAY_HORIZON_EXPIRED);

    expect(db.writeCount).toBe(writesAfterFirst);
    expectShownFindXpPaid("evt-retry");
  });

  it("the same plate refused again from a second device (new event id) pays no award twice", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    h.nowSec = GAME_ENDED_SEC + DAY;
    await expectRefusal(submitFind("evt-phone", GAME_ENDED_SEC + 60), MESSAGE_REPLAY_OUT_OF_WINDOW);
    const grantsAfterFirst = grants().length;

    await expectRefusal(submitFind("evt-tablet", GAME_ENDED_SEC + 120), MESSAGE_REPLAY_OUT_OF_WINDOW);

    expect(grants().length).toBe(grantsAfterFirst);
    expect(grants().reduce((sum, g) => sum + g.amount, 0)).toBe(SHOWN_XP);
    // The second device's rows retire on its own event id; no new XP moves.
    expect(Object.keys(progression()!.appliedProgressionEvents).sort()).toEqual(["evt-phone", "evt-tablet"]);
    expect(progression()!.totalXp).toEqual({ __increment__: SHOWN_XP });
    // The find is counted once, not once per device.
    expect(progression()!.acceptedRegionFindCount).toEqual({ __increment__: 1 });
  });

  it("an award already paid by an accepted find is not paid again (scope dedup)", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    h.nowSec = GAME_ENDED_SEC + DAY;
    // Same day, same plate already paid elsewhere: only the base award of THIS game is new.
    db.seed(`user_progression/${U_ME}`, {
      totalXp: XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp + XP_AMOUNTS.firstFindOfDayBonusXp,
      appliedProgressionScopes: {
        [lifetimeUniqueRegionScopeKey(U_ME, REGION)]: "earlier",
        [firstFindOfDayScopeKey(U_ME, DEVICE_DAY)]: "earlier",
      },
    });

    await expectRefusal(submitFind("evt-late", GAME_ENDED_SEC + 60), MESSAGE_REPLAY_OUT_OF_WINDOW);

    expect(grants().map((g) => g.reason)).toEqual([XP_GRANT_REASON.REGION_FOUND]);
    expect(progression()!.totalXp).toEqual({ __increment__: XP_AMOUNTS.baseDiscoveryXp });
    expect(progression()!.acceptedRegionFindCount).toEqual({ __increment__: 1 });
  });

  it("a find whose base award was already paid adds XP for the rest but does not count the find again", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    h.nowSec = GAME_ENDED_SEC + DAY;
    db.seed(`user_progression/${U_ME}`, {
      totalXp: XP_AMOUNTS.baseDiscoveryXp,
      acceptedRegionFindCount: 1,
      appliedProgressionScopes: {
        [baseRegionDiscoveryScopeKey({ userId: U_ME, sessionId: SESSION, payload: findPayload() })!]: "earlier",
      },
    });

    await expectRefusal(submitFind("evt-late-dup", GAME_ENDED_SEC + 60), MESSAGE_REPLAY_OUT_OF_WINDOW);

    // The merge leaves the seeded count as it was: no increment was written.
    expect(progression()!.acceptedRegionFindCount).toBe(1);
    expect(progression()!.totalXp).toEqual({
      __increment__: XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp + XP_AMOUNTS.firstFindOfDayBonusXp,
    });
  });

  it("when the payment fails the refusal is NOT delivered, nothing is written, and the retry pays then refuses", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    h.nowSec = GAME_ENDED_SEC + DAY;
    const realCollection = db.collection.bind(db);
    let failNext = true;
    const spy = vi.spyOn(db, "collection").mockImplementation((id: string) => {
      if (id === "user_progression" && failNext) {
        failNext = false;
        throw new Error("simulated Firestore outage");
      }
      return realCollection(id);
    });

    // The phone gets a transient error, not the permanent too-late refusal, so it sends the find again.
    const first = submitFind("evt-pay-fails", GAME_ENDED_SEC + 60);
    await expect(first).rejects.toThrow("simulated Firestore outage");
    expect(progression()).toBeUndefined();
    expect(grants()).toEqual([]);
    expectGameUntouched();

    await expectRefusal(submitFind("evt-pay-fails", GAME_ENDED_SEC + 60), MESSAGE_REPLAY_OUT_OF_WINDOW);

    expectShownFindXpPaid("evt-pay-fails");
    expectGameUntouched();
    spy.mockRestore();
  });

  it("a find the phone never showed XP for (no device day stamp) is refused and paid nothing", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    h.nowSec = GAME_ENDED_SEC + DAY;
    const unshown = findPayload();
    delete unshown[PK.xpDayKey];

    await expectRefusal(submitFind("evt-unshown", GAME_ENDED_SEC + 60, unshown), MESSAGE_REPLAY_OUT_OF_WINDOW);

    expect(progression()).toBeUndefined();
    expect(grants()).toEqual([]);
    expectGameUntouched();
  });

  it("a malformed device day stamp counts as never shown", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    h.nowSec = GAME_ENDED_SEC + DAY;

    await expectRefusal(
      submitFind("evt-bad-day", GAME_ENDED_SEC + 60, findPayload({ [PK.xpDayKey]: "14/08/2026" })),
      MESSAGE_REPLAY_OUT_OF_WINDOW
    );

    expect(progression()).toBeUndefined();
  });

  it("the `game not started` HOLD is not a verdict: nothing is paid (the find is retried and paid normally)", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive", lifecycleState: "created" });
    h.nowSec = GAME_STARTED_SEC + 60;

    await expectRefusal(submitFind("evt-held", GAME_STARTED_SEC + 30), MESSAGE_GAME_NOT_STARTED);

    expect(progression()).toBeUndefined();
  });

  it("other refusals (case 4, not a member) stay unpaid, as ruled", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    db.store.delete(`trip_sessions/${SESSION}/members/${U_ME}`);
    h.nowSec = GAME_ENDED_SEC + DAY;

    await expect(submitFind("evt-not-member", GAME_ENDED_SEC + 60)).rejects.toMatchObject({
      code: "permission-denied",
    });

    expect(progression()).toBeUndefined();
  });

  it("an in-window late replay is still ACCEPTED as before and paid by the ordinary trigger, not here", async () => {
    seedTrip({ players: "multiplayer", gameMode: "competitive" });
    h.nowSec = GAME_ENDED_SEC + DAY;

    const result = await submitFind("evt-in-window", GAME_ENDED_SEC - 60);

    expect(result).toMatchObject({ resolution: "accepted", lateReplay: true });
    expect(db.store.has(`trip_sessions/${SESSION}/activity_events/evt-in-window`)).toBe(true);
    expect(progression()).toBeUndefined();
  });
});
