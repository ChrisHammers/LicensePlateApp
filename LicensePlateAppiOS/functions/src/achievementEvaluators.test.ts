/** Every evaluator over fixture entries: at the goal, one below, and what must not count. */
import { describe, expect, it } from "vitest";
import type { AchievementCatalogEntry, AchievementEvaluator } from "./achievementCatalogCore";
import { parseAchievementFacts } from "./achievementFactsCore";
import { evaluateAchievement, type AchievementEvaluationContext } from "./achievementProgressCore";
import { returnStreakDailyScopeKey } from "./claimReturnStreakDailyXpCore";
import { PK } from "./payloadKeys";
import {
  baseRegionDiscoveryScopeKey,
  competitiveFirstFinderScopeKey,
  competitivePlaceScopeKey,
  firstFindOfDayScopeKey,
  gameEndedScopeKey,
  gameFullClearScopeKey,
  lifetimeUniqueRegionScopeKey,
  tripCompetitiveFirstScopeKey,
  tripEndedScopeKey,
} from "./progressionCore";
import { recapSharedScopeKey } from "./recordTripRecapSharedCore";
import { buildEvaluationContextFromFirestore } from "./syncUserAchievementUnlocksCore";

const U = "uid1";

function entry(
  evaluator: AchievementEvaluator,
  goal: number,
  params: Partial<AchievementCatalogEntry> = {}
): AchievementCatalogEntry {
  return { id: `fixture_${evaluator}`, goal, xpReward: 0, hidden: false, evaluator, ...params };
}

function context(input: {
  scopes?: string[];
  facts?: Record<string, unknown>;
  hints?: Record<string, unknown>;
}): AchievementEvaluationContext {
  return buildEvaluationContextFromFirestore(
    {
      appliedProgressionScopes: Object.fromEntries((input.scopes ?? []).map((k) => [k, "ts"])),
      achievementFacts: input.facts,
    },
    false,
    undefined,
    {},
    input.hints
  );
}

function expectGoal(
  evaluator: AchievementEvaluator,
  ctx: AchievementEvaluationContext,
  progress: number,
  params: Partial<AchievementCatalogEntry> = {}
): void {
  expect(evaluateAchievement(entry(evaluator, progress, params), ctx)).toEqual({
    progress,
    unlocked: true,
  });
  expect(evaluateAchievement(entry(evaluator, progress + 1, params), ctx)).toEqual({
    progress,
    unlocked: false,
  });
}

const base = (sessionId: string, game: string, regionId: string) =>
  baseRegionDiscoveryScopeKey({
    userId: U,
    sessionId,
    payload: { [PK.gameInstanceId]: game, [PK.regionId]: regionId },
  })!;
const firstFinder = (sessionId: string, game: string, regionId: string) =>
  competitiveFirstFinderScopeKey({
    userId: U,
    sessionId,
    payload: { [PK.gameInstanceId]: game, [PK.regionId]: regionId },
  })!;
const streak = (...days: string[]) => days.map((d) => returnStreakDailyScopeKey(U, d));
const played = (...days: string[]) => days.map((d) => firstFindOfDayScopeKey(U, d));

describe("evaluators over progression scopes", () => {
  it("region_set_count: listed regions only, all without a list, each once", () => {
    const ctx = context({
      scopes: ["us-ca", "us-me", "ca-bc"].map((r) => lifetimeUniqueRegionScopeKey(U, r)),
    });
    expectGoal("region_set_count", ctx, 3);
    expectGoal("region_set_count", ctx, 2, { regionIds: ["us-ca", "us-ca", "us-me", "us-tx"] });
    expectGoal("region_set_count", ctx, 0, { regionIds: ["mx-yuc"] });
    expectGoal("region_set_count", ctx, 0, { regionIds: [] });
  });

  it("completed_games, full_clears, trip_wins, recap_shares count only their own scope", () => {
    const ctx = context({
      scopes: [
        ...["g1", "g2", "g3", "g4"].map((g) => gameEndedScopeKey(U, g)),
        ...["g1", "g2", "g3"].map((g) => gameFullClearScopeKey(U, g)),
        ...["s1", "s2"].map((s) => tripCompetitiveFirstScopeKey(U, s)),
        recapSharedScopeKey(U, "s1"),
        tripEndedScopeKey(U, "s1"),
        "game_ended|v2|uid1|g9",
        "game_ended|v1|uid1",
      ],
    });
    expectGoal("completed_games", ctx, 4);
    expectGoal("full_clears", ctx, 3);
    expectGoal("trip_wins", ctx, 2);
    expectGoal("recap_shares", ctx, 1);
  });

  it("first_finder_count does not count base discoveries", () => {
    const ctx = context({
      scopes: [firstFinder("s", "g", "us-ca"), firstFinder("s", "g2", "us-ca"), base("s", "g", "us-ca")],
    });
    expectGoal("first_finder_count", ctx, 2);
  });

  it("podium_finishes counts places 1, 2 and 3", () => {
    const ctx = context({
      scopes: [
        competitivePlaceScopeKey(U, "g1", 1),
        competitivePlaceScopeKey(U, "g2", 2),
        competitivePlaceScopeKey(U, "g3", 3),
        "competitive_place|4|v1|uid1|g4",
      ],
    });
    expectGoal("podium_finishes", ctx, 3);
  });

  it("trip_region_haul and trip_country_count take the best single trip, regions once per trip", () => {
    const ctx = context({
      scopes: [
        base("s1", "g1", "us-ca"),
        base("s1", "g2", "us-ca"),
        base("s1", "g2", "us-me"),
        base("s1", "g2", "us-tx"),
        base("s2", "g3", "ca-bc"),
        base("s2", "g3", "mx-yuc"),
        firstFinder("s2", "g3", "us-ny"),
      ],
    });
    expectGoal("trip_region_haul", ctx, 3);
    expectGoal("trip_country_count", ctx, 2);
  });

  it("trip_region_groups needs every group inside ONE trip", () => {
    const regionGroups = [["us-me", "us-ny"], ["us-ca", "us-or"]];
    const split = context({ scopes: [base("s1", "g", "us-me"), base("s2", "g", "us-ca")] });
    expectGoal("trip_region_groups", split, 0, { regionGroups });
    const joined = context({ scopes: [base("s1", "g1", "us-ny"), base("s1", "g2", "us-or")] });
    expectGoal("trip_region_groups", joined, 1, { regionGroups });
    expectGoal("trip_region_groups", joined, 0);
    expectGoal("trip_region_groups", joined, 0, { regionGroups: [...regionGroups, []] });
  });

  it("return_streak_best is the longest run of paid days plus one", () => {
    expectGoal("return_streak_best", context({}), 0);
    expectGoal("return_streak_best", context({ scopes: streak("2026-08-14") }), 2);
    // Over a month end and a leap day, unordered; a later shorter run does not replace it.
    expectGoal(
      "return_streak_best",
      context({
        scopes: streak("2028-03-01", "2028-02-28", "2028-02-29", "2028-03-05", "2028-03-06"),
      }),
      4
    );
    expectGoal("return_streak_best", context({ scopes: streak("2026-02-30", "2026-13-01") }), 0);
  });

  it("days_played and seasons_played read real calendar days", () => {
    const ctx = context({
      scopes: played("2026-12-01", "2027-02-28", "2027-03-01", "2027-08-31", "2027-02-30"),
    });
    expectGoal("days_played", ctx, 4);
    expectGoal("seasons_played", ctx, 3);
    expectGoal(
      "seasons_played",
      context({ scopes: played("2026-02-01", "2026-05-31", "2027-06-01", "2027-11-30") }),
      4
    );
  });
});

describe("evaluators over achievement facts", () => {
  const cases: [AchievementEvaluator, string][] = [
    ["voice_finds", "voiceFinds"],
    ["photo_finishes", "photoFinishes"],
    ["comebacks", "comebacks"],
    ["full_car_games", "fullCarGames"],
    ["collab_games", "collabGames"],
    ["win_streak", "bestWinStreak"],
    ["flawless", "flawlessTrips"],
    ["quick_five", "quickFiveGames"],
    ["game_day_haul", "bestGameDayHaul"],
    ["long_days", "longDayGames"],
    ["family_trips", "familyTrips"],
    ["games_won_in_trip", "gamesWonInTripBest"],
    ["trips_all_cleared", "tripsAllCleared"],
  ];
  for (const [evaluator, fact] of cases) {
    it(`${evaluator} reads ${fact}`, () => {
      expectGoal(evaluator, context({ facts: { [fact]: 5 } }), 5);
      expectGoal(evaluator, context({}), 0);
      expectGoal(evaluator, context({ facts: { [fact]: "5" } }), 0);
    });
  }

  it("win_streak ignores the current streak", () => {
    expectGoal("win_streak", context({ facts: { currentWinStreak: 9, bestWinStreak: 3 } }), 3);
  });

  it("find_hours counts the listed hours, all 24 without a list", () => {
    const facts = { hoursSeen: { "0": true, "4": true, "5": true, "23": true, "24": true, "7": false } };
    expectGoal("find_hours", context({ facts }), 4);
    expectGoal("find_hours", context({ facts }), 2, { hours: [4, 5, 6] });
    expectGoal("find_hours", context({ facts }), 1, { hours: [0, 0] });
  });

  it("night_days counts days", () => {
    expectGoal(
      "night_days",
      context({ facts: { nightDays: { "2026-08-14": true, "2026-08-15": true, junk: true } } }),
      2
    );
  });
});

describe("evaluators over the app's hints", () => {
  it("gold_member and avatar_customized need their own hint", () => {
    expectGoal("gold_member", context({ hints: { isGold: true } }), 1);
    expectGoal("gold_member", context({ hints: { isRoyale: true } }), 0);
    expectGoal("avatar_customized", context({ hints: { avatarCustomized: true } }), 1);
    expectGoal("avatar_customized", context({}), 0);
  });
});

it("an evaluator this server does not know never unlocks, even at goal 0", () => {
  const unknown = entry("invented" as AchievementEvaluator, 0);
  expect(evaluateAchievement(unknown, context({}))).toEqual({ progress: 0, unlocked: false });
  expect(parseAchievementFacts([]).voiceFinds).toBe(0);
});
