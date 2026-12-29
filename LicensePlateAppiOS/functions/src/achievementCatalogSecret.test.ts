import { describe, expect, it, vi } from "vitest";

vi.mock("./progressionCatalog.v1.json", () => ({
  default: {
    schemaVersion: 1,
    achievements: [
      { id: "secret_one", goal: 1, xpReward: 10, hidden: false, secret: true, evaluator: "founder" },
      { id: "switched_off", goal: 1, xpReward: 10, hidden: true, secret: true, evaluator: "founder" },
    ],
    rankLadder: { ranks: [] },
  },
}));

import { visibleAchievementCatalog } from "./achievementCatalogCore";
import { parseAchievementCandidates } from "./syncUserAchievementUnlocksCore";

describe("secret achievements", () => {
  it("sync like any other; only hidden ones are dropped", () => {
    expect(visibleAchievementCatalog().map((entry) => entry.id)).toEqual(["secret_one"]);
    const parsed = parseAchievementCandidates(
      [
        { achievementId: "secret_one", lastProgress: 1 },
        { achievementId: "switched_off", lastProgress: 1 },
      ],
      20
    );
    expect(parsed.ok && [...parsed.deduped.keys()]).toEqual(["secret_one"]);
  });
});
