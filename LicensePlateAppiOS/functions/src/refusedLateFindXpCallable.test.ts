/**
 * SRS §3.1.1 item 27 — the CALLABLE `appendTripActivityEvent` really goes through
 * `appendGameplayEventPayingShownLateFindXp`.
 *
 * `refusedLateFindXp.test.ts` pins the payment by calling the helper directly, so it stays green
 * if a later merge puts the callable back on the bare `resolveGameplayAppendTransaction`: the
 * phone would still get the same refusal and no late find would ever be paid. This file runs the
 * callable itself and expects BOTH the refusal the phone gets today and the shown find XP paid
 * into `user_progression/{uid}` with its `xp_grants` rows.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const DAY = 24 * 60 * 60;
const GAME_STARTED_SEC = 1_786_700_000; // 2026-08-14T09:33:20Z
const GAME_ENDED_SEC = GAME_STARTED_SEC + 4 * 60 * 60;

/** The callable module captures `admin.firestore()` at import, so the fake lives here. */
const h = vi.hoisted(() => ({ db: undefined as any, nowSec: 0 }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  h.db = new FakeFirestore();
  const ts = (seconds: number, nanoseconds = 0) => ({
    seconds,
    nanoseconds,
    toMillis: () => seconds * 1000 + Math.round(nanoseconds / 1e6),
  });
  const firestore: any = () => h.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
    increment: (n: number) => ({ __increment__: n }),
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ts(Math.floor(ms / 1000), Math.round(ms % 1000) * 1e6),
    fromDate: (date: Date) => ts(Math.floor(date.getTime() / 1000)),
    now: () => ts(h.nowSec),
  };
  firestore.FieldPath = { documentId: () => "__documentId__" };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { PK, KIND_REGION_FOUND, MESSAGE_REPLAY_OUT_OF_WINDOW } from "./gameplayEventResolver";
import {
  baseRegionDiscoveryScopeKey,
  lifetimeUniqueRegionScopeKey,
  firstFindOfDayScopeKey,
  XP_AMOUNTS,
} from "./progressionCore";
import { appendTripActivityEvent } from "./tripSessionCanonical";

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

const SESSION = "sess-late-find-callable";
const GAME = "game-late-find-callable";
const U_ME = "u-me";
const U_PEER = "u-peer";
const REGION = "US-CA";
const DEVICE_DAY = "2026-08-14";
const EVENT_ID = "evt-callable-after-end";

function db(): FakeFirestore {
  return h.db as FakeFirestore;
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
});

describe("SRS item 27 — appendTripActivityEvent pays the shown XP of a find refused as too late", () => {
  it("the callable refuses an out-of-window find exactly as before AND pays its shown find XP", async () => {
    db().seed(`trip_sessions/${SESSION}`, { createdBy: U_ME });
    for (const uid of [U_ME, U_PEER]) {
      db().seed(`trip_sessions/${SESSION}/members/${uid}`, {
        role: uid === U_ME ? "owner" : "member",
        joinedAt: { seconds: GAME_STARTED_SEC, nanoseconds: 0 },
      });
    }
    db().seed(`trip_sessions/${SESSION}/games/${GAME}`, {
      commonConfigDataBase64: Buffer.from(
        JSON.stringify({ gameMode: "competitive", lifecycleState: "ended" })
      ).toString("base64"),
      startedAt: { seconds: GAME_STARTED_SEC, nanoseconds: 0 },
      endedAt: { seconds: GAME_ENDED_SEC, nanoseconds: 0 },
    });
    h.nowSec = GAME_ENDED_SEC + DAY;

    const payload = {
      [PK.regionId]: REGION,
      [PK.gameInstanceId]: GAME,
      [PK.participantId]: U_ME,
      [PK.inputMethod]: "list",
      [PK.xpDayKey]: DEVICE_DAY,
    };

    const call = (appendTripActivityEvent as unknown as Runnable).run(
      {
        tripSessionId: SESSION,
        event: {
          id: EVENT_ID,
          sessionId: SESSION,
          kind: KIND_REGION_FOUND,
          timestamp: GAME_ENDED_SEC + 60,
          actorId: U_ME,
          payload,
        },
      },
      { auth: { uid: U_ME, token: { firebase: { sign_in_provider: "password" } } } }
    );

    // 1. The refusal the phone receives today is unchanged.
    await expect(call).rejects.toMatchObject({
      code: "failed-precondition",
      message: MESSAGE_REPLAY_OUT_OF_WINDOW,
    });

    // 2. The shown find XP is paid: base + new plate + first of the day, never the +5.
    const shownXp =
      XP_AMOUNTS.baseDiscoveryXp +
      XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp +
      XP_AMOUNTS.firstFindOfDayBonusXp;
    const prefix = `user_progression/${U_ME}/xp_grants/`;
    const grants = [...db().store.entries()]
      .filter(([path]) => path.startsWith(prefix))
      .map(([, data]) => data as Record<string, any>);
    expect(grants.map((g) => g.idempotencyKey).sort()).toEqual(
      [
        baseRegionDiscoveryScopeKey({ userId: U_ME, sessionId: SESSION, payload })!,
        lifetimeUniqueRegionScopeKey(U_ME, REGION),
        firstFindOfDayScopeKey(U_ME, DEVICE_DAY),
      ].sort()
    );
    expect(grants.reduce((sum, g) => sum + g.amount, 0)).toBe(shownXp);
    for (const g of grants) {
      expect(g.sourceId).toBe(EVENT_ID);
    }

    const progression = db().store.get(`user_progression/${U_ME}`) as Record<string, any>;
    expect(progression).toBeDefined();
    expect(progression.totalXp).toEqual({ __increment__: shownXp });
    expect(Object.keys(progression.appliedProgressionEvents)).toEqual([EVENT_ID]);

    // 3. The game itself is untouched.
    expect(
      [...db().store.keys()].filter((p) => p.startsWith(`trip_sessions/${SESSION}/activity_events/`))
    ).toEqual([]);
  });
});
