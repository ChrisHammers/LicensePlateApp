/**
 * §3.1.1 item 41 residual (b) — an ended trip stays ended.
 *
 * THE FINDING: `publishTripCanonicalState` wrote `canonicalStatus` straight from the status the
 * client sent. The trip owner's device republishes during play (game start/end, sync-queue
 * recovery), so a trip the SERVER ended — the FR-69 sweep ends a live trip when its owner
 * leaves the child's family (`endLiveTripSession`) — read live again as soon as that owner's
 * stale device published its old `active` state. Live is what the plate-found push checks.
 *
 * THE RULE: a terminal status (`ended`, `cancelled`) is never overwritten by a non-terminal one
 * from a client publish. The stale publish is IGNORED-AND-KEPT, not refused: the call still
 * succeeds, the games are still written, and the stored status, end time and ender stay as they
 * were. Refusing would buy nothing (every client caller swallows the error) and would cost the
 * game-doc half of the publish, which the sync queue's republish-then-hold recovery depends on.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
    increment: (n: number) => n,
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ({ toMillis: () => ms }),
    fromDate: (date: Date) => ({ toMillis: () => date.getTime() }),
  };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  publishTripCanonicalState,
  keepsStoredTerminalStatus,
} from "./tripSessionCanonical";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function context(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "password" } } } };
}

const TRIP = "trip-1";
const OWNER = "owner-uid";
const CREATED_AT = 1_700_000_000;
const STARTED_AT = 1_700_000_100;
const CLIENT_ENDED_AT = 1_700_000_900;
/** What `endLiveTripSession` stamps (a server timestamp; the fake keeps the sentinel). */
const SERVER_ENDED_AT = "__server_end__";
const SERVER_ENDED_BY = "system:fr69";

const GAME = {
  id: "game-1",
  definitionId: "licensePlate",
  sessionId: TRIP,
  startedAt: STARTED_AT,
  endedAt: null,
};

function publish(sessionOverrides: Record<string, unknown>, games: unknown[] = [GAME]) {
  return (publishTripCanonicalState as unknown as Runnable).run(
    {
      tripSessionId: TRIP,
      session: {
        id: TRIP,
        name: "Road trip",
        createdBy: OWNER,
        createdAt: CREATED_AT,
        startedAt: STARTED_AT,
        ...sessionOverrides,
      },
      games,
    },
    context(OWNER)
  );
}

/** The incoming wire fields a device sends for each status it may hold locally. */
function wireFor(status: string): Record<string, unknown> {
  const terminal = status === "ended" || status === "cancelled";
  return {
    status,
    endedAt: terminal ? CLIENT_ENDED_AT : null,
    endedBy: terminal ? OWNER : null,
  };
}

/** Seeds a stored session in `status`; terminal ones carry the server's end stamp. */
function seedStored(status: string | null) {
  if (status === null) return; // no session document yet: a genuine first publish
  const terminal = status === "ended" || status === "cancelled";
  db().seed(`trip_sessions/${TRIP}`, {
    name: "Road trip",
    createdBy: OWNER,
    canonicalStatus: status,
    canonicalEndedAt: terminal ? SERVER_ENDED_AT : null,
    canonicalEndedBy: terminal ? SERVER_ENDED_BY : null,
  });
  db().seed(`trip_sessions/${TRIP}/members/${OWNER}`, { role: "owner" });
}

function stored(): Record<string, unknown> | undefined {
  return db().store.get(`trip_sessions/${TRIP}`) as Record<string, unknown> | undefined;
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  vi.restoreAllMocks();
});

// ---------------------------------------------------------------------------
// The finding, reproduced
// ---------------------------------------------------------------------------

describe("item 41 (b): a stale owner device cannot switch a server-ended trip back to live", () => {
  it("a publish of 'active' after the FR-69 sweep ended the trip leaves it ended", async () => {
    seedStored("ended");

    await expect(publish(wireFor("active"))).resolves.toMatchObject({ success: true });

    expect(stored()).toMatchObject({
      canonicalStatus: "ended",
      canonicalEndedAt: SERVER_ENDED_AT,
      canonicalEndedBy: SERVER_ENDED_BY,
    });
  });

  it("the rest of the publish still lands: name, games and the version stamp", async () => {
    seedStored("ended");

    const result = (await publish({ ...wireFor("active"), name: "Renamed" })) as Record<
      string,
      unknown
    >;

    expect(result).toMatchObject({ success: true, keptStoredTerminalStatus: true });
    expect(stored()).toMatchObject({ name: "Renamed", canonicalStatus: "ended" });
    expect(db().store.get(`trip_sessions/${TRIP}/games/game-1`)).toMatchObject({
      definitionId: "licensePlate",
    });
  });

  it("is idempotent under retries: the same stale publish three times changes nothing more", async () => {
    seedStored("ended");

    for (let i = 0; i < 3; i += 1) {
      await expect(publish(wireFor("active"))).resolves.toMatchObject({ success: true });
    }

    expect(stored()).toMatchObject({
      canonicalStatus: "ended",
      canonicalEndedAt: SERVER_ENDED_AT,
      canonicalEndedBy: SERVER_ENDED_BY,
    });
  });

  it("a publish carrying no status, or an unknown one, cannot reopen an ended trip either", async () => {
    seedStored("ended");
    await publish({ status: undefined, endedAt: null, endedBy: null });
    expect(stored()?.canonicalStatus).toBe("ended");

    await publish({ status: "paused", endedAt: null, endedBy: null });
    expect(stored()?.canonicalStatus).toBe("ended");
  });

  it("a server end that commits after the early reads but before the session write still wins (decided inside the transaction)", async () => {
    // The stored doc reads 'active' when the callable starts. Just before the session write,
    // the FR-69 sweep's end commits — simulated by seeding the end as the transaction opens.
    // A decision taken from a read made earlier in the call would write 'active' over it.
    seedStored("active");
    const original = db().runTransaction.bind(db());
    vi.spyOn(db(), "runTransaction").mockImplementation(async (fn: any) => {
      seedStored("ended");
      return original(fn);
    });

    await expect(publish(wireFor("active"))).resolves.toMatchObject({ success: true });

    expect(stored()).toMatchObject({
      canonicalStatus: "ended",
      canonicalEndedAt: SERVER_ENDED_AT,
      canonicalEndedBy: SERVER_ENDED_BY,
    });
  });
});

// ---------------------------------------------------------------------------
// Every stored × incoming status pair
// ---------------------------------------------------------------------------

const STORED: (string | null)[] = [null, "created", "active", "ended", "cancelled"];
const INCOMING = ["created", "active", "ended", "cancelled"];
const TERMINAL = new Set(["ended", "cancelled"]);

describe("every stored × incoming status pair", () => {
  for (const from of STORED) {
    for (const to of INCOMING) {
      const kept = from !== null && TERMINAL.has(from) && !TERMINAL.has(to);
      const label = `${from ?? "(no document)"} → ${to}: ${kept ? `stays ${from}` : `becomes ${to}`}`;

      it(label, async () => {
        seedStored(from);

        const result = (await publish(wireFor(to))) as Record<string, unknown>;

        expect(result).toMatchObject({ success: true, keptStoredTerminalStatus: kept });
        if (kept) {
          expect(stored()).toMatchObject({
            canonicalStatus: from,
            canonicalEndedAt: SERVER_ENDED_AT,
            canonicalEndedBy: SERVER_ENDED_BY,
          });
        } else {
          // Legitimate transitions are written exactly as before: status, end time and ender
          // all come from the publish.
          expect(stored()?.canonicalStatus).toBe(to);
          expect(stored()?.canonicalEndedBy).toBe(TERMINAL.has(to) ? OWNER : null);
          expect(stored()?.canonicalEndedAt).toEqual(
            TERMINAL.has(to) ? expect.anything() : null
          );
          expect(stored()?.canonicalEndedAt).not.toBe(SERVER_ENDED_AT);
        }
      });
    }
  }
});

describe("keepsStoredTerminalStatus", () => {
  it("keeps only a terminal stored status against a non-terminal incoming one", () => {
    expect(keepsStoredTerminalStatus("ended", "active")).toBe(true);
    expect(keepsStoredTerminalStatus("ended", "created")).toBe(true);
    expect(keepsStoredTerminalStatus("cancelled", "active")).toBe(true);
    expect(keepsStoredTerminalStatus("cancelled", "created")).toBe(true);
    expect(keepsStoredTerminalStatus("ended", undefined)).toBe(true);
    expect(keepsStoredTerminalStatus("ended", "nonsense")).toBe(true);

    expect(keepsStoredTerminalStatus("ended", "ended")).toBe(false);
    expect(keepsStoredTerminalStatus("ended", "cancelled")).toBe(false);
    expect(keepsStoredTerminalStatus("cancelled", "ended")).toBe(false);
    expect(keepsStoredTerminalStatus("active", "created")).toBe(false);
    expect(keepsStoredTerminalStatus("active", "ended")).toBe(false);
    expect(keepsStoredTerminalStatus("created", "active")).toBe(false);
    expect(keepsStoredTerminalStatus(undefined, "active")).toBe(false);
  });
});
