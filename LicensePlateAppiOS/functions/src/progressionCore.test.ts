import { describe, it, expect } from "vitest";
import * as admin from "firebase-admin";
import {
  KIND_REGION_FOUND,
  KIND_DISCOVERY_REJECTED,
  PK,
  REJECTION_SERVER_LATE_COMPETITIVE,
  REJECTION_INVALID_PARTICIPANT,
} from "./gameplayEventResolver";
import {
  baseRegionDiscoveryScopeKey,
  competitiveFirstPlaceParticipantIds,
  previewProgressionComponentsForActivityEvent,
  previewProgressionDeltasForActivityEvent,
  rankContributionsSwiftParity,
  XP_AMOUNTS,
  XP_PER_ACCEPTED_REGION_FOUND,
  XP_PER_COMPETITIVE_FIRST_FINDER_BONUS,
  XP_PER_COMPETITIVE_FIRST_PLACE_FINISH,
  KIND_GAME_ENDED,
  KIND_GAME_COMPLETED,
  KIND_TRIP_ENDED,
  payableMemberIds,
  isLaterGameEndOfItsGame,
} from "./progressionCore";
import { deletedUserTombstoneIdFor } from "./accountDeletionDeidentifyCore";
import { XP_GRANT_REASON } from "./xpGrantLedgerCore";

function mockTs(seconds: number): admin.firestore.Timestamp {
  return { seconds, nanoseconds: 0 } as admin.firestore.Timestamp;
}

function mockEventDoc(
  id: string,
  kind: string,
  seconds: number,
  payload: Record<string, string>,
  actorId?: string | null,
  /** When Firestore committed the document (`createTime`); defaults to the event timestamp. */
  commitSeconds?: number
): admin.firestore.QueryDocumentSnapshot {
  const ts = mockTs(seconds);
  return {
    id,
    createTime: mockTs(commitSeconds ?? seconds),
    data: () => ({
      kind,
      timestamp: ts,
      actorId: actorId ?? payload[PK.participantId] ?? null,
      payload,
    }),
  } as admin.firestore.QueryDocumentSnapshot;
}

function mockGameDoc(id: string, gameMode: string): admin.firestore.QueryDocumentSnapshot {
  const commonConfig = Buffer.from(JSON.stringify({ gameMode }), "utf8").toString("base64");
  return {
    id,
    data: () => ({
      commonConfigDataBase64: commonConfig,
      teamsDataBase64: null,
    }),
  } as admin.firestore.QueryDocumentSnapshot;
}

/** A `game_ended` as the server stores it, with its `membersAtGameEnd` stamp (SRS L32, pc10). */
function mockGameEndedDoc(
  id: string,
  seconds: number,
  gameInstanceId: string,
  membersAtGameEnd: number | null,
  actorId = "u1",
  commitSeconds?: number
): admin.firestore.QueryDocumentSnapshot {
  const payload: Record<string, string> = { [PK.gameInstanceId]: gameInstanceId };
  if (membersAtGameEnd !== null) payload[PK.membersAtGameEnd] = String(membersAtGameEnd);
  return mockEventDoc(id, KIND_GAME_ENDED, seconds, payload, actorId, commitSeconds);
}

describe("progressionCore", () => {
  const gid = "550e8400-e29b-41d4-a716-446655440001";

  it("rankContributionsSwiftParity ties share rank 1", () => {
    const ranked = rankContributionsSwiftParity([
      { participantId: "a", discoveryCount: 2, weightedScore: 10, firstFindCount: 1 },
      { participantId: "b", discoveryCount: 1, weightedScore: 10, firstFindCount: 2 },
      { participantId: "c", discoveryCount: 3, weightedScore: 8, firstFindCount: 0 },
    ]);
    expect(ranked.filter((r) => r.rank === 1).map((r) => r.participantId).sort()).toEqual(["a", "b"]);
  });

  it("competitiveFirstPlaceParticipantIds returns all rank-1", () => {
    const ids = competitiveFirstPlaceParticipantIds([
      { participantId: "x", discoveryCount: 0, weightedScore: 5, firstFindCount: 0 },
      { participantId: "y", discoveryCount: 0, weightedScore: 5, firstFindCount: 0 },
    ]);
    expect(ids.sort()).toEqual(["x", "y"]);
  });

  it("region_found collaborative awards base + lifetime unique", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_REGION_FOUND,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid, [PK.regionId]: "US-TX", [PK.participantId]: "u1", [PK.inputMethod]: "list" },
      memberUserIds: ["u1"],
      gameDocs: [mockGameDoc(gid, "collaborative")],
      activityEventDocs: [],
    });
    expect(d.u1).toEqual({
      totalXp: XP_AMOUNTS.baseDiscoveryXp + XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp,
      acceptedRegionFindCount: 1,
      competitiveFirstPlaceFinishes: 0,
      awardEverCompetitiveFirstPlace: false,
    });
  });

  it("region_found competitive awards base + first-finder + unique", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_REGION_FOUND,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid, [PK.regionId]: "US-TX", [PK.participantId]: "u1", [PK.inputMethod]: "list" },
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [],
    });
    expect(d.u1).toEqual({
      totalXp:
        XP_PER_ACCEPTED_REGION_FOUND +
        XP_PER_COMPETITIVE_FIRST_FINDER_BONUS +
        XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp,
      acceptedRegionFindCount: 1,
      competitiveFirstPlaceFinishes: 0,
      awardEverCompetitiveFirstPlace: false,
    });
  });

  it("region_found with xpDayKey adds first-of-day", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_REGION_FOUND,
      actorId: "u1",
      payload: {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-TX",
        [PK.participantId]: "u1",
        xpDayKey: "2026-08-06",
      },
      memberUserIds: ["u1"],
      gameDocs: [mockGameDoc(gid, "collaborative")],
      activityEventDocs: [],
    });
    expect(d.u1?.totalXp).toBe(
      XP_AMOUNTS.baseDiscoveryXp +
        XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp +
        XP_AMOUNTS.firstFindOfDayBonusXp
    );
  });

  it("late discovery_rejected awards base + unique without first-finder", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_DISCOVERY_REJECTED,
      actorId: "u2",
      payload: {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-TX",
        [PK.participantId]: "u2",
        [PK.rejectionReason]: REJECTION_SERVER_LATE_COMPETITIVE,
      },
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [],
    });
    expect(d.u2?.totalXp).toBe(
      XP_AMOUNTS.baseDiscoveryXp + XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp
    );
    expect(d.u2?.acceptedRegionFindCount).toBe(1);
  });

  it("server-authored invalid-participant discovery_rejected awards base + unique without first-finder", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_DISCOVERY_REJECTED,
      actorId: "u2",
      payload: {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-TX",
        [PK.participantId]: "u2",
        [PK.rejectionReason]: REJECTION_INVALID_PARTICIPANT,
        [PK.serverResolvedAt]: "1786755660",
      },
      memberUserIds: ["u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [],
    });
    expect(d.u2?.totalXp).toBe(
      XP_AMOUNTS.baseDiscoveryXp + XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp
    );
    expect(d.u2?.acceptedRegionFindCount).toBe(1);
  });

  it("client-authored invalid-participant discovery_rejected (no serverResolvedAt) awards nothing", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_DISCOVERY_REJECTED,
      actorId: "u2",
      payload: {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-TX",
        [PK.participantId]: "u2",
        [PK.rejectionReason]: REJECTION_INVALID_PARTICIPANT,
      },
      memberUserIds: ["u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [],
    });
    expect(d).toEqual({});
  });

  it("builds scoped key with user/session/game/region", () => {
    const key = baseRegionDiscoveryScopeKey({
      userId: "u1",
      sessionId: "trip-1",
      payload: {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-TX",
      },
    });
    expect(key).toBe(`xp_scope|v1|u1|trip-1|${gid}|US-TX|base_region_discovery`);
  });

  it("game_ended collaborative awards game-ended XP to all members", () => {
    const region = "US-CA";
    const events = [
      mockEventDoc("e1", KIND_REGION_FOUND, 1, {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: region,
        [PK.participantId]: "u1",
        [PK.inputMethod]: "list",
      }),
    ];
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid },
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "collaborative")],
      activityEventDocs: events,
    });
    expect(d.u1?.totalXp).toBe(XP_AMOUNTS.gameEndedBonusXp);
    expect(d.u2?.totalXp).toBe(XP_AMOUNTS.gameEndedBonusXp);
    expect(d.u1?.competitiveFirstPlaceFinishes).toBe(0);
  });

  it("game_ended competitive awards game-ended + place XP", () => {
    const events = [
      mockEventDoc("e1", KIND_REGION_FOUND, 1, {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-CA",
        [PK.participantId]: "u1",
        [PK.inputMethod]: "list",
      }),
      mockEventDoc("e2", KIND_REGION_FOUND, 2, {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-NV",
        [PK.participantId]: "u1",
        [PK.inputMethod]: "list",
      }),
      mockEventDoc("e3", KIND_REGION_FOUND, 3, {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-OR",
        [PK.participantId]: "u2",
        [PK.inputMethod]: "list",
      }),
    ];
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid },
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: events,
    });
    expect(d.u1?.competitiveFirstPlaceFinishes).toBe(1);
    expect(d.u1?.totalXp).toBe(
      XP_AMOUNTS.gameEndedBonusXp + XP_PER_COMPETITIVE_FIRST_PLACE_FINISH
    );
    expect(d.u1?.awardEverCompetitiveFirstPlace).toBe(true);
    expect(d.u2?.totalXp).toBe(
      XP_AMOUNTS.gameEndedBonusXp + XP_AMOUNTS.competitiveSecondPlaceFinishBonusXp
    );
    expect(d.u2?.competitiveFirstPlaceFinishes).toBe(0);
  });

  it("game_ended competitive tie awards both rank-1 place XP", () => {
    const events = [
      mockEventDoc("e1", KIND_REGION_FOUND, 1, {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-CA",
        [PK.participantId]: "u1",
        [PK.inputMethod]: "list",
      }),
      mockEventDoc("e2", KIND_REGION_FOUND, 2, {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-NV",
        [PK.participantId]: "u2",
        [PK.inputMethod]: "list",
      }),
    ];
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid },
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: events,
    });
    expect(d.u1?.competitiveFirstPlaceFinishes).toBe(1);
    expect(d.u2?.competitiveFirstPlaceFinishes).toBe(1);
    const expected =
      XP_AMOUNTS.gameEndedBonusXp + XP_PER_COMPETITIVE_FIRST_PLACE_FINISH;
    expect(d.u1?.totalXp).toBe(expected);
    expect(d.u2?.totalXp).toBe(expected);
  });

  it("game_completed awards full-clear XP to all members", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_GAME_COMPLETED,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid },
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "collaborative")],
      activityEventDocs: [],
    });
    expect(d.u1?.totalXp).toBe(XP_AMOUNTS.gameFullClearBonusXp);
    expect(d.u2?.totalXp).toBe(XP_AMOUNTS.gameFullClearBonusXp);
  });

  it("trip_ended stacks completion, participation, and competitive trip first", () => {
    const events = [
      mockEventDoc("e1", KIND_REGION_FOUND, 1, {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-CA",
        [PK.participantId]: "u1",
        [PK.inputMethod]: "list",
      }),
      mockGameEndedDoc("ge1", 2, gid, 2),
    ];
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_TRIP_ENDED,
      actorId: "u1",
      payload: {},
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: events,
      sessionId: "trip-1",
    });
    expect(d.u1?.totalXp).toBe(
      XP_AMOUNTS.tripEndedBonusXp +
        XP_AMOUNTS.tripParticipationBonusXp +
        XP_AMOUNTS.tripCompetitiveFirstPlaceBonusXp
    );
    expect(d.u2?.totalXp).toBe(XP_AMOUNTS.tripEndedBonusXp);
  });
});

/**
 * FR-28h — server-side competitive OUTCOME freeze.
 *
 * A `region_found` the server accepted into an already-ended game is stamped
 * `lateReplay`. It still earns its own per-find XP, but it may not move a PLACEMENT:
 * competitive standings are frozen at trip end. Both server placement paths are covered
 * here — `game_ended` (per-game podium) and `trip_ended` (trip competitive first).
 */
describe("progressionCore — FR-28h late replay outcome freeze", () => {
  const gid = "550e8400-e29b-41d4-a716-446655440077";

  function findDoc(
    id: string,
    seconds: number,
    participantId: string,
    regionId: string,
    late = false
  ): admin.firestore.QueryDocumentSnapshot {
    const payload: Record<string, string> = {
      [PK.gameInstanceId]: gid,
      [PK.regionId]: regionId,
      [PK.participantId]: participantId,
      [PK.inputMethod]: "list",
    };
    if (late) payload[PK.lateReplay] = "true";
    return mockEventDoc(id, KIND_REGION_FOUND, seconds, payload, participantId);
  }

  /**
   * u2's late finds are timestamped EARLIER and outnumber u1's on-time find, so without
   * the freeze they would take the podium outright.
   */
  it("game_ended: placement ignores late replays and keeps the on-time winner", () => {
    const gameEndedPayload = { [PK.gameInstanceId]: gid };
    const onTimeOnly = [findDoc("f1", 1500, "u1", "US-CA")];
    const withLate = [
      findDoc("b1", 1100, "u2", "US-TX", true),
      findDoc("b2", 1200, "u2", "US-OR", true),
      findDoc("f1", 1500, "u1", "US-CA"),
    ];

    const before = previewProgressionDeltasForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: gameEndedPayload,
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: onTimeOnly,
    });
    const after = previewProgressionDeltasForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: gameEndedPayload,
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: withLate,
    });

    expect(before.u1.competitiveFirstPlaceFinishes).toBe(1);
    expect(after.u1.competitiveFirstPlaceFinishes).toBe(1);
    expect(after.u2.competitiveFirstPlaceFinishes).toBe(0);
    expect(after.u1.totalXp).toBe(before.u1.totalXp);
    expect(after.u2.totalXp).toBe(before.u2.totalXp);
  });

  /** R8: an all-late game has no frozen result — everyone would tie at zero. */
  it("game_ended: placement is suppressed when EVERY find was a late replay", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid },
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [
        findDoc("b1", 1100, "u2", "US-TX", true),
        findDoc("b2", 1200, "u1", "US-OR", true),
      ],
    });

    expect(d.u1.competitiveFirstPlaceFinishes).toBe(0);
    expect(d.u2.competitiveFirstPlaceFinishes).toBe(0);
    expect(d.u1.totalXp).toBe(XP_AMOUNTS.gameEndedBonusXp);
    expect(d.u2.totalXp).toBe(XP_AMOUNTS.gameEndedBonusXp);
  });

  it("trip_ended: trip competitive first ignores late replays", () => {
    const tripEndedPayload = {};
    const withLate = [
      findDoc("b1", 1100, "u2", "US-TX", true),
      findDoc("b2", 1200, "u2", "US-OR", true),
      findDoc("f1", 1500, "u1", "US-CA"),
      mockGameEndedDoc("ge1", 1600, gid, 2),
    ];

    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_TRIP_ENDED,
      actorId: "u1",
      payload: tripEndedPayload,
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: withLate,
    });

    // u1 is the only outcome-eligible finder, so u1 takes trip first.
    expect(d.u1.totalXp).toBeGreaterThan(d.u2.totalXp);
    expect(d.u1.totalXp - d.u2.totalXp).toBe(XP_AMOUNTS.tripCompetitiveFirstPlaceBonusXp);
  });

  /** R8 at trip level: nothing eligible, so nobody takes trip competitive first. */
  it("trip_ended: trip competitive first is suppressed when every find was late", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_TRIP_ENDED,
      actorId: "u1",
      payload: {},
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [
        findDoc("b1", 1100, "u2", "US-TX", true),
        findDoc("b2", 1200, "u1", "US-OR", true),
        mockGameEndedDoc("ge1", 1600, gid, 2),
      ],
    });

    expect(d.u1.totalXp).toBe(d.u2.totalXp);
  });

  /** ui-refactor-parity: with no late replays nothing about placement changes. */
  it("ordinary competitive play is entirely unaffected", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid },
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [
        findDoc("b1", 1100, "u2", "US-TX"),
        findDoc("b2", 1200, "u2", "US-OR"),
        findDoc("f1", 1500, "u1", "US-CA"),
      ],
    });

    // u2 genuinely outscores u1 two to one and takes the podium.
    expect(d.u2.competitiveFirstPlaceFinishes).toBe(1);
    expect(d.u1.competitiveFirstPlaceFinishes).toBe(0);
  });
});

/**
 * SRS L32 (owner, 2026-12-05): in a Competitive game a placement, a win and "Trip victory" are
 * paid only when at least two people are trip members when the server handles the end event.
 * There is no plate condition. A player alone keeps "game ended" and their find XP.
 */
describe("progressionCore — L32 a Competitive game needs two trip members at game end", () => {
  const gid = "550e8400-e29b-41d4-a716-446655440032";

  function findDoc(id: string, seconds: number, participantId: string, regionId: string) {
    return mockEventDoc(
      id,
      KIND_REGION_FOUND,
      seconds,
      {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: regionId,
        [PK.participantId]: participantId,
        [PK.inputMethod]: "list",
      },
      participantId
    );
  }

  function gameEnded(memberUserIds: string[], events: admin.firestore.QueryDocumentSnapshot[]) {
    return previewProgressionDeltasForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: memberUserIds[0] ?? "u1",
      payload: { [PK.gameInstanceId]: gid },
      memberUserIds,
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: events,
    });
  }

  it("one member: no placement, no win, keeps game-ended XP", () => {
    const d = gameEnded(["u1"], [findDoc("e1", 1, "u1", "US-CA"), findDoc("e2", 2, "u1", "US-NV")]);
    expect(d.u1).toEqual({
      totalXp: XP_AMOUNTS.gameEndedBonusXp,
      acceptedRegionFindCount: 0,
      competitiveFirstPlaceFinishes: 0,
      awardEverCompetitiveFirstPlace: false,
    });
  });

  it("one member: the find XP of a Competitive game is unchanged", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_REGION_FOUND,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid, [PK.regionId]: "US-TX", [PK.participantId]: "u1", [PK.inputMethod]: "list" },
      memberUserIds: ["u1"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [],
    });
    expect(d.u1.totalXp).toBe(
      XP_PER_ACCEPTED_REGION_FOUND +
        XP_PER_COMPETITIVE_FIRST_FINDER_BONUS +
        XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp
    );
  });

  it("one member: trip end pays no Trip victory, keeps trip ended and participation", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_TRIP_ENDED,
      actorId: "u1",
      payload: {},
      memberUserIds: ["u1"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [findDoc("e1", 1, "u1", "US-CA"), mockGameEndedDoc("ge1", 2, gid, 1)],
      sessionId: "trip-1",
    });
    expect(d.u1.totalXp).toBe(XP_AMOUNTS.tripEndedBonusXp + XP_AMOUNTS.tripParticipationBonusXp);
  });

  it("two members where one found nothing: both get their place", () => {
    const d = gameEnded(["u1", "u2"], [findDoc("e1", 1, "u1", "US-CA")]);
    expect(d.u1.competitiveFirstPlaceFinishes).toBe(1);
    expect(d.u1.awardEverCompetitiveFirstPlace).toBe(true);
    expect(d.u1.totalXp).toBe(XP_AMOUNTS.gameEndedBonusXp + XP_PER_COMPETITIVE_FIRST_PLACE_FINISH);
    expect(d.u2.competitiveFirstPlaceFinishes).toBe(0);
    expect(d.u2.totalXp).toBe(
      XP_AMOUNTS.gameEndedBonusXp + XP_AMOUNTS.competitiveSecondPlaceFinishBonusXp
    );
  });

  it("two members where one found nothing: Trip victory goes to the finder", () => {
    const d = previewProgressionDeltasForActivityEvent({
      kind: KIND_TRIP_ENDED,
      actorId: "u1",
      payload: {},
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [findDoc("e1", 1, "u1", "US-CA"), mockGameEndedDoc("ge1", 2, gid, 2)],
      sessionId: "trip-1",
    });
    expect(d.u1.totalXp).toBe(
      XP_AMOUNTS.tripEndedBonusXp +
        XP_AMOUNTS.tripParticipationBonusXp +
        XP_AMOUNTS.tripCompetitiveFirstPlaceBonusXp
    );
    expect(d.u2.totalXp).toBe(XP_AMOUNTS.tripEndedBonusXp);
  });

  it("three members, one found nothing: first, second and third are paid", () => {
    const d = gameEnded(
      ["u1", "u2", "u3"],
      [findDoc("e1", 1, "u1", "US-CA"), findDoc("e2", 2, "u1", "US-NV"), findDoc("e3", 3, "u2", "US-OR")]
    );
    expect(d.u1.totalXp).toBe(XP_AMOUNTS.gameEndedBonusXp + XP_PER_COMPETITIVE_FIRST_PLACE_FINISH);
    expect(d.u1.competitiveFirstPlaceFinishes).toBe(1);
    expect(d.u2.totalXp).toBe(
      XP_AMOUNTS.gameEndedBonusXp + XP_AMOUNTS.competitiveSecondPlaceFinishBonusXp
    );
    expect(d.u3.totalXp).toBe(
      XP_AMOUNTS.gameEndedBonusXp + XP_AMOUNTS.competitiveThirdPlaceFinishBonusXp
    );
    expect(d.u2.competitiveFirstPlaceFinishes + d.u3.competitiveFirstPlaceFinishes).toBe(0);
  });

  it("a member who left before game end does not count", () => {
    // u2 found plates, then left: u2 is no longer in `members`, so u1 is alone at game end.
    const d = gameEnded(
      ["u1"],
      [findDoc("e1", 1, "u2", "US-CA"), findDoc("e2", 2, "u2", "US-NV"), findDoc("e3", 3, "u1", "US-OR")]
    );
    expect(d.u1.totalXp).toBe(XP_AMOUNTS.gameEndedBonusXp);
    expect(d.u1.competitiveFirstPlaceFinishes).toBe(0);
    expect(d.u1.awardEverCompetitiveFirstPlace).toBe(false);
    expect(d.u2).toBeUndefined();
  });

  it("handled twice: the same answer and the same scope keys (no double pay)", () => {
    const input = {
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: { [PK.gameInstanceId]: gid },
      memberUserIds: ["u1", "u2"],
      sessionId: "trip-1",
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: [findDoc("e1", 1, "u1", "US-CA")],
    };
    const first = previewProgressionComponentsForActivityEvent(input);
    const second = previewProgressionComponentsForActivityEvent(input);
    expect(second).toEqual(first);
    // The trigger skips a scope key it already applied, so a second run pays nothing new.
    const firstKeys = Object.values(first).flat().map((c) => c.scopeKey);
    expect(new Set(firstKeys).size).toBe(firstKeys.length);

    // A later run with one member left plans no place, so it neither pays nor changes
    // the place already paid; it plans only the same game-ended scope key again.
    const alone = previewProgressionComponentsForActivityEvent({ ...input, memberUserIds: ["u1"] });
    expect(alone.u1.map((c) => c.scopeKey)).toEqual(
      first.u1.filter((c) => c.reason === XP_GRANT_REASON.GAME_ENDED).map((c) => c.scopeKey)
    );
    expect(Object.values(alone).flat().every((c) => c.amount >= 0)).toBe(true);
  });
});

/**
 * SRS L32 (pc10, owner 2026-12-11): "Trip victory" is paid only when at least one Competitive
 * game of the trip had two or more trip members at THAT game's own end. The fact is the
 * server's `membersAtGameEnd` stamp on the game's `game_ended`, not the members at trip end.
 */
describe("progressionCore — pc10 Trip victory is decided per game", () => {
  const g1 = "550e8400-e29b-41d4-a716-4466554410a1";
  const g2 = "550e8400-e29b-41d4-a716-4466554410a2";

  function find(id: string, seconds: number, gameId: string, participantId: string, regionId: string) {
    return mockEventDoc(
      id,
      KIND_REGION_FOUND,
      seconds,
      {
        [PK.gameInstanceId]: gameId,
        [PK.regionId]: regionId,
        [PK.participantId]: participantId,
        [PK.inputMethod]: "list",
      },
      participantId
    );
  }

  function tripEndedDoc(seconds: number, commitSeconds?: number) {
    return mockEventDoc("te1", KIND_TRIP_ENDED, seconds, {}, "u1", commitSeconds);
  }

  function joinedDoc(seconds: number, uid: string) {
    return mockEventDoc(`join_${uid}`, "participant_joined", seconds, { [PK.participantId]: uid }, uid);
  }

  function tripEnd(
    memberUserIds: string[],
    gameDocs: admin.firestore.QueryDocumentSnapshot[],
    events: admin.firestore.QueryDocumentSnapshot[]
  ) {
    return previewProgressionComponentsForActivityEvent({
      kind: KIND_TRIP_ENDED,
      actorId: "u1",
      payload: {},
      memberUserIds,
      sessionId: "trip-pc10",
      eventId: "te1",
      gameDocs,
      activityEventDocs: events,
    });
  }

  function gameEnd(
    ge: admin.firestore.QueryDocumentSnapshot,
    memberUserIds: string[],
    gameDocs: admin.firestore.QueryDocumentSnapshot[],
    events: admin.firestore.QueryDocumentSnapshot[],
    eventId: string = ge.id
  ) {
    return previewProgressionComponentsForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: ge.data().payload,
      memberUserIds,
      sessionId: "trip-pc10",
      eventId,
      gameDocs,
      activityEventDocs: events,
    });
  }

  function tripVictoryWinners(components: ReturnType<typeof tripEnd>): string[] {
    return Object.entries(components)
      .filter(([, list]) => list.some((c) => c.reason === XP_GRANT_REASON.TRIP_COMPETITIVE_FIRST))
      .map(([uid]) => uid)
      .sort();
  }

  it("the game is Competitive and played alone, a second member joins later: no Trip victory", () => {
    // u1 plays a Competitive game alone and ends it (stamp 1). u2 joins, both play a
    // Collaborative game (stamp 2). The trip ends with two members.
    const components = tripEnd(
      ["u1", "u2"],
      [mockGameDoc(g1, "competitive"), mockGameDoc(g2, "collaborative")],
      [
        find("f1", 1, g1, "u1", "US-CA"),
        find("f2", 2, g1, "u1", "US-NV"),
        mockGameEndedDoc("ge1", 3, g1, 1),
        joinedDoc(4, "u2"),
        find("f3", 5, g2, "u2", "US-OR"),
        mockGameEndedDoc("ge2", 6, g2, 2),
        tripEndedDoc(7),
      ]
    );
    expect(tripVictoryWinners(components)).toEqual([]);
    // Trip ended and participation are untouched.
    expect(components.u1.map((c) => c.reason).sort()).toEqual(
      [XP_GRANT_REASON.TRIP_ENDED, XP_GRANT_REASON.TRIP_PARTICIPATION].sort()
    );
  });

  it("two members at game end, one leaves before the trip ends: Trip victory is still paid", () => {
    const components = tripEnd(
      ["u1"],
      [mockGameDoc(g1, "competitive")],
      [
        find("f1", 1, g1, "u1", "US-CA"),
        find("f2", 2, g1, "u1", "US-NV"),
        find("f3", 3, g1, "u2", "US-OR"),
        mockGameEndedDoc("ge1", 4, g1, 2),
        tripEndedDoc(6),
      ]
    );
    expect(tripVictoryWinners(components)).toEqual(["u1"]);
    expect(
      components.u1.find((c) => c.reason === XP_GRANT_REASON.TRIP_COMPETITIVE_FIRST)?.amount
    ).toBe(XP_AMOUNTS.tripCompetitiveFirstPlaceBonusXp);
  });

  it("two Competitive games, only the second had two members at its end: Trip victory is paid", () => {
    const components = tripEnd(
      ["u1", "u2"],
      [mockGameDoc(g1, "competitive"), mockGameDoc(g2, "competitive")],
      [
        find("f1", 1, g1, "u1", "US-CA"),
        mockGameEndedDoc("ge1", 2, g1, 1),
        find("f2", 3, g2, "u1", "US-NV"),
        find("f3", 4, g2, "u2", "US-OR"),
        find("f4", 5, g2, "u1", "US-TX"),
        mockGameEndedDoc("ge2", 6, g2, 2),
        tripEndedDoc(7),
      ]
    );
    expect(tripVictoryWinners(components)).toEqual(["u1"]);
  });

  it("two Competitive games, only the first had two members at its end: Trip victory is paid", () => {
    const components = tripEnd(
      ["u1"],
      [mockGameDoc(g1, "competitive"), mockGameDoc(g2, "competitive")],
      [
        find("f1", 1, g1, "u1", "US-CA"),
        find("f2", 2, g1, "u2", "US-OR"),
        find("f3", 3, g1, "u1", "US-TX"),
        mockGameEndedDoc("ge1", 4, g1, 2),
        find("f4", 5, g2, "u1", "US-NV"),
        mockGameEndedDoc("ge2", 6, g2, 1),
        tripEndedDoc(7),
      ]
    );
    expect(tripVictoryWinners(components)).toEqual(["u1"]);
  });

  it("a Collaborative-only trip never pays Trip victory, even with two members at every end", () => {
    const components = tripEnd(
      ["u1", "u2"],
      [mockGameDoc(g1, "collaborative"), mockGameDoc(g2, "collaborative")],
      [
        find("f1", 1, g1, "u1", "US-CA"),
        mockGameEndedDoc("ge1", 2, g1, 2),
        find("f2", 3, g2, "u2", "US-NV"),
        mockGameEndedDoc("ge2", 4, g2, 3),
        tripEndedDoc(5),
      ]
    );
    expect(tripVictoryWinners(components)).toEqual([]);
  });

  it("the game is Competitive but never reached the server as ended: no Trip victory", () => {
    // Two members at trip end, a Competitive game with finds, but no `game_ended` in the log.
    const components = tripEnd(
      ["u1", "u2"],
      [mockGameDoc(g1, "competitive")],
      [find("f1", 1, g1, "u1", "US-CA"), tripEndedDoc(2)]
    );
    expect(tripVictoryWinners(components)).toEqual([]);
  });

  it("a game end without the server stamp counts as fewer than two members", () => {
    const components = tripEnd(
      ["u1", "u2"],
      [mockGameDoc(g1, "competitive")],
      [find("f1", 1, g1, "u1", "US-CA"), mockGameEndedDoc("ge1", 2, g1, null), tripEndedDoc(3)]
    );
    expect(tripVictoryWinners(components)).toEqual([]);
  });

  it("offline end: the stamp decides, not the order of the event timestamps", () => {
    // The game ended offline at t=10 (device clock). It reached the server with two members,
    // although the join below carries a later server timestamp.
    const twoAtUpload = tripEnd(
      ["u1", "u2"],
      [mockGameDoc(g1, "competitive")],
      [
        find("f1", 1, g1, "u1", "US-CA"),
        mockGameEndedDoc("ge1", 10, g1, 2),
        joinedDoc(20, "u2"),
        tripEndedDoc(11),
      ]
    );
    expect(tripVictoryWinners(twoAtUpload)).toEqual(["u1"]);

    // The other way round: the join is timestamped before the end, but the server counted one
    // member when it accepted the end.
    const oneAtUpload = tripEnd(
      ["u1", "u2"],
      [mockGameDoc(g1, "competitive")],
      [
        joinedDoc(1, "u2"),
        find("f1", 2, g1, "u1", "US-CA"),
        mockGameEndedDoc("ge1", 10, g1, 1),
        tripEndedDoc(11),
      ]
    );
    expect(tripVictoryWinners(oneAtUpload)).toEqual([]);
  });

  it("replay: the trip end handled twice plans the same Trip victory scope key once", () => {
    const events = [
      find("f1", 1, g1, "u1", "US-CA"),
      mockGameEndedDoc("ge1", 2, g1, 2),
      tripEndedDoc(3),
    ];
    const first = tripEnd(["u1", "u2"], [mockGameDoc(g1, "competitive")], events);
    const second = tripEnd(["u1", "u2"], [mockGameDoc(g1, "competitive")], events);
    expect(second).toEqual(first);
    const victoryKeys = Object.values(first)
      .flat()
      .filter((c) => c.reason === XP_GRANT_REASON.TRIP_COMPETITIVE_FIRST)
      .map((c) => c.scopeKey);
    expect(victoryKeys).toEqual(["trip_competitive_first|v1|u1|trip-pc10"]);
  });

  it("a game end COMMITTED after the trip end decides Trip victory, and the trip end does not", () => {
    // Real late order: the game ended on the phone at t=2, but its upload was retried and
    // Firestore committed it at t=5, after the trip end (committed at t=3).
    const gameDocs = [mockGameDoc(g1, "competitive")];
    const ge = mockGameEndedDoc("ge1", 2, g1, 2, "u1", 5);
    const events = [find("f1", 1, g1, "u1", "US-CA"), ge, tripEndedDoc(3, 3)];
    const late = gameEnd(ge, ["u1", "u2"], gameDocs, events);
    expect(tripVictoryWinners(late)).toEqual(["u1"]);
    const victoryKeys = Object.values(late)
      .flat()
      .filter((x) => x.reason === XP_GRANT_REASON.TRIP_COMPETITIVE_FIRST)
      .map((x) => x.scopeKey);
    expect(victoryKeys).toEqual(["trip_competitive_first|v1|u1|trip-pc10"]);
    // The trip end's trigger may read the log after the late end landed: it must not decide too.
    expect(tripVictoryWinners(tripEnd(["u1", "u2"], gameDocs, events))).toEqual([]);
  });

  it("ordinary End Trip (game end committed first): only the trip end decides, even if the finds change between reads", () => {
    // u1 (Driver) has 2 finds on the server, u2 has 1; the game end commits at t=10, the trip
    // end at t=11. The game end's trigger runs after the trip end is committed.
    const gameDocs = [mockGameDoc(g1, "competitive")];
    const ge = mockGameEndedDoc("ge1", 10, g1, 2, "u1", 10);
    const te = tripEndedDoc(11, 11);
    const atGameEndRead = [
      find("f1", 1, g1, "u1", "US-CA"),
      find("f2", 2, g1, "u1", "US-NV"),
      find("f3", 3, g1, "u2", "US-OR"),
      ge,
      te,
    ];
    expect(tripVictoryWinners(gameEnd(ge, ["u1", "u2"], gameDocs, atGameEndRead))).toEqual([]);
    // u2's two queued finds land on time before the trip end's trigger reads: it alone decides.
    const atTripEndRead = [
      ...atGameEndRead,
      find("f4", 4, g1, "u2", "US-TX"),
      find("f5", 5, g1, "u2", "US-WA"),
    ];
    expect(tripVictoryWinners(tripEnd(["u1", "u2"], gameDocs, atTripEndRead))).toEqual(["u2"]);
  });

  it("a late game end does not decide when the trip end already counted a qualifying game", () => {
    const gameDocs = [mockGameDoc(g1, "competitive"), mockGameDoc(g2, "competitive")];
    const ge1 = mockGameEndedDoc("ge1", 2, g1, 2, "u1", 2);
    const ge2 = mockGameEndedDoc("ge2", 4, g2, 2, "u1", 6);
    const events = [
      find("f1", 1, g1, "u1", "US-CA"),
      ge1,
      find("f2", 3, g2, "u2", "US-NV"),
      ge2,
      tripEndedDoc(5, 5),
    ];
    expect(tripVictoryWinners(tripEnd(["u1", "u2"], gameDocs, events))).toEqual(["u1", "u2"]);
    expect(tripVictoryWinners(gameEnd(ge2, ["u1", "u2"], gameDocs, events))).toEqual([]);
  });

  it("two late game ends: only the first one committed decides", () => {
    const gameDocs = [mockGameDoc(g1, "competitive"), mockGameDoc(g2, "competitive")];
    const ge1 = mockGameEndedDoc("ge1", 2, g1, 2, "u1", 6);
    const ge2 = mockGameEndedDoc("ge2", 4, g2, 2, "u1", 7);
    const events = [
      find("f1", 1, g1, "u1", "US-CA"),
      ge1,
      find("f2", 3, g2, "u1", "US-NV"),
      ge2,
      tripEndedDoc(5, 5),
    ];
    expect(tripVictoryWinners(gameEnd(ge1, ["u1", "u2"], gameDocs, events))).toEqual(["u1"]);
    expect(tripVictoryWinners(gameEnd(ge2, ["u1", "u2"], gameDocs, events))).toEqual([]);
    expect(tripVictoryWinners(tripEnd(["u1", "u2"], gameDocs, events))).toEqual([]);
  });

  it("a game end with no trip end, one alone, or one not found in the log plans no Trip victory", () => {
    const gameDocs = [mockGameDoc(g1, "competitive")];
    const geTwo = mockGameEndedDoc("ge1", 2, g1, 2);
    const noTripEnd = gameEnd(geTwo, ["u1", "u2"], gameDocs, [find("f1", 1, g1, "u1", "US-CA"), geTwo]);
    expect(tripVictoryWinners(noTripEnd)).toEqual([]);

    const geOne = mockGameEndedDoc("ge1", 2, g1, 1, "u1", 5);
    const lateAlone = gameEnd(geOne, ["u1", "u2"], gameDocs, [
      find("f1", 1, g1, "u1", "US-CA"),
      geOne,
      tripEndedDoc(3, 3),
    ]);
    expect(tripVictoryWinners(lateAlone)).toEqual([]);

    const geLate = mockGameEndedDoc("ge1", 2, g1, 2, "u1", 5);
    const unknown = gameEnd(
      geLate,
      ["u1", "u2"],
      gameDocs,
      [find("f1", 1, g1, "u1", "US-CA"), geLate, tripEndedDoc(3, 3)],
      "not-in-the-log"
    );
    expect(tripVictoryWinners(unknown)).toEqual([]);
  });
});

/**
 * 2026-12-13 (owner: "the server closing it should give points to the first place"): when the
 * server ends a live trip (`endLiveTripSession`) it writes `game-ended-<gameId>` for each open
 * game and the `trip-ended-…` event in ONE batch, so they share one commit time. The document id
 * decides the order, and the trip end must be the one that decides "Trip victory".
 */
describe("progressionCore — server trip end writes game ends in the same batch", () => {
  const g1 = "g1";

  function find(id: string, seconds: number, participantId: string, regionId: string) {
    return mockEventDoc(
      id,
      KIND_REGION_FOUND,
      seconds,
      {
        [PK.gameInstanceId]: g1,
        [PK.regionId]: regionId,
        [PK.participantId]: participantId,
        [PK.inputMethod]: "list",
      },
      participantId
    );
  }

  function winners(components: Record<string, { reason: string }[]>, reason: string): string[] {
    return Object.entries(components)
      .filter(([, list]) => list.some((c) => c.reason === reason))
      .map(([uid]) => uid)
      .sort();
  }

  it("same createTime: the trip end pays Trip victory and the game end is not a late decider", () => {
    const gameDocs = [mockGameDoc(g1, "competitive")];
    // Both written by one batch, committed at t=50.
    const ge = mockGameEndedDoc("game-ended-g1", 50, g1, 2, "u1", 50);
    const te = mockEventDoc(
      "trip-ended-child_flag_set-u1",
      KIND_TRIP_ENDED,
      50,
      { reason: "child_flag_set" },
      "u1",
      50
    );
    const events = [
      find("f1", 1, "u1", "US-CA"),
      find("f2", 2, "u1", "US-NV"),
      find("f3", 3, "u2", "US-OR"),
      te,
      ge,
    ];
    const members = ["u1", "u2"];

    const atTripEnd = previewProgressionComponentsForActivityEvent({
      kind: KIND_TRIP_ENDED,
      actorId: "u1",
      payload: { reason: "child_flag_set" },
      memberUserIds: members,
      sessionId: "trip-server-end",
      eventId: te.id,
      gameDocs,
      activityEventDocs: events,
    });
    expect(winners(atTripEnd, XP_GRANT_REASON.TRIP_COMPETITIVE_FIRST)).toEqual(["u1"]);

    const atGameEnd = previewProgressionComponentsForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: ge.data().payload,
      memberUserIds: members,
      sessionId: "trip-server-end",
      eventId: ge.id,
      gameDocs,
      activityEventDocs: events,
    });
    expect(winners(atGameEnd, XP_GRANT_REASON.TRIP_COMPETITIVE_FIRST)).toEqual([]);
    // The game end still pays its own rulings: +50 to each member and the placements.
    expect(winners(atGameEnd, XP_GRANT_REASON.GAME_ENDED)).toEqual(["u1", "u2"]);
    expect(winners(atGameEnd, XP_GRANT_REASON.COMPETITIVE_FIRST_PLACE)).toEqual(["u1"]);
    expect(winners(atGameEnd, XP_GRANT_REASON.COMPETITIVE_SECOND_PLACE)).toEqual(["u2"]);
  });
});

/**
 * 2026-12-13: a deleted account's placeholder row (`deleted-user-<hash>`) still counts as a
 * trip member and keeps its rank, but the XP trigger never pays it (`payableMemberIds`).
 */
describe("progressionCore — payableMemberIds", () => {
  const placeholder = deletedUserTombstoneIdFor("deleted-driver-uid");

  it("leaves out placeholder ids and ids that are not members; keeps real members", () => {
    expect(placeholder.startsWith("deleted-user-")).toBe(true);
    expect(
      payableMemberIds([placeholder, "u1", "u2", "not-a-member"], [placeholder, "u1", "u2"])
    ).toEqual(["u1", "u2"]);
    expect(payableMemberIds([placeholder], [placeholder])).toEqual([]);
  });

  it("a placeholder ranked first: nobody is paid first place, the others keep their places", () => {
    const gid = "g-tomb";
    const gameDocs = [mockGameDoc(gid, "competitive")];
    const f = (id: string, s: number, who: string, region: string) =>
      mockEventDoc(
        id,
        KIND_REGION_FOUND,
        s,
        {
          [PK.gameInstanceId]: gid,
          [PK.regionId]: region,
          [PK.participantId]: who,
          [PK.inputMethod]: "list",
        },
        who
      );
    const ge = mockGameEndedDoc("game-ended-g-tomb", 10, gid, 3, placeholder, 10);
    const members = [placeholder, "u1", "u2"].sort();
    const components = previewProgressionComponentsForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: placeholder,
      payload: ge.data().payload,
      memberUserIds: members,
      sessionId: "trip-tomb",
      eventId: ge.id,
      gameDocs,
      activityEventDocs: [
        f("f1", 1, placeholder, "US-CA"),
        f("f2", 2, placeholder, "US-NV"),
        f("f3", 3, placeholder, "US-TX"),
        f("f4", 4, "u1", "US-OR"),
        f("f5", 5, "u1", "US-WA"),
        f("f6", 6, "u2", "US-ID"),
        ge,
      ],
    });
    // Ranking includes the placeholder: it is planned first, u1 second, u2 third.
    const reasons = (uid: string) => (components[uid] ?? []).map((c) => c.reason);
    expect(reasons(placeholder)).toContain(XP_GRANT_REASON.COMPETITIVE_FIRST_PLACE);
    expect(reasons("u1")).toContain(XP_GRANT_REASON.COMPETITIVE_SECOND_PLACE);
    expect(reasons("u2")).toContain(XP_GRANT_REASON.COMPETITIVE_THIRD_PLACE);

    const paid = payableMemberIds(Object.keys(components).sort(), members);
    expect(paid).toEqual(["u1", "u2"]);
    const paidFirst = paid.filter((uid) =>
      reasons(uid).includes(XP_GRANT_REASON.COMPETITIVE_FIRST_PLACE)
    );
    expect(paidFirst).toEqual([]);
    expect(reasons("u1")).not.toContain(XP_GRANT_REASON.COMPETITIVE_FIRST_PLACE);
    expect(reasons("u2")).not.toContain(XP_GRANT_REASON.COMPETITIVE_SECOND_PLACE);
  });

  it("the placeholder still counts as a member: one real member and a placeholder still get placements", () => {
    const gid = "g-two";
    const gameDocs = [mockGameDoc(gid, "competitive")];
    const find = mockEventDoc(
      "f1",
      KIND_REGION_FOUND,
      1,
      {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: "US-CA",
        [PK.participantId]: "u1",
        [PK.inputMethod]: "list",
      },
      "u1"
    );
    const ge = mockGameEndedDoc("game-ended-g-two", 10, gid, 2, placeholder, 10);
    const members = [placeholder, "u1"].sort();
    const components = previewProgressionComponentsForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: placeholder,
      payload: ge.data().payload,
      memberUserIds: members,
      sessionId: "trip-two",
      eventId: ge.id,
      gameDocs,
      activityEventDocs: [find, ge],
    });
    expect((components.u1 ?? []).map((c) => c.reason)).toContain(
      XP_GRANT_REASON.COMPETITIVE_FIRST_PLACE
    );
    expect(payableMemberIds(Object.keys(components), members)).toEqual(["u1"]);
  });
});

/**
 * pc12 (owner 2026-12-13, "game ended can be counted more than once"): the server stores every
 * accepted `game_ended`, but of one game's ends only the EARLIEST by commit order
 * (`committedBefore`: createTime, then document id) decides the outcome. A later end keeps only
 * the +50 "game ended" component (its scope key pays that once per user and game, so it adds
 * nothing for a member already paid), and plans no placement, no win and no "Trip victory".
 */
describe("pc12 — a game end pays once, the first committed", () => {
  const g1 = "g1";
  const g2 = "g2";

  function find(id: string, seconds: number, participantId: string, regionId: string, gameId = g1) {
    return mockEventDoc(
      id,
      KIND_REGION_FOUND,
      seconds,
      {
        [PK.gameInstanceId]: gameId,
        [PK.regionId]: regionId,
        [PK.participantId]: participantId,
        [PK.inputMethod]: "list",
      },
      participantId
    );
  }

  function tripEndedDoc(id: string, commitSeconds: number) {
    return mockEventDoc(id, KIND_TRIP_ENDED, commitSeconds, {}, "u1", commitSeconds);
  }

  function gameEnd(
    ge: admin.firestore.QueryDocumentSnapshot,
    memberUserIds: string[],
    gameDocs: admin.firestore.QueryDocumentSnapshot[],
    events: admin.firestore.QueryDocumentSnapshot[],
    eventId: string = ge.id
  ) {
    return previewProgressionComponentsForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u1",
      payload: ge.data().payload,
      memberUserIds,
      sessionId: "trip-pc12",
      eventId,
      gameDocs,
      activityEventDocs: events,
    });
  }

  function tripEnd(
    te: admin.firestore.QueryDocumentSnapshot,
    memberUserIds: string[],
    gameDocs: admin.firestore.QueryDocumentSnapshot[],
    events: admin.firestore.QueryDocumentSnapshot[]
  ) {
    return previewProgressionComponentsForActivityEvent({
      kind: KIND_TRIP_ENDED,
      actorId: "u1",
      payload: {},
      memberUserIds,
      sessionId: "trip-pc12",
      eventId: te.id,
      gameDocs,
      activityEventDocs: events,
    });
  }

  function reasonsByUser(components: Record<string, { reason: string }[]>): Record<string, string[]> {
    const out: Record<string, string[]> = {};
    for (const [uid, list] of Object.entries(components)) {
      out[uid] = list.map((c) => c.reason).sort();
    }
    return out;
  }

  function tripVictoryWinners(components: Record<string, { reason: string }[]>): string[] {
    return Object.entries(components)
      .filter(([, list]) => list.some((c) => c.reason === XP_GRANT_REASON.TRIP_COMPETITIVE_FIRST))
      .map(([uid]) => uid)
      .sort();
  }

  const ENDED = XP_GRANT_REASON.GAME_ENDED;
  const FIRST = XP_GRANT_REASON.COMPETITIVE_FIRST_PLACE;
  const SECOND = XP_GRANT_REASON.COMPETITIVE_SECOND_PLACE;

  /** Only "game ended" (+50) for each given member: no place, no win, no Trip victory. */
  function onlyGameEnded(members: string[]): Record<string, string[]> {
    return Object.fromEntries(members.map((uid) => [uid, [ENDED]]));
  }

  // u1 has two finds, u2 one: u1 first, u2 second.
  const baseFinds = () => [
    find("f1", 1, "u1", "US-CA"),
    find("f2", 2, "u1", "US-NV"),
    find("f3", 3, "u2", "US-OR"),
  ];
  const competitive = () => [mockGameDoc(g1, "competitive")];

  it("P1 control: the first end of a Competitive game with two members pays +50 and the places as today", () => {
    const ge = mockGameEndedDoc("ge-1", 5, g1, 2, "u1", 5);
    const components = gameEnd(ge, ["u1", "u2"], competitive(), [...baseFinds(), ge]);
    expect(reasonsByUser(components)).toEqual({
      u1: [ENDED, FIRST].sort(),
      u2: [ENDED, SECOND].sort(),
    });
  });

  it("P2: a later end pays no place and no win, even after a third member joined; the new member keeps +50", () => {
    const ge1 = mockGameEndedDoc("ge-1", 5, g1, 2, "u1", 5);
    // u3 joins after the first end and finds the most: a fresh ranking would put u3 first.
    const ge2 = mockGameEndedDoc("ge-2", 9, g1, 3, "u3", 9);
    const events = [
      ...baseFinds(),
      ge1,
      mockEventDoc("join_u3", "participant_joined", 6, { [PK.participantId]: "u3" }, "u3"),
      find("f4", 6, "u3", "US-TX"),
      find("f5", 7, "u3", "US-WA"),
      find("f6", 8, "u3", "US-ID"),
      ge2,
    ];
    const later = gameEnd(ge2, ["u1", "u2", "u3"], competitive(), events);
    expect(reasonsByUser(later)).toEqual(onlyGameEnded(["u1", "u2", "u3"]));
    // The +50 uses the same scope key as the first end's +50: paid once per user and game.
    expect(later.u1[0].scopeKey).toBe(gameEnd(ge1, ["u1", "u2"], competitive(), events).u1[0].scopeKey);
  });

  it("P3: the same log gives the same answer whichever end is evaluated first, and the first end's answer does not depend on the later one", () => {
    const ge1 = mockGameEndedDoc("ge-1", 5, g1, 2, "u1", 5);
    const ge2 = mockGameEndedDoc("ge-2", 9, g1, 2, "u2", 9);
    const full = [...baseFinds(), ge1, ge2];
    const laterFirst = gameEnd(ge2, ["u1", "u2"], competitive(), full);
    const firstAfter = gameEnd(ge1, ["u1", "u2"], competitive(), full);
    expect(reasonsByUser(laterFirst)).toEqual(onlyGameEnded(["u1", "u2"]));
    expect(reasonsByUser(firstAfter)).toEqual({ u1: [ENDED, FIRST].sort(), u2: [ENDED, SECOND].sort() });
    const firstAlone = gameEnd(ge1, ["u1", "u2"], competitive(), [...baseFinds(), ge1]);
    expect(firstAfter).toEqual(firstAlone);
  });

  it("P4: commit order decides, not the device timestamp", () => {
    // geA was pressed earlier on its phone (timestamp 2) but committed later (8).
    const geA = mockGameEndedDoc("ge-a", 2, g1, 2, "u1", 8);
    const geB = mockGameEndedDoc("ge-b", 6, g1, 2, "u2", 5);
    const events = [...baseFinds(), geA, geB];
    expect(reasonsByUser(gameEnd(geA, ["u1", "u2"], competitive(), events))).toEqual(
      onlyGameEnded(["u1", "u2"])
    );
    expect(reasonsByUser(gameEnd(geB, ["u1", "u2"], competitive(), events))).toEqual({
      u1: [ENDED, FIRST].sort(),
      u2: [ENDED, SECOND].sort(),
    });
  });

  it("P5: same commit time: the lower document id is the first end", () => {
    const geB = mockGameEndedDoc("ge-b", 5, g1, 2, "u2", 5);
    const geA = mockGameEndedDoc("ge-a", 5, g1, 2, "u1", 5);
    const events = [...baseFinds(), geB, geA];
    expect(reasonsByUser(gameEnd(geA, ["u1", "u2"], competitive(), events)).u1).toContain(FIRST);
    expect(reasonsByUser(gameEnd(geB, ["u1", "u2"], competitive(), events))).toEqual(
      onlyGameEnded(["u1", "u2"])
    );
  });

  it("P6: ends of two different games each pay (the rule is per game)", () => {
    const gameDocs = [mockGameDoc(g1, "competitive"), mockGameDoc(g2, "competitive")];
    const ge1 = mockGameEndedDoc("ge-1", 5, g1, 2, "u1", 5);
    const ge2 = mockGameEndedDoc("ge-2", 9, g2, 2, "u1", 9);
    const events = [
      ...baseFinds(),
      ge1,
      find("f7", 6, "u2", "US-TX", g2),
      find("f8", 7, "u2", "US-WA", g2),
      find("f9", 8, "u1", "US-ID", g2),
      ge2,
    ];
    expect(reasonsByUser(gameEnd(ge1, ["u1", "u2"], gameDocs, events))).toEqual({
      u1: [ENDED, FIRST].sort(),
      u2: [ENDED, SECOND].sort(),
    });
    expect(reasonsByUser(gameEnd(ge2, ["u1", "u2"], gameDocs, events))).toEqual({
      u1: [ENDED, SECOND].sort(),
      u2: [ENDED, FIRST].sort(),
    });
  });

  it("P7: a phone end commits inside endLiveTripSession's read-to-batch window: the phone end pays, the server's end does not, and Trip victory reads only the phone end", () => {
    // Phone end at t=5, counted ONE member when the server accepted it. The server's batch at
    // t=6 (read before the phone end landed) writes game-ended-g1 stamped 2 and the trip end.
    const phone = mockGameEndedDoc("ge-phone", 5, g1, 1, "u1", 5);
    const server = mockGameEndedDoc("game-ended-g1", 6, g1, 2, "u1", 6);
    const te = tripEndedDoc("trip-ended-x", 6);
    const events = [...baseFinds(), phone, server, te];
    // One member counted at the phone end: +50 for each current member, places need two members
    // in the members read, so the phone end ranks both.
    expect(reasonsByUser(gameEnd(phone, ["u1", "u2"], competitive(), events))).toEqual({
      u1: [ENDED, FIRST].sort(),
      u2: [ENDED, SECOND].sort(),
    });
    expect(reasonsByUser(gameEnd(server, ["u1", "u2"], competitive(), events))).toEqual(
      onlyGameEnded(["u1", "u2"])
    );
    // The server end's stamp (2) is not counted: the phone end's stamp (1) decides, so no Trip victory.
    expect(tripVictoryWinners(tripEnd(te, ["u1", "u2"], competitive(), events))).toEqual([]);

    // Control: with the phone end stamped 2 the trip end pays Trip victory.
    const phone2 = mockGameEndedDoc("ge-phone", 5, g1, 2, "u1", 5);
    expect(
      tripVictoryWinners(tripEnd(te, ["u1", "u2"], competitive(), [...baseFinds(), phone2, server, te]))
    ).toEqual(["u1"]);
  });

  it("P8: the server's end commits first: a phone end after it pays nothing more and decides no Trip victory", () => {
    const server = mockGameEndedDoc("game-ended-g1", 5, g1, 1, "u1", 5);
    const te = tripEndedDoc("trip-ended-x", 5);
    const phone = mockGameEndedDoc("ge-phone", 4, g1, 2, "u2", 7);
    const events = [...baseFinds(), server, te, phone];
    const atPhone = gameEnd(phone, ["u1", "u2"], competitive(), events);
    expect(reasonsByUser(atPhone)).toEqual(onlyGameEnded(["u1", "u2"]));
    expect(tripVictoryWinners(atPhone)).toEqual([]);
    expect(tripVictoryWinners(tripEnd(te, ["u1", "u2"], competitive(), events))).toEqual([]);
  });

  it("P9: a game first ended alone, ended again after someone joined (before the trip end): no Trip victory", () => {
    const ge1 = mockGameEndedDoc("ge-1", 3, g1, 1, "u1", 3);
    const ge2 = mockGameEndedDoc("ge-2", 6, g1, 2, "u1", 6);
    const te = tripEndedDoc("te-1", 7);
    const events = [
      find("f1", 1, "u1", "US-CA"),
      find("f2", 2, "u1", "US-NV"),
      ge1,
      find("f3", 4, "u2", "US-OR"),
      ge2,
      te,
    ];
    expect(tripVictoryWinners(tripEnd(te, ["u1", "u2"], competitive(), events))).toEqual([]);
    expect(reasonsByUser(gameEnd(ge2, ["u1", "u2"], competitive(), events))).toEqual(
      onlyGameEnded(["u1", "u2"])
    );
  });

  it("P10: the same, with the second end committed after the trip end: it decides no Trip victory", () => {
    const ge1 = mockGameEndedDoc("ge-1", 3, g1, 1, "u1", 3);
    const te = tripEndedDoc("te-1", 5);
    const ge2 = mockGameEndedDoc("ge-2", 4, g1, 2, "u1", 7);
    const events = [
      find("f1", 1, "u1", "US-CA"),
      find("f2", 2, "u1", "US-NV"),
      ge1,
      find("f3", 4, "u2", "US-OR"),
      te,
      ge2,
    ];
    const atLater = gameEnd(ge2, ["u1", "u2"], competitive(), events);
    expect(tripVictoryWinners(atLater)).toEqual([]);
    expect(reasonsByUser(atLater)).toEqual(onlyGameEnded(["u1", "u2"]));
    expect(tripVictoryWinners(tripEnd(te, ["u1", "u2"], competitive(), events))).toEqual([]);
  });

  it("P11: a later end of game 1 after the trip end does not stop game 2's late first end from deciding Trip victory", () => {
    const gameDocs = [mockGameDoc(g1, "competitive"), mockGameDoc(g2, "competitive")];
    const g1First = mockGameEndedDoc("ge-1a", 2, g1, 1, "u1", 2);
    const te = tripEndedDoc("te-1", 4);
    const g1Later = mockGameEndedDoc("ge-1b", 5, g1, 2, "u1", 6);
    const g2First = mockGameEndedDoc("ge-2", 3, g2, 2, "u1", 8);
    const events = [
      find("f1", 1, "u1", "US-CA"),
      g1First,
      find("f2", 2, "u1", "US-NV", g2),
      find("f3", 3, "u2", "US-OR", g2),
      te,
      g1Later,
      g2First,
    ];
    expect(tripVictoryWinners(tripEnd(te, ["u1", "u2"], gameDocs, events))).toEqual([]);
    expect(tripVictoryWinners(gameEnd(g1Later, ["u1", "u2"], gameDocs, events))).toEqual([]);
    expect(tripVictoryWinners(gameEnd(g2First, ["u1", "u2"], gameDocs, events))).toEqual(["u1"]);
  });

  it("P12: Reset Game shape: a second end of the same game id after new finds pays no place", () => {
    const ge1 = mockGameEndedDoc("ge-1", 5, g1, 2, "u1", 5);
    const ge2 = mockGameEndedDoc("ge-2", 12, g1, 2, "u2", 12);
    // The replayed round: u2 now finds the most.
    const events = [
      ...baseFinds(),
      ge1,
      find("f4", 6, "u2", "US-TX"),
      find("f5", 7, "u2", "US-WA"),
      find("f6", 8, "u2", "US-ID"),
      ge2,
    ];
    expect(reasonsByUser(gameEnd(ge2, ["u1", "u2"], competitive(), events))).toEqual(
      onlyGameEnded(["u1", "u2"])
    );
  });

  it("P13: the handled event not given or not in the log: the end pays as today (fail-open, locked)", () => {
    const ge1 = mockGameEndedDoc("ge-1", 5, g1, 2, "u1", 5);
    const ge2 = mockGameEndedDoc("ge-2", 9, g1, 2, "u2", 9);
    const events = [...baseFinds(), ge1, ge2];
    const expected = { u1: [ENDED, FIRST].sort(), u2: [ENDED, SECOND].sort() };
    // (A default parameter would turn an explicit `undefined` into ge.id, so call directly.)
    const noEventId = previewProgressionComponentsForActivityEvent({
      kind: KIND_GAME_ENDED,
      actorId: "u2",
      payload: ge2.data().payload,
      memberUserIds: ["u1", "u2"],
      sessionId: "trip-pc12",
      gameDocs: competitive(),
      activityEventDocs: events,
    });
    expect(reasonsByUser(noEventId)).toEqual(expected);
    expect(reasonsByUser(gameEnd(ge2, ["u1", "u2"], competitive(), events, "not-in-the-log"))).toEqual(
      expected
    );
  });

  it("P14: isLaterGameEndOfItsGame", () => {
    const ge1 = mockGameEndedDoc("ge-1", 5, g1, 2, "u1", 5);
    const ge2 = mockGameEndedDoc("ge-2", 9, g1, 2, "u2", 9);
    const noGame1 = mockEventDoc("ng-1", KIND_GAME_ENDED, 2, {}, "u1", 2);
    const noGame2 = mockEventDoc("ng-2", KIND_GAME_ENDED, 10, {}, "u1", 10);
    const events = [...baseFinds(), noGame1, ge1, ge2, noGame2];
    expect(isLaterGameEndOfItsGame("f1", events)).toBe(false);
    expect(isLaterGameEndOfItsGame("ng-2", events)).toBe(false);
    expect(isLaterGameEndOfItsGame("ge-1", events)).toBe(false);
    expect(isLaterGameEndOfItsGame("ge-2", events)).toBe(true);
    expect(isLaterGameEndOfItsGame(undefined, events)).toBe(false);
    expect(isLaterGameEndOfItsGame("missing", events)).toBe(false);
  });

  it("P15: three ends of one game: only the earliest pays places; the second and third plan only +50", () => {
    const ge1 = mockGameEndedDoc("ge-1", 5, g1, 2, "u1", 5);
    const ge2 = mockGameEndedDoc("ge-2", 7, g1, 2, "u2", 7);
    const ge3 = mockGameEndedDoc("ge-3", 9, g1, 2, "u1", 9);
    const events = [...baseFinds(), ge3, ge1, ge2];
    expect(reasonsByUser(gameEnd(ge1, ["u1", "u2"], competitive(), events))).toEqual({
      u1: [ENDED, FIRST].sort(),
      u2: [ENDED, SECOND].sort(),
    });
    expect(reasonsByUser(gameEnd(ge2, ["u1", "u2"], competitive(), events))).toEqual(
      onlyGameEnded(["u1", "u2"])
    );
    expect(reasonsByUser(gameEnd(ge3, ["u1", "u2"], competitive(), events))).toEqual(
      onlyGameEnded(["u1", "u2"])
    );
  });
});

describe("trip end facts: a full clear the member was not there for", () => {
  it("a member who joined after a game was completed does not have every game cleared", () => {
    const completed = (id: string, game: string, commitSeconds: number) =>
      mockEventDoc(id, KIND_GAME_COMPLETED, 10, { [PK.gameInstanceId]: game }, "u1", commitSeconds);
    const byUser = previewProgressionComponentsForActivityEvent({
      kind: KIND_TRIP_ENDED,
      actorId: "u1",
      payload: {},
      memberUserIds: ["u1", "u2"],
      sessionId: "s",
      gameDocs: [mockGameDoc("g1", "collaborative"), mockGameDoc("g2", "collaborative")],
      activityEventDocs: [completed("c1", "g1", 100), completed("c2", "g2", 200)],
      memberJoinedAt: { u1: mockTs(100), u2: mockTs(101) },
    });
    const factsOf = (uid: string) => byUser[uid].find((c) => c.scopeKey.startsWith("trip_ended|"))?.facts;
    expect(factsOf("u1")).toEqual({ counters: ["tripsAllCleared"] });
    expect(factsOf("u2")).toBeUndefined();
  });
});
