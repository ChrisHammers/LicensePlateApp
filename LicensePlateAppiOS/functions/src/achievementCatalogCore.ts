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
  | "founder";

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
  regionIds?: string[];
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
