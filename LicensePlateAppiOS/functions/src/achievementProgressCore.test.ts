import { describe, expect, it } from "vitest";
import { achievementCatalogEntry } from "./achievementCatalogCore";
import {
  AchievementEvaluationContext,
  evaluateAchievement,
} from "./achievementProgressCore";
import { parseAchievementFacts } from "./achievementFactsCore";
import { achievementUnlockScopeKey } from "./progressionCore";

const baseContext = (): AchievementEvaluationContext => ({
  progression: {
    totalXp: 0,
    competitiveFirstPlaceFinishes: 0,
    everCompetitiveFirstPlace: false,
  },
  lifetimeStats: null,
  isFamilyMember: false,
  scopeKeys: [],
  facts: parseAchievementFacts(undefined),
  isRoyale: false,
  isGold: false,
  isAvatarCustomized: false,
  isFounder: false,
});

describe("achievementProgressCore", () => {
  it("first_win unlocks from everCompetitiveFirstPlace", () => {
    const entry = achievementCatalogEntry("first_win");
    expect(entry).toBeTruthy();
    const ctx = baseContext();
    ctx.progression.everCompetitiveFirstPlace = true;
    const result = evaluateAchievement(entry!, ctx);
    expect(result.unlocked).toBe(true);
    expect(result.progress).toBe(1);
  });

  it("trips_10 unlocks from completed trips", () => {
    const entry = achievementCatalogEntry("trips_10");
    expect(entry).toBeTruthy();
    const ctx = baseContext();
    ctx.lifetimeStats = { totalCompletedTrips: 10, totalDiscoveries: 0 };
    const result = evaluateAchievement(entry!, ctx);
    expect(result.unlocked).toBe(true);
    expect(result.progress).toBe(10);
  });

  it("explorer_10 counts different regions, never finds", () => {
    const entry = achievementCatalogEntry("explorer_10")!;
    const ctx = baseContext();
    // Ten finds of one state are one state.
    ctx.scopeKeys = [
      "lifetime_unique_region|v1|uid1|us-oh",
      ...Array.from({ length: 10 }, (_, g) => `xp_scope|v1|uid1|s|g${g}|us-oh|base_region_discovery`),
    ];
    expect(evaluateAchievement(entry, ctx)).toEqual({ progress: 1, unlocked: false });
  });

  it("streak_5 and flawless read their own facts only, never the other counters", () => {
    const streak = achievementCatalogEntry("streak_5");
    const flawless = achievementCatalogEntry("flawless");
    expect(streak).toBeTruthy();
    expect(flawless).toBeTruthy();
    const ctx = baseContext();
    ctx.progression.everCompetitiveFirstPlace = true;
    ctx.progression.competitiveFirstPlaceFinishes = 200;
    ctx.lifetimeStats = { totalCompletedTrips: 100, totalDiscoveries: 5000 };
    ctx.isFamilyMember = true;
    ctx.isRoyale = true;
    ctx.isFounder = true;
    expect(evaluateAchievement(streak!, ctx).unlocked).toBe(false);
    expect(evaluateAchievement(flawless!, ctx).unlocked).toBe(false);
  });
});

describe("achievementUnlockScopeKey", () => {
  it("is stable per user and achievement", () => {
    expect(achievementUnlockScopeKey("uid1", "first_win")).toBe(
      "achievement_xp|v1|uid1|first_win"
    );
  });
});
