import { readFileSync } from "fs";
import { dirname, join } from "path";
import { fileURLToPath } from "url";
import { describe, expect, it } from "vitest";
import {
  achievementCatalogEntry,
  visibleAchievementCatalog,
  type AchievementCatalogEntry,
} from "./achievementCatalogCore";
import { parseAchievementFacts } from "./achievementFactsCore";
import {
  AchievementEvaluationContext,
  evaluateAchievement,
} from "./achievementProgressCore";

type FixtureCase = {
  achievementId: string;
  /** Only for an evaluator no catalog entry uses yet. */
  entry?: Pick<AchievementCatalogEntry, "evaluator" | "goal">;
  inputs: {
    progression: {
      everCompetitiveFirstPlace?: boolean;
      competitiveFirstPlaceFinishes?: number;
    } | null;
    lifetimeStats: {
      totalCompletedTrips?: number;
      totalDiscoveries?: number;
    } | null;
    isFamilyMember: boolean;
    isRoyale: boolean;
    isGold: boolean;
    isFounder: boolean;
    isAvatarCustomized: boolean;
    scopeKeys: string[];
    /** As stored in `user_progression/{uid}.achievementFacts`. */
    facts: Record<string, unknown>;
  };
  expected: { progress: number; unlocked: boolean };
};

type FixtureFile = { cases: FixtureCase[] };

const fixturePath = join(
  dirname(fileURLToPath(import.meta.url)),
  "../../LicensePlateAppTests/Fixtures/AchievementEvaluatorParityFixtures.json"
);
const fixture = JSON.parse(readFileSync(fixturePath, "utf8")) as FixtureFile;

function toEvaluationContext(inputs: FixtureCase["inputs"]): AchievementEvaluationContext {
  return {
    progression: {
      totalXp: 0,
      competitiveFirstPlaceFinishes: inputs.progression?.competitiveFirstPlaceFinishes ?? 0,
      everCompetitiveFirstPlace: inputs.progression?.everCompetitiveFirstPlace ?? false,
    },
    lifetimeStats: inputs.lifetimeStats
      ? {
          totalCompletedTrips: inputs.lifetimeStats.totalCompletedTrips ?? 0,
          totalDiscoveries: inputs.lifetimeStats.totalDiscoveries ?? 0,
        }
      : null,
    isFamilyMember: inputs.isFamilyMember,
    scopeKeys: inputs.scopeKeys,
    facts: parseAchievementFacts(inputs.facts),
    isRoyale: inputs.isRoyale,
    isGold: inputs.isGold,
    isAvatarCustomized: inputs.isAvatarCustomized,
    isFounder: inputs.isFounder,
  };
}

describe("achievementEvaluatorParity", () => {
  for (const testCase of fixture.cases) {
    it(`${testCase.achievementId} at progress ${testCase.expected.progress} matches fixture`, () => {
      const entry: AchievementCatalogEntry | undefined = testCase.entry
        ? { id: testCase.achievementId, xpReward: 0, hidden: false, ...testCase.entry }
        : achievementCatalogEntry(testCase.achievementId);
      expect(entry).toBeTruthy();
      expect(evaluateAchievement(entry!, toEvaluationContext(testCase.inputs))).toEqual(
        testCase.expected
      );
    });
  }

  it("has a case at the goal and one below for every achievement", () => {
    const catalog = visibleAchievementCatalog();
    expect(catalog).toHaveLength(64);
    for (const { id, goal } of catalog) {
      const progress = fixture.cases
        .filter((c) => c.achievementId === id)
        .map((c) => c.expected.progress);
      expect(progress, id).toEqual([goal, goal - 1]);
    }
  });
});
