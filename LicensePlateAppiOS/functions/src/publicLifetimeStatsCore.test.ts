import { describe, it, expect } from "vitest";
import * as admin from "firebase-admin";
import { KIND_REGION_FOUND, KIND_REGION_REMOVED, PK } from "./gameplayEventResolver";
import {
  isFamilyOnlyTrip,
  isEntireFamilyTrip,
  classifySocialTrip,
  previewTripEndedAggregates,
  previewLateReplayContribution,
  platesFoundByParticipant,
  KIND_TRIP_ENDED,
  parseCommonConfigGameMode,
} from "./publicLifetimeStatsCore";

function mockTs(seconds: number): admin.firestore.Timestamp {
  return { seconds, nanoseconds: 0 } as admin.firestore.Timestamp;
}

function mockEventDoc(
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

describe("publicLifetimeStatsCore", () => {
  const gid = "550e8400-e29b-41d4-a716-446655440000";

  it("KIND_TRIP_ENDED matches iOS TripActivityEventKind.tripEnded", () => {
    expect(KIND_TRIP_ENDED).toBe("trip_ended");
  });

  it("isFamilyOnlyTrip matches empty family as false", () => {
    expect(isFamilyOnlyTrip(["a", "b"], new Set())).toBe(false);
    expect(isFamilyOnlyTrip([], new Set(["a"]))).toBe(false);
  });

  it("isFamilyOnlyTrip false for solo even when in family", () => {
    expect(isFamilyOnlyTrip(["a"], new Set(["a", "b"]))).toBe(false);
  });

  it("isFamilyOnlyTrip true when roster subset of family with 2+", () => {
    expect(isFamilyOnlyTrip(["a", "b"], new Set(["a", "b", "c"]))).toBe(true);
  });

  it("isEntireFamilyTrip requires full family on roster", () => {
    expect(isEntireFamilyTrip(["a", "b"], new Set(["a", "b"]))).toBe(true);
    expect(isEntireFamilyTrip(["a", "b"], new Set(["a", "b", "c"]))).toBe(false);
    expect(isEntireFamilyTrip(["a", "b", "x"], new Set(["a", "b"]))).toBe(true);
    expect(isEntireFamilyTrip(["a"], new Set(["a"]))).toBe(false);
  });

  it("classifySocialTrip family wins for dual peers", () => {
    expect(classifySocialTrip(["me", "sis"], "me", new Set(["me", "sis"]), new Set(["sis"]))).toBe(
      "familyOnly"
    );
  });

  it("classifySocialTrip friendsOnly and mixed", () => {
    expect(classifySocialTrip(["me", "pal"], "me", new Set(["me"]), new Set(["pal"]))).toBe("friendsOnly");
    expect(
      classifySocialTrip(["me", "sis", "pal"], "me", new Set(["me", "sis"]), new Set(["pal", "sis"]))
    ).toBe("mixed");
  });

  it("preview returns null for cancelled session", () => {
    const p = previewTripEndedAggregates({
      canonicalStatus: "cancelled",
      memberUserIds: ["u1"],
      gameDocs: [],
      activityEventDocs: [],
      familyMemberIdsByUser: { u1: new Set() },
      friendUserIdsByUser: { u1: new Set() },
    });
    expect(p).toBeNull();
  });

  it("preview applies one trip for two members with competitive credit", () => {
    const region = "US-CA";
    const events = [
      mockEventDoc("e1", KIND_REGION_FOUND, 10, {
        [PK.gameInstanceId]: gid,
        [PK.regionId]: region,
        [PK.participantId]: "u1",
        [PK.inputMethod]: "list",
      }),
    ];
    const preview = previewTripEndedAggregates({
      canonicalStatus: "ended",
      memberUserIds: ["u1", "u2"],
      gameDocs: [mockGameDoc(gid, "competitive")],
      activityEventDocs: events,
      familyMemberIdsByUser: { u1: new Set(["u1", "u2"]), u2: new Set(["u1", "u2"]) },
      friendUserIdsByUser: { u1: new Set(), u2: new Set() },
    });
    expect(preview).not.toBeNull();
    expect(preview!.perUser.u1.totalCompletedTrips).toBe(1);
    expect(preview!.perUser.u1.totalDiscoveries).toBe(1);
    expect(preview!.perUser.u1.totalWeightedScore).toBe(1);
    expect(preview!.perUser.u2.totalDiscoveries).toBe(0);
    expect(preview!.perUser.u1.familyOnlyTripsCount).toBe(1);
    expect(preview!.perUser.u2.familyOnlyTripsCount).toBe(1);
    expect(preview!.perUser.u1.entireFamilyTripsCount).toBe(1);
    expect(preview!.perUser.u1.friendsOnlyTripsCount).toBe(0);
    expect(preview!.perUser.u1.mixedFriendsFamilyTripsCount).toBe(0);
  });

  it("parseCommonConfigGameMode defaults collaborative on bad base64", () => {
    expect(parseCommonConfigGameMode(undefined)).toBe("collaborative");
    expect(parseCommonConfigGameMode("@@@")).toBe("collaborative");
  });
});

// PLATES FOUND (`totalDiscoveries`), owner 2026-12-04: "Unfinds should not be included, logged twice
// should not be included (but the second one should if it wasn't also unfound. Late finds SHOULD count
// ... finding the same plate twice in a trip is FINE, as long as it's different games. Finding in the
// same game is what should not count twice." Swift parity: LifetimeStatsRecomputeEngineTests.
describe("PLATES FOUND: different plates per game, added up over the games", () => {
  const g1 = "11111111-1111-4111-8111-111111111111";
  const g2 = "22222222-2222-4222-8222-222222222222";

  function found(id: string, at: number, game: string, region: string, uid: string, late = false) {
    const payload: Record<string, string> = {
      [PK.gameInstanceId]: game,
      [PK.regionId]: region,
      [PK.participantId]: uid,
      [PK.inputMethod]: "list",
    };
    if (late) payload[PK.lateReplay] = "true";
    return mockEventDoc(id, KIND_REGION_FOUND, at, payload);
  }

  function undo(id: string, at: number, game: string, region: string, uid: string, removedId: string) {
    return mockEventDoc(id, KIND_REGION_REMOVED, at, {
      [PK.gameInstanceId]: game,
      [PK.regionId]: region,
      [PK.participantId]: uid,
      [PK.removedDiscoveryEventId]: removedId,
    });
  }

  function preview(events: admin.firestore.QueryDocumentSnapshot[], mode = "collaborative", games = [g1, g2]) {
    const p = previewTripEndedAggregates({
      canonicalStatus: "ended",
      memberUserIds: ["u1", "u2"],
      gameDocs: games.map((g) => mockGameDoc(g, mode)),
      activityEventDocs: events,
      familyMemberIdsByUser: {},
      friendUserIdsByUser: {},
    });
    expect(p).not.toBeNull();
    return p!.perUser;
  }

  it("the same plate logged twice in one game counts once (the 12 doubles on the owner's dev account)", () => {
    const u = preview([found("a", 10, g1, "us-tx", "u1"), found("b", 15, g1, "us-tx", "u1")]);
    expect(u.u1.totalDiscoveries).toBe(1);
    expect(u.u1.totalWeightedScore).toBe(1); // SCORE was never doubled
  });

  it("the same plate in two different games of one trip counts twice", () => {
    expect(preview([found("a", 10, g1, "us-tx", "u1"), found("b", 20, g2, "us-tx", "u1")]).u1.totalDiscoveries).toBe(2);
  });

  it("an undone find is not counted; found again after the undo, it counts once", () => {
    expect(preview([found("a", 10, g1, "us-tx", "u1"), undo("r", 11, g1, "us-tx", "u1", "a")]).u1.totalDiscoveries).toBe(0);
    expect(
      preview([found("a", 10, g1, "us-tx", "u1"), undo("r", 11, g1, "us-tx", "u1", "a"), found("b", 12, g1, "us-tx", "u1")])
        .u1.totalDiscoveries
    ).toBe(1);
  });

  it("logged twice and one copy undone still counts once", () => {
    const u = preview([found("a", 10, g1, "us-tx", "u1"), found("b", 11, g1, "us-tx", "u1"), undo("r", 12, g1, "us-tx", "u1", "b")]);
    expect(u.u1.totalDiscoveries).toBe(1);
  });

  it("late finds count, in collaborative and competitive games", () => {
    for (const mode of ["collaborative", "competitive"]) {
      const u = preview([found("a", 10, g1, "us-tx", "u1"), found("b", 11, g1, "us-ca", "u1", true)], mode);
      expect(u.u1.totalDiscoveries).toBe(2);
    }
  });

  it("each player counts only their own finds; two players finding the same plate each count it", () => {
    const u = preview([found("a", 10, g1, "us-tx", "u1"), found("b", 11, g1, "us-tx", "u2"), found("c", 12, g1, "us-ca", "u2")]);
    expect(u.u1.totalDiscoveries).toBe(1);
    expect(u.u2.totalDiscoveries).toBe(2);
  });

  it("a late copy of a plate already found in that game adds nothing; a late new plate adds one", () => {
    const shared = { canonicalStatus: "ended", memberUserIds: ["u1"], gameDocs: [mockGameDoc(g1, "collaborative")] };
    const copy = previewLateReplayContribution({
      ...shared,
      activityEventDocs: [found("a", 10, g1, "us-ut", "u1"), found("b", 5, g1, "us-ut", "u1", true)],
    });
    expect(copy!.u1.totalDiscoveries).toBe(0);
    const fresh = previewLateReplayContribution({
      ...shared,
      activityEventDocs: [found("a", 10, g1, "us-ut", "u1"), found("b", 5, g1, "us-vt", "u1", true)],
    });
    expect(fresh!.u1.totalDiscoveries).toBe(1);
  });

  it("platesFoundByParticipant keys on player, game and plate, and skips a find with no player", () => {
    expect(
      platesFoundByParticipant([
        { participantId: "u1", gameInstanceId: g1, targetId: "us-tx" },
        { participantId: "u1", gameInstanceId: g1, targetId: "us-tx" },
        { participantId: "u1", gameInstanceId: g2, targetId: "us-tx" },
        { participantId: "u2", gameInstanceId: g1, targetId: "us-tx" },
        { participantId: "", gameInstanceId: g1, targetId: "us-ca" },
      ])
    ).toEqual({ u1: 2, u2: 1 });
  });

  // SCORE (`totalWeightedScore`) already counts late finds here; owner 2026-12-05: the phone must count them "like
  // the server does". Same cases and numbers as LifetimeStatsScoreLateFindsTests (Swift).
  it("SCORE: a late find on a new plate adds a point in both modes", () => {
    for (const mode of ["collaborative", "competitive"]) {
      expect(preview([found("a", 10, g1, "us-tx", "u1"), found("b", 20, g1, "us-ca", "u1", true)], mode, [g1]).u1.totalWeightedScore).toBe(2);
    }
  });

  it("SCORE: a late copy of a plate already found in that game adds nothing", () => {
    expect(preview([found("a", 10, g1, "us-ut", "u1"), found("b", 5, g1, "us-ut", "u1", true)], "collaborative", [g1]).u1.totalWeightedScore).toBe(1);
  });

  it("SCORE: collaborative, a late find of a partner's plate splits that plate's point", () => {
    const u = preview([found("a", 10, g1, "us-tx", "u2"), found("b", 20, g1, "us-tx", "u1", true)], "collaborative", [g1]);
    expect(u.u1.totalWeightedScore).toBe(0.5);
    expect(u.u2.totalWeightedScore).toBe(0.5);
  });

  it("SCORE: a plate logged twice in one game is one point", () => {
    expect(preview([found("a", 10, g1, "us-tx", "u1"), found("b", 15, g1, "us-tx", "u1")], "competitive", [g1]).u1.totalWeightedScore).toBe(1);
  });
});
