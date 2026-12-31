import { AchievementCatalogEntry } from "./achievementCatalogCore";
import type { AchievementFacts } from "./achievementFactsCore";
import {
  countryOfRegion,
  dayNumber,
  findScopes,
  longestDayRun,
  podiumScopeCount,
  regionsByTrip,
  scopeValues,
  seasonCount,
  type ProgressionScopeKeys,
} from "./progressionScopeReaders";

export type AchievementProgressionSnapshot = {
  totalXp: number;
  competitiveFirstPlaceFinishes: number;
  everCompetitiveFirstPlace: boolean;
};

export type AchievementLifetimeStatsSnapshot = {
  totalCompletedTrips: number;
  totalDiscoveries: number;
};

export type AchievementEvaluationContext = {
  progression: AchievementProgressionSnapshot;
  lifetimeStats: AchievementLifetimeStatsSnapshot | null;
  isFamilyMember: boolean;
  /** Keys of `user_progression/{uid}.appliedProgressionScopes`. */
  scopeKeys: ProgressionScopeKeys;
  /** `user_progression/{uid}.achievementFacts`. */
  facts: AchievementFacts;
  isRoyale: boolean;
  isGold: boolean;
  isAvatarCustomized: boolean;
  isFounder: boolean;
};

export type AchievementEvaluationResult = {
  progress: number;
  unlocked: boolean;
};

/**
 * The evaluators that count the per-find marks (`findScopes`, `regionsByTrip`). SRS L140: on a
 * thinned record those marks are completed from the payment documents before one of these runs
 * (`syncUserAchievementUnlocks`). Pinned against the catalog by `progressRecordThinning.test.ts`.
 */
export const EVALUATORS_READING_FIND_MARKS: ReadonlySet<string> = new Set([
  "first_finder_count",
  "trip_region_haul",
  "trip_country_count",
  "trip_region_groups",
]);

/** Most of `measure` over the player's trips; 0 without a trip. */
function bestTrip(ctx: AchievementEvaluationContext, measure: (regions: Set<string>) => number): number {
  return Math.max(0, ...regionsByTrip(ctx.scopeKeys).map(measure));
}

/** The number compared with the entry's goal; null for an evaluator this server does not know. */
function achievementProgress(
  entry: AchievementCatalogEntry,
  ctx: AchievementEvaluationContext
): number | null {
  const { scopeKeys, facts } = ctx;
  switch (entry.evaluator) {
    case "ever_competitive_first_place":
      return ctx.progression.everCompetitiveFirstPlace ? 1 : 0;
    case "total_discoveries":
      return Math.max(0, ctx.lifetimeStats?.totalDiscoveries ?? 0);
    case "completed_trips":
      return Math.max(0, ctx.lifetimeStats?.totalCompletedTrips ?? 0);
    case "competitive_wins":
      return Math.max(0, ctx.progression.competitiveFirstPlaceFinishes);
    case "family_member":
      return ctx.isFamilyMember ? 1 : 0;
    case "royale_member":
      return ctx.isRoyale ? 1 : 0;
    case "gold_member":
      return ctx.isGold ? 1 : 0;
    case "founder":
      return ctx.isFounder ? 1 : 0;
    case "avatar_customized":
      return ctx.isAvatarCustomized ? 1 : 0;

    case "region_set_count": {
      const found = new Set(scopeValues(scopeKeys, "lifetime_unique_region"));
      if (!entry.regionIds) return found.size;
      return [...new Set(entry.regionIds)].filter((id) => found.has(id)).length;
    }
    case "completed_games":
      return scopeValues(scopeKeys, "game_ended").length;
    case "full_clears":
      return scopeValues(scopeKeys, "game_full_clear").length;
    case "trip_wins":
      return scopeValues(scopeKeys, "trip_competitive_first").length;
    case "recap_shares":
      return scopeValues(scopeKeys, "recap_shared").length;
    case "first_finder_count":
      return findScopes(scopeKeys, "competitive_first_finder").length;
    case "podium_finishes":
      return podiumScopeCount(scopeKeys);
    case "trip_region_haul":
      return bestTrip(ctx, (regions) => regions.size);
    case "trip_country_count":
      return bestTrip(
        ctx,
        (regions) => new Set([...regions].map(countryOfRegion).filter((c) => c !== null)).size
      );
    case "trip_region_groups": {
      const groups = entry.regionGroups ?? [];
      if (groups.length === 0) return 0;
      return bestTrip(ctx, (regions) =>
        groups.every((group) => group.some((id) => regions.has(id))) ? 1 : 0
      );
    }
    case "return_streak_best": {
      // Streak XP is paid from streak day 2, so N paid days in a row are a streak of N + 1.
      const run = longestDayRun(scopeValues(scopeKeys, "return_streak_daily"));
      return run > 0 ? run + 1 : 0;
    }
    case "days_played":
      return scopeValues(scopeKeys, "first_find_of_day").filter((day) => dayNumber(day) !== null)
        .length;
    case "seasons_played":
      return seasonCount(scopeValues(scopeKeys, "first_find_of_day"));

    case "voice_finds":
      return facts.voiceFinds;
    case "find_hours": {
      const seen = Object.keys(facts.hoursSeen);
      const hours = entry.hours;
      return hours ? seen.filter((hour) => hours.includes(Number(hour))).length : seen.length;
    }
    case "night_days":
      return Object.keys(facts.nightDays).length;
    case "photo_finishes":
      return facts.photoFinishes;
    case "comebacks":
      return facts.comebacks;
    case "full_car_games":
      return facts.fullCarGames;
    case "collab_games":
      return facts.collabGames;
    case "win_streak":
      return facts.bestWinStreak;
    case "flawless":
      return facts.flawlessTrips;
    case "quick_five":
      return facts.quickFiveGames;
    case "game_day_haul":
      return facts.bestGameDayHaul;
    case "long_days":
      return facts.longDayGames;
    case "family_trips":
      return facts.familyTrips;
    case "games_won_in_trip":
      return facts.gamesWonInTripBest;
    case "trips_all_cleared":
      return facts.tripsAllCleared;
    default:
      return null;
  }
}

export function evaluateAchievement(
  entry: AchievementCatalogEntry,
  ctx: AchievementEvaluationContext
): AchievementEvaluationResult {
  const progress = achievementProgress(entry, ctx);
  if (progress === null) return { progress: 0, unlocked: false };
  return { progress, unlocked: progress >= entry.goal };
}
