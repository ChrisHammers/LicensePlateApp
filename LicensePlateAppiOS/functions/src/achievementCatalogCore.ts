import catalogJson from "./progressionCatalog.v1.json";

export type AchievementEvaluator =
  | "ever_competitive_first_place"
  | "accepted_region_count"
  | "total_discoveries"
  | "win_streak"
  | "completed_trips"
  | "family_member"
  | "competitive_wins"
  | "royale_member"
  | "flawless"
  | "founder"
  // From `appliedProgressionScopes` keys.
  | "region_set_count"
  | "completed_games"
  | "full_clears"
  | "trip_wins"
  | "first_finder_count"
  | "trip_region_haul"
  | "trip_country_count"
  | "trip_region_groups"
  | "return_streak_best"
  | "days_played"
  | "seasons_played"
  | "podium_finishes"
  | "recap_shares"
  // From `achievementFacts`.
  | "voice_finds"
  | "find_hours"
  | "night_days"
  | "photo_finishes"
  | "comebacks"
  | "full_car_games"
  | "collab_games"
  | "quick_five"
  | "game_day_haul"
  | "long_days"
  | "family_trips"
  | "games_won_in_trip"
  | "trips_all_cleared"
  // From the app's hints in the sync call.
  | "gold_member"
  | "avatar_customized";

export type ProgressionCatalogItemKind =
  | "avatar"
  | "license_style"
  | "badge"
  | "background"
  | "ring"
  | "avatar_variant";

export interface ProgressionCatalogItemRef {
  kind: ProgressionCatalogItemKind;
  id: string;
}

export interface AchievementCatalogEntry {
  id: string;
  goal: number;
  xpReward: number;
  /** Switched off: never evaluated or synced. */
  hidden: boolean;
  evaluator: AchievementEvaluator;
  /** Left out of the app's list until earned. Never filter on it here: it syncs like any other. */
  secret?: boolean;
  /** `region_set_count`: the regions that count; absent = every region. */
  regionIds?: string[];
  /** `trip_region_groups`: one trip needs a region of EVERY group. */
  regionGroups?: string[][];
  /** `find_hours`: the phone-local hours (0..23) that count; absent = all 24. */
  hours?: number[];
  item?: ProgressionCatalogItemRef;
}

export interface RankCatalogEntry {
  level: number;
  titleKey: string;
  xpRequired: number;
  unlocks: { titleKey: string; icon: string; kind: string; item?: ProgressionCatalogItemRef }[];
}

export interface ProgressionCatalogJson {
  schemaVersion: number;
  achievements: AchievementCatalogEntry[];
  rankLadder: { ranks: RankCatalogEntry[] };
}

const catalog = catalogJson as ProgressionCatalogJson;

export function visibleAchievementCatalog(): AchievementCatalogEntry[] {
  return catalog.achievements.filter((entry) => !entry.hidden);
}

export function achievementCatalogEntry(id: string): AchievementCatalogEntry | undefined {
  return catalog.achievements.find((entry) => entry.id === id);
}

export function isKnownVisibleAchievementId(id: string): boolean {
  const entry = achievementCatalogEntry(id);
  return !!entry && !entry.hidden;
}
