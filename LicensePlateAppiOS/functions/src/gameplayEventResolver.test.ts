import { describe, it, expect, beforeEach, vi } from "vitest";

// Only the transaction suite at the end of this file needs the mock (same shape as
// gameEndedMemberStamp.test.ts). The pure-function suites above it use `admin` as a type only.
vi.mock("firebase-admin", () => {
  const ts = (seconds: number, nanoseconds = 0) => ({ seconds, nanoseconds });
  const firestore: any = () => {
    throw new Error("these tests pass the Firestore instance explicitly");
  };
  firestore.FieldValue = { serverTimestamp: () => "__serverTimestamp__" };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ts(Math.floor(ms / 1000), Math.round(ms % 1000) * 1e6),
    now: () => ts(1_800_000_000),
  };
  return { default: { firestore }, firestore };
});

import * as admin from "firebase-admin";
import { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  evaluateDiscoverySubmission,
  replayDiscoveriesFromDocs,
  resolveGameplayAppendTransaction,
  PK,
  KIND_REGION_FOUND,
  KIND_REGION_REMOVED,
  KIND_DISCOVERY_REJECTED,
  KIND_GAME_STARTED,
  KIND_GAME_ENDED,
  KIND_GAME_COMPLETED,
  KIND_PARTICIPANT_LEFT,
  KIND_PARTICIPANT_INVITED,
  KIND_PARTICIPANT_JOINED,
  REJECTION_SUPERSEDED_BY_EARLIER_TIMESTAMP,
} from "./gameplayEventResolver";
import { KIND_TRIP_STARTED } from "./payloadKeys";

/** Plain shape compatible with replay (avoids firebase-admin init in vitest). */
function mockTs(seconds: number): admin.firestore.Timestamp {
  return { seconds, nanoseconds: 0 } as admin.firestore.Timestamp;
}

function mockDoc(
  id: string,
  kind: string,
  seconds: number,
  payload: Record<string, string>
): admin.firestore.QueryDocumentSnapshot {
  const ts = mockTs(seconds);
  return {
    id,
    data: () => ({
      kind,
      timestamp: ts,
      actorId: payload.participantId || null,
      payload,
    }),
  } as admin.firestore.QueryDocumentSnapshot;
}

describe("evaluateDiscoverySubmission", () => {
  const existingOther = [
    {
      id: "a",
      gameInstanceId: "g1",
      participantId: "u1",
      targetId: "r1",
      discoveredAt: mockTs(100),
      inputMethod: "list",
      serverCommittedAtSec: 0,
    },
  ];

  it("empty target is new_credit", () => {
    expect(evaluateDiscoverySubmission("competitive", "multiplayer", [], "u2")).toBe("new_credit");
  });

  it("same participant is personal_duplicate", () => {
    expect(evaluateDiscoverySubmission("competitive", "multiplayer", existingOther, "u1")).toBe("personal_duplicate");
  });

  it("competitive other participant is rejected_duplicate", () => {
    expect(evaluateDiscoverySubmission("competitive", "multiplayer", existingOther, "u2")).toBe("rejected_duplicate");
  });

  it("collaborative other participant is shared_duplicate", () => {
    expect(evaluateDiscoverySubmission("collaborative", "multiplayer", existingOther, "u2")).toBe("shared_duplicate");
  });

  it("solo other participant is rejected_invalid_participant", () => {
    expect(evaluateDiscoverySubmission("competitive", "solo", existingOther, "u2")).toBe("rejected_invalid_participant");
  });
});

describe("trip lifecycle event kind constants", () => {
  it("uses stable strings for server-only invite/join activity kinds", () => {
    expect(KIND_PARTICIPANT_INVITED).toBe("participant_invited");
    expect(KIND_PARTICIPANT_JOINED).toBe("participant_joined");
  });
});

describe("replayDiscoveriesFromDocs", () => {
  const gid = "550e8400-e29b-41d4-a716-446655440000";

  it("tracks two collaborative finders on same target", () => {
    const docs = [
      mockDoc("e1", KIND_REGION_FOUND, 1, {
        gameInstanceId: gid,
        regionId: "CA",
        participantId: "u1",
        inputMethod: "list",
      }),
      mockDoc("e2", KIND_REGION_FOUND, 2, {
        gameInstanceId: gid,
        regionId: "CA",
        participantId: "u2",
        inputMethod: "list",
      }),
    ];
    const buckets = replayDiscoveriesFromDocs(docs, gid);
    const key = `${gid}|CA`;
    expect(buckets.get(key)?.length).toBe(2);
  });

  it("partial region_removed removes one discovery", () => {
    const docs = [
      mockDoc("e1", KIND_REGION_FOUND, 1, {
        gameInstanceId: gid,
        regionId: "CA",
        participantId: "u1",
        inputMethod: "list",
      }),
      mockDoc("e2", KIND_REGION_FOUND, 2, {
        gameInstanceId: gid,
        regionId: "CA",
        participantId: "u2",
        inputMethod: "list",
      }),
      mockDoc("rm", KIND_REGION_REMOVED, 3, {
        gameInstanceId: gid,
        regionId: "CA",
        removedDiscoveryEventId: "e2",
      }),
    ];
    const buckets = replayDiscoveriesFromDocs(docs, gid);
    const key = `${gid}|CA`;
    expect(buckets.get(key)?.map((d) => d.id)).toEqual(["e1"]);
  });

  it("supersede rejection removes later region_found by id (timestamp-first)", () => {
    const docs = [
      mockDoc("early", KIND_REGION_FOUND, 100, {
        gameInstanceId: gid,
        regionId: "CA",
        participantId: "u1",
        inputMethod: "list",
        serverCommittedAt: "2000",
      }),
      mockDoc("late", KIND_REGION_FOUND, 200, {
        gameInstanceId: gid,
        regionId: "CA",
        participantId: "u2",
        inputMethod: "list",
        serverCommittedAt: "1000",
      }),
      mockDoc("suprej", KIND_DISCOVERY_REJECTED, 300, {
        gameInstanceId: gid,
        regionId: "CA",
        participantId: "u2",
        rejectionReason: REJECTION_SUPERSEDED_BY_EARLIER_TIMESTAMP,
        supersededRegionFoundEventId: "late",
        firstFinderParticipantId: "u1",
        firstFinderEventId: "early",
        firstFinderDiscoveredAt: "100",
        clientAttemptEventId: "late",
      }),
    ];
    const buckets = replayDiscoveriesFromDocs(docs, gid);
    const key = `${gid}|CA`;
    expect(buckets.get(key)?.length).toBe(1);
    expect(buckets.get(key)?.[0]?.participantId).toBe("u1");
  });
});

// MARK: - An event id that already exists is never rewritten

/**
 * An event is written once. An upload under an id that is already stored ends in one of two
 * ways only: the identical re-send is answered as accepted and writes nothing; everything
 * else is refused with `already-exists` and the stored event stays exactly as it was.
 */
describe("an event id that already exists is never rewritten", () => {
  const SESSION = "sess-reuse";
  const GAME = "game-reuse";
  const FINDER = "u-finder";
  const OTHER = "u-other";
  const FIND_ID = "find-1";
  const FIND_TIME = 1_700_000_100;
  const eventPath = (eventId: string) => `trip_sessions/${SESSION}/activity_events/${eventId}`;

  let db: FakeFirestore;

  function seedTrip(gameMode: "competitive" | "collaborative" = "competitive") {
    db.seed(`trip_sessions/${SESSION}`, { createdBy: FINDER });
    for (const uid of [FINDER, OTHER]) {
      db.seed(`trip_sessions/${SESSION}/members/${uid}`, {
        role: uid === FINDER ? "owner" : "member",
        joinedAt: { seconds: 1_700_000_000, nanoseconds: 0 },
      });
      db.seed(`users/${uid}`, { isChildAccount: false });
    }
    db.seed(`trip_sessions/${SESSION}/games/${GAME}`, {
      commonConfigDataBase64: Buffer.from(
        JSON.stringify({ gameMode, lifecycleState: "started" })
      ).toString("base64"),
      startedAt: { seconds: 1_700_000_000, nanoseconds: 0 },
    });
  }

  function append(
    userId: string,
    kind: string,
    payload: Record<string, string>,
    options: { eventId?: string; timestamp?: number } = {}
  ) {
    return resolveGameplayAppendTransaction(
      db as unknown as admin.firestore.Firestore,
      SESSION,
      userId,
      {
        id: options.eventId ?? FIND_ID,
        sessionId: SESSION,
        kind,
        timestamp: options.timestamp ?? FIND_TIME + 60,
        actorId: userId,
        payload,
      }
    );
  }

  function findPayload(userId: string, regionId: string): Record<string, string> {
    return {
      [PK.regionId]: regionId,
      [PK.gameInstanceId]: GAME,
      [PK.participantId]: userId,
      [PK.inputMethod]: "manual",
      [PK.xpDayKey]: "2026-12-20",
      [PK.locationLatitude]: "37.775",
      [PK.locationLongitude]: "-122.419",
      [PK.locationTimestamp]: "1700000100",
    };
  }

  /** The finder's find, stored through the resolver itself. Returns the stored document as text. */
  async function storeFindOfFinder(): Promise<string> {
    const result = await append(FINDER, KIND_REGION_FOUND, findPayload(FINDER, "CA"), {
      timestamp: FIND_TIME,
    });
    expect(result.resolution).toBe("accepted");
    return stored(FIND_ID);
  }

  function stored(eventId: string): string {
    return JSON.stringify(db.store.get(eventPath(eventId)));
  }

  /** Ids of the stored events whose actor is this user. */
  async function eventIdsByActor(userId: string): Promise<string[]> {
    const snapshot = await db.collectionGroup("activity_events").where("actorId", "==", userId).get();
    return snapshot.docs.map((doc) => doc.id);
  }

  beforeEach(() => {
    db = new FakeFirestore();
  });

  const otherClientKinds: Array<[string, Record<string, string>]> = [
    [KIND_GAME_STARTED, { [PK.gameInstanceId]: GAME }],
    [KIND_GAME_ENDED, { [PK.gameInstanceId]: GAME }],
    [KIND_GAME_COMPLETED, { [PK.gameInstanceId]: GAME }],
    [
      KIND_DISCOVERY_REJECTED,
      {
        [PK.gameInstanceId]: GAME,
        [PK.participantId]: OTHER,
        [PK.rejectionReason]: "rejected_invalid_participant",
      },
    ],
    [KIND_PARTICIPANT_LEFT, { [PK.participantId]: OTHER }],
    [KIND_TRIP_STARTED, {}],
  ];

  it.each(otherClientKinds)(
    "another member re-using the id of a stored find as %s is refused, the find is unchanged",
    async (kind, payload) => {
      seedTrip();
      const before = await storeFindOfFinder();

      await expect(append(OTHER, kind, payload)).rejects.toMatchObject({ code: "already-exists" });

      expect(stored(FIND_ID)).toBe(before);
      expect(await eventIdsByActor(FINDER)).toEqual([FIND_ID]);
      expect(await eventIdsByActor(OTHER)).toEqual([]);
      // The refusal comes before any other write of the transaction (participant_left).
      expect(db.store.has(`trip_sessions/${SESSION}/members/${OTHER}`)).toBe(true);
    }
  );

  it("another member re-using the id as a removal of their OWN find is refused, both finds stay", async () => {
    seedTrip();
    const before = await storeFindOfFinder();
    await append(OTHER, KIND_REGION_FOUND, findPayload(OTHER, "NY"), {
      eventId: "find-2",
      timestamp: FIND_TIME + 10,
    });
    const otherFindBefore = stored("find-2");

    await expect(
      append(OTHER, KIND_REGION_REMOVED, {
        [PK.gameInstanceId]: GAME,
        [PK.regionId]: "NY",
        [PK.removedDiscoveryEventId]: "find-2",
      })
    ).rejects.toMatchObject({ code: "already-exists" });

    expect(stored(FIND_ID)).toBe(before);
    expect(stored("find-2")).toBe(otherFindBefore);
  });

  it("the finder re-using their own id with another kind is refused as well", async () => {
    seedTrip();
    const before = await storeFindOfFinder();

    await expect(
      append(FINDER, KIND_GAME_STARTED, { [PK.gameInstanceId]: GAME })
    ).rejects.toMatchObject({ code: "already-exists" });

    expect(stored(FIND_ID)).toBe(before);
  });

  it("an event the server wrote is not rewritten by an upload under its id", async () => {
    seedTrip();
    const serverEventId = "srvrej_sup_find-9";
    db.seed(eventPath(serverEventId), {
      sessionId: SESSION,
      kind: KIND_DISCOVERY_REJECTED,
      timestamp: { seconds: FIND_TIME, nanoseconds: 0 },
      actorId: OTHER,
      payload: {
        [PK.regionId]: "CA",
        [PK.gameInstanceId]: GAME,
        [PK.participantId]: OTHER,
        [PK.rejectionReason]: REJECTION_SUPERSEDED_BY_EARLIER_TIMESTAMP,
        [PK.supersededRegionFoundEventId]: "find-9",
      },
    });
    const before = stored(serverEventId);

    await expect(
      append(OTHER, KIND_GAME_STARTED, { [PK.gameInstanceId]: GAME }, { eventId: serverEventId })
    ).rejects.toMatchObject({ code: "already-exists" });

    expect(stored(serverEventId)).toBe(before);
  });

  it("a stored event whose session field differs is not rewritten either", async () => {
    seedTrip();
    db.seed(eventPath("odd-1"), {
      sessionId: "another-session",
      kind: KIND_REGION_FOUND,
      timestamp: { seconds: FIND_TIME, nanoseconds: 0 },
      actorId: OTHER,
      payload: findPayload(OTHER, "TX"),
    });
    const before = stored("odd-1");

    await expect(
      append(FINDER, KIND_REGION_FOUND, findPayload(FINDER, "NV"), { eventId: "odd-1" })
    ).rejects.toMatchObject({ code: "already-exists" });

    expect(stored("odd-1")).toBe(before);
  });

  it("the identical re-send of a stored find is still accepted and writes nothing", async () => {
    seedTrip();
    const before = await storeFindOfFinder();
    const writesBefore = db.writeCount;

    const retry = await append(FINDER, KIND_REGION_FOUND, findPayload(FINDER, "CA"), {
      timestamp: FIND_TIME,
    });

    expect(retry).toMatchObject({ success: true, resolution: "accepted", appliedEventId: FIND_ID });
    expect(stored(FIND_ID)).toBe(before);
    expect(db.writeCount).toBe(writesBefore);
  });

  it("a new id of the other member is stored as before", async () => {
    seedTrip();
    await storeFindOfFinder();

    const result = await append(OTHER, KIND_GAME_STARTED, { [PK.gameInstanceId]: GAME }, {
      eventId: "gs-1",
    });

    expect(result).toEqual({ success: true, resolution: "passthrough", appliedEventId: "gs-1" });
    expect(await eventIdsByActor(OTHER)).toEqual(["gs-1"]);
  });
});
