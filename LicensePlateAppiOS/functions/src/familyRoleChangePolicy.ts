/**
 * Pure authorization for `changeFamilyMemberRole` (SRS L126, owner 2026-12-23).
 *
 * The owner's rule: "Captain is an adult, but the second one should be marked by the
 * creator." One Captain besides the creator; the creator gives the role and takes it back;
 * the member chosen holds a registered account and is neither a child nor a teen.
 *
 * Scout <-> wayfinder (stored `sergeant`) stays as it was: the creator or a Captain may
 * change it, and the two stored words give the same rights.
 *
 * No firebase imports: the callable reads the rows and passes the facts in.
 */

import {
  CAPTAIN_CHANGE_CREATOR_ONLY_REASON,
  CAPTAIN_LIMIT_REACHED_REASON,
  CAPTAIN_TARGET_IS_CHILD_REASON,
  CAPTAIN_TARGET_IS_TEEN_REASON,
  CAPTAIN_TARGET_NOT_REGISTERED_REASON,
} from "./callableRefusalReasons";

/** Captains a family may hold besides its creator (owner 2026-12-23: "One"). */
export const MAX_CAPTAINS_BESIDE_CREATOR = 1;

/** The roles `changeFamilyMemberRole` can give. Never `creator`, never `retired_general`. */
export const CHANGEABLE_FAMILY_ROLES: readonly string[] = ["scout", "sergeant", "captain"];

export interface FamilyMemberPermissions {
  canInvite: boolean;
  canEditSettings: boolean;
}

export type FamilyRoleChangeDecision =
  | { allowed: true; changed: boolean; permissions: FamilyMemberPermissions }
  | {
      allowed: false;
      code: "permission-denied" | "failed-precondition" | "invalid-argument";
      message: string;
      reason?: string;
    };

/** The stored `permissions` of a role: a manager's are on, everyone else's are off. */
export function permissionsForFamilyRole(role: string): FamilyMemberPermissions {
  const manager = role === "creator" || role === "captain";
  return { canInvite: manager, canEditSettings: manager };
}

export function decideFamilyRoleChange(args: {
  actorRole: string;
  currentRole: string;
  newRole: string;
  /** The target's group from `users/{uid}` and `users/{uid}/private/age` (child wins). */
  targetAgeGroup: "child" | "teen" | "adult";
  /** `users/{uid}.isRegistered !== false` (a guest's row says false). */
  targetIsRegistered: boolean;
  /** Members stored as `captain` in this family now (the creator is not one of them). */
  captainCount: number;
}): FamilyRoleChangeDecision {
  const { actorRole, currentRole, newRole } = args;

  if (actorRole !== "creator" && actorRole !== "captain") {
    return {
      allowed: false,
      code: "permission-denied",
      message: "Only Captains can change roles",
    };
  }
  if (!CHANGEABLE_FAMILY_ROLES.includes(newRole)) {
    return {
      allowed: false,
      code: "invalid-argument",
      message: "newRole must be scout, sergeant or captain",
    };
  }
  if (currentRole === "creator") {
    return {
      allowed: false,
      code: "permission-denied",
      message: "The family creator's role cannot be changed",
    };
  }
  if (!CHANGEABLE_FAMILY_ROLES.includes(currentRole)) {
    return {
      allowed: false,
      code: "failed-precondition",
      message: "This member's role cannot be changed",
    };
  }

  const touchesCaptain = newRole === "captain" || currentRole === "captain";
  if (touchesCaptain && actorRole !== "creator") {
    return {
      allowed: false,
      code: "permission-denied",
      message: "Only the family creator can give or take back the Captain role",
      reason: CAPTAIN_CHANGE_CREATOR_ONLY_REASON,
    };
  }

  if (newRole === currentRole) {
    return { allowed: true, changed: false, permissions: permissionsForFamilyRole(newRole) };
  }

  if (newRole === "captain") {
    if (args.targetAgeGroup === "child") {
      return {
        allowed: false,
        code: "failed-precondition",
        message: "A member marked as a child cannot be a Captain",
        reason: CAPTAIN_TARGET_IS_CHILD_REASON,
      };
    }
    if (args.targetAgeGroup === "teen") {
      return {
        allowed: false,
        code: "failed-precondition",
        message: "A member marked as a teen cannot be a Captain",
        reason: CAPTAIN_TARGET_IS_TEEN_REASON,
      };
    }
    if (!args.targetIsRegistered) {
      return {
        allowed: false,
        code: "failed-precondition",
        message: "A Captain needs a registered account",
        reason: CAPTAIN_TARGET_NOT_REGISTERED_REASON,
      };
    }
    if (args.captainCount >= MAX_CAPTAINS_BESIDE_CREATOR) {
      return {
        allowed: false,
        code: "failed-precondition",
        message: "This family already has its second Captain",
        reason: CAPTAIN_LIMIT_REACHED_REASON,
      };
    }
  }

  return { allowed: true, changed: true, permissions: permissionsForFamilyRole(newRole) };
}
