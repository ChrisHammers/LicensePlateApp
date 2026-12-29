import { describe, expect, it } from "vitest";
import {
  achievementFactsUpdate,
  findFacts,
  gameEndFacts,
  mostFindsWithin,
  tripEndFacts,
  type GameFind,
} from "./achievementFactsCore";

const MIN = 60_000;
const HOUR = 60 * MIN;

describe("findFacts", () => {
  it("voice only for the voice input method", () => {
    expect(findFacts({ inputMethod: "voice" })).toEqual({ counters: ["voiceFinds"] });
    expect(findFacts({ inputMethod: "list" })).toBeUndefined();
  });

  it("night is 22:00 to 03:59", () => {
    const night = Array.from({ length: 24 }, (_, h) => String(h)).filter(
      (h) => findFacts({ xpLocalHour: h, xpDayKey: "2026-08-14" })?.nightDay !== undefined
    );
    expect(night).toEqual(["0", "1", "2", "3", "22", "23"]);
  });

  it("a malformed hour gives nothing; a malformed day gives the hour but no night", () => {
    for (const bad of ["24", "-1", "07", "3.5", "", "x", " 3"]) {
      expect(findFacts({ xpLocalHour: bad, xpDayKey: "2026-08-14" })).toBeUndefined();
    }
    expect(findFacts({ xpLocalHour: "23", xpDayKey: "2026-8-14" })).toEqual({ hourSeen: "23" });
    expect(findFacts({ xpLocalHour: "23" })).toEqual({ hourSeen: "23" });
  });
});

describe("achievementFactsUpdate", () => {
  it("is null without a change and never holds an empty map", () => {
    expect(achievementFactsUpdate(undefined, [])).toBeNull();
    expect(achievementFactsUpdate({ bestGameDayHaul: 4 }, [{ maximums: { bestGameDayHaul: 4 } }])).toBeNull();
    expect(achievementFactsUpdate({ voiceFinds: 2 }, [{ counters: ["voiceFinds"] }])).toEqual({
      voiceFinds: 3,
    });
  });

  it("streak: wins extend, a loss resets current and keeps best", () => {
    let facts: Record<string, unknown> = {};
    for (const competitiveResult of ["won", "won", "lost", "won"] as const) {
      facts = { ...facts, ...achievementFactsUpdate(facts, [{ competitiveResult }]) };
    }
    expect(facts).toEqual({ currentWinStreak: 1, bestWinStreak: 2 });
  });
});

describe("mostFindsWithin", () => {
  it("includes both ends of the window", () => {
    expect(mostFindsWithin([0, 5, 10], 10)).toBe(3);
    expect(mostFindsWithin([0, 5, 11], 10)).toBe(2);
    expect(mostFindsWithin([], 10)).toBe(0);
  });
});

function find(participantId: string, regionId: string, atMs: number, dayKey: string | null = null): GameFind {
  return { participantId, regionId, atMs, dayKey };
}

function end(overrides: Partial<Parameters<typeof gameEndFacts>[0]> = {}) {
  return gameEndFacts({
    uid: "me",
    isCompetitive: true,
    memberCount: 2,
    finds: [],
    winners: [],
    finalScores: [],
    halfScores: null,
    ...overrides,
  });
}
const scores = (...values: [string, number][]) =>
  values.map(([participantId, weightedScore]) => ({ participantId, weightedScore }));

describe("gameEndFacts", () => {
  it("full car at three members, collaborative game with another member", () => {
    expect(end({ memberCount: 2 })).toBeUndefined();
    expect(end({ memberCount: 3 })).toEqual({ counters: ["fullCarGames"] });
    expect(end({ isCompetitive: false, memberCount: 1 })).toBeUndefined();
    expect(end({ isCompetitive: false, memberCount: 2 })).toEqual({ counters: ["collabGames"] });
    expect(end({ isCompetitive: false, memberCount: 3 })).toEqual({ counters: ["collabGames"] });
  });

  it("photo finish: 10 points or more, second at most 1 behind, a tie counts", () => {
    const won = (own: number, other: number) =>
      end({ winners: ["me"], finalScores: scores(["me", own], ["you", other]) })?.counters ?? [];
    expect(won(10, 9)).toEqual(["photoFinishes"]);
    expect(won(10, 10)).toEqual(["photoFinishes"]);
    expect(won(10, 8)).toEqual([]);
    expect(won(9, 9)).toEqual([]);
    expect(
      end({ winners: ["you"], finalScores: scores(["me", 10], ["you", 11]) })
    ).toEqual({ competitiveResult: "lost" });
  });

  it("comeback: strictly behind with two; also last, a tie for last included, with three", () => {
    const comeback = (memberCount: number, half: [string, number][]) =>
      (
        end({
          memberCount,
          winners: ["me"],
          finalScores: scores(["me", 15], ["you", 5]),
          halfScores: scores(...half),
        })?.counters ?? []
      ).includes("comebacks");
    expect(comeback(2, [["me", 4], ["you", 6]])).toBe(true);
    expect(comeback(2, [["me", 5], ["you", 5]])).toBe(false);
    expect(comeback(3, [["me", 2], ["you", 2], ["they", 6]])).toBe(true);
    expect(comeback(3, [["me", 3], ["you", 2], ["they", 5]])).toBe(false);
    expect(comeback(3, [["me", 4], ["you", 4], ["they", 4]])).toBe(false);
  });

  it("quick five: five own finds within exactly 10 minutes, no longer", () => {
    const run = (last: number, owner = "me") =>
      end({
        finds: [0, 1, 2, 3].map((i) => find("me", `r${i}`, i * MIN)).concat(find(owner, "r4", last)),
      })?.counters ?? [];
    expect(run(10 * MIN)).toEqual(["quickFiveGames"]);
    expect(run(10 * MIN + 1)).toEqual([]);
    expect(run(5 * MIN, "you")).toEqual([]);
  });

  it("day haul: the best 24 hours, both ends included", () => {
    const haul = (last: number) =>
      end({ finds: [find("me", "a", 0), find("me", "b", HOUR), find("me", "c", last)] })?.maximums;
    expect(haul(24 * HOUR)).toEqual({ bestGameDayHaul: 3 });
    expect(haul(24 * HOUR + 1)).toEqual({ bestGameDayHaul: 2 });
  });

  it("long day: 12 hours apart under one device day", () => {
    const long = (gap: number, secondDay: string | null) =>
      (
        end({ finds: [find("me", "a", 0, "2026-08-14"), find("me", "b", gap, secondDay)] })
          ?.counters ?? []
      ).includes("longDayGames");
    expect(long(12 * HOUR, "2026-08-14")).toBe(true);
    expect(long(12 * HOUR - 1, "2026-08-14")).toBe(false);
    expect(long(13 * HOUR, "2026-08-15")).toBe(false);
    expect(long(13 * HOUR, null)).toBe(false);
  });
});

describe("tripEndFacts", () => {
  const trip = (overrides: Partial<Parameters<typeof tripEndFacts>[0]>) =>
    tripEndFacts({
      uid: "me",
      winnersByCompetitiveGame: [],
      tripGameIds: [],
      clearedGameIds: new Set(),
      memberUserIds: ["me", "a", "b"],
      familyIdByUserId: {},
      ...overrides,
    });

  it("flawless needs three games and all of them won; a tie is a win", () => {
    expect(trip({ winnersByCompetitiveGame: [["me"], ["me"]] })).toEqual({
      maximums: { gamesWonInTripBest: 2 },
    });
    expect(trip({ winnersByCompetitiveGame: [["me"], ["a", "me"], ["me"]] })).toEqual({
      counters: ["flawlessTrips"],
      maximums: { gamesWonInTripBest: 3 },
    });
    expect(trip({ winnersByCompetitiveGame: [["me"], ["me"], ["me"], []] })).toEqual({
      maximums: { gamesWonInTripBest: 3 },
    });
  });

  it("family trip needs three members of MY family", () => {
    expect(trip({ familyIdByUserId: { me: "f", a: "f", b: "f" } })?.counters).toEqual(["familyTrips"]);
    expect(trip({ familyIdByUserId: { me: "f", a: "f", b: "other" } })).toBeUndefined();
    expect(trip({ familyIdByUserId: { a: "f", b: "f" } })).toBeUndefined();
  });

  it("all cleared needs two games and every one cleared", () => {
    const cleared = (games: string[], done: string[]) =>
      trip({ tripGameIds: games, clearedGameIds: new Set(done) });
    expect(cleared(["g1", "g2"], ["g1", "g2"])?.counters).toEqual(["tripsAllCleared"]);
    expect(cleared(["g1", "g2"], ["g1"])).toBeUndefined();
    expect(cleared(["g1"], ["g1"])).toBeUndefined();
  });
});
