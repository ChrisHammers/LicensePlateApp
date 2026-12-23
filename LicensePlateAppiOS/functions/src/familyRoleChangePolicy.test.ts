/**
 * SRS L126 (owner 2026-12-23): the second Captain. Every rule of `changeFamilyMemberRole` as a
 * pure decision; the callable is pinned in `secondCaptain.test.ts`.
 */

import { describe, it, expect } from "vitest";
import {
  CHANGEABLE_FAMILY_ROLES,
  MAX_CAPTAINS_BESIDE_CREATOR,
  decideFamilyRoleChange,
  permissionsForFamilyRole,
} from "./familyRoleChangePolicy";
import {
  CAPTAIN_CHANGE_CREATOR_ONLY_REASON,
  CAPTAIN_LIMIT_REACHED_REASON,
  CAPTAIN_TARGET_IS_CHILD_REASON,
  CAPTAIN_TARGET_IS_TEEN_REASON,
  CAPTAIN_TARGET_NOT_REGISTERED_REASON,
} from "./callableRefusalReasons";

type Args = Parameters<typeof decideFamilyRoleChange>[0];

/** The creator naming an adult with an account, in a family with no Captain yet. */
function args(overrides: Partial<Args> = {}): Args {
  return {
    actorRole: "creator",
    currentRole: "scout",
    newRole: "captain",
    targetAgeGroup: "adult",
    targetIsRegistered: true,
    captainCount: 0,
    ...overrides,
  };
}

const MANAGER_ON = { canInvite: true, canEditSettings: true };
const MANAGER_OFF = { canInvite: false, canEditSettings: false };

describe("the constants", () => {
  it("one Captain besides the creator (owner 2026-12-23)", () => {
    expect(MAX_CAPTAINS_BESIDE_CREATOR).toBe(1);
  });

  it("the call gives scout, sergeant or captain, never creator or retired_general", () => {
    expect([...CHANGEABLE_FAMILY_ROLES].sort()).toEqual(["captain", "scout", "sergeant"]);
  });

  it("a manager's stored permissions are on, everyone else's are off", () => {
    expect(permissionsForFamilyRole("creator")).toEqual(MANAGER_ON);
    expect(permissionsForFamilyRole("captain")).toEqual(MANAGER_ON);
    for (const role of ["scout", "sergeant", "retired_general", ""]) {
      expect(permissionsForFamilyRole(role)).toEqual(MANAGER_OFF);
    }
  });
});

describe("naming a Captain", () => {
  it.each(["scout", "sergeant"])("the creator names an adult stored as %s", (currentRole) => {
    expect(decideFamilyRoleChange(args({ currentRole }))).toEqual({
      allowed: true,
      changed: true,
      permissions: MANAGER_ON,
    });
  });

  it("a Captain cannot name a Captain", () => {
    expect(decideFamilyRoleChange(args({ actorRole: "captain" }))).toEqual({
      allowed: false,
      code: "permission-denied",
      message: "Only the family creator can give or take back the Captain role",
      reason: CAPTAIN_CHANGE_CREATOR_ONLY_REASON,
    });
  });

  it("a member marked as a child is refused with its own reason", () => {
    expect(decideFamilyRoleChange(args({ targetAgeGroup: "child" }))).toEqual({
      allowed: false,
      code: "failed-precondition",
      message: "A member marked as a child cannot be a Captain",
      reason: CAPTAIN_TARGET_IS_CHILD_REASON,
    });
  });

  it("a member marked as a teen is refused with its own reason", () => {
    expect(decideFamilyRoleChange(args({ targetAgeGroup: "teen" }))).toEqual({
      allowed: false,
      code: "failed-precondition",
      message: "A member marked as a teen cannot be a Captain",
      reason: CAPTAIN_TARGET_IS_TEEN_REASON,
    });
  });

  it("a member who plays without an account is refused with its own reason", () => {
    expect(decideFamilyRoleChange(args({ targetIsRegistered: false }))).toEqual({
      allowed: false,
      code: "failed-precondition",
      message: "A Captain needs a registered account",
      reason: CAPTAIN_TARGET_NOT_REGISTERED_REASON,
    });
  });

  it("a second Captain besides the creator is refused", () => {
    expect(decideFamilyRoleChange(args({ captainCount: 1 }))).toEqual({
      allowed: false,
      code: "failed-precondition",
      message: "This family already has its second Captain",
      reason: CAPTAIN_LIMIT_REACHED_REASON,
    });
  });

  it("the age group is told before the account kind, and both before the limit", () => {
    const all = args({ targetAgeGroup: "child", targetIsRegistered: false, captainCount: 1 });
    expect(decideFamilyRoleChange(all)).toMatchObject({ reason: CAPTAIN_TARGET_IS_CHILD_REASON });
    expect(decideFamilyRoleChange({ ...all, targetAgeGroup: "adult" })).toMatchObject({
      reason: CAPTAIN_TARGET_NOT_REGISTERED_REASON,
    });
  });

  it("naming the member who already is the Captain changes nothing and is not an error", () => {
    expect(
      decideFamilyRoleChange(args({ currentRole: "captain", captainCount: 0 }))
    ).toEqual({ allowed: true, changed: false, permissions: MANAGER_ON });
  });
});

describe("taking the role back", () => {
  it.each(["scout", "sergeant"])("the creator sets a Captain back to %s", (newRole) => {
    expect(decideFamilyRoleChange(args({ currentRole: "captain", newRole }))).toEqual({
      allowed: true,
      changed: true,
      permissions: MANAGER_OFF,
    });
  });

  it("no age or account check applies to taking it back", () => {
    expect(
      decideFamilyRoleChange(
        args({
          currentRole: "captain",
          newRole: "scout",
          targetAgeGroup: "teen",
          targetIsRegistered: false,
          captainCount: 5,
        })
      )
    ).toMatchObject({ allowed: true, changed: true });
  });

  it("a Captain cannot take the role back, from another Captain or from themselves", () => {
    expect(
      decideFamilyRoleChange(args({ actorRole: "captain", currentRole: "captain", newRole: "scout" }))
    ).toMatchObject({ allowed: false, reason: CAPTAIN_CHANGE_CREATOR_ONLY_REASON });
  });
});

describe("what stays as it was", () => {
  it.each(["creator", "captain"])("%s changes scout to sergeant and back", (actorRole) => {
    expect(decideFamilyRoleChange(args({ actorRole, currentRole: "scout", newRole: "sergeant" }))).toEqual({
      allowed: true,
      changed: true,
      permissions: MANAGER_OFF,
    });
    expect(decideFamilyRoleChange(args({ actorRole, currentRole: "sergeant", newRole: "scout" }))).toEqual({
      allowed: true,
      changed: true,
      permissions: MANAGER_OFF,
    });
  });

  it.each(["scout", "sergeant", "retired_general", ""])("a caller stored as '%s' is refused", (actorRole) => {
    expect(decideFamilyRoleChange(args({ actorRole }))).toEqual({
      allowed: false,
      code: "permission-denied",
      message: "Only Captains can change roles",
    });
  });

  it.each(["creator", "retired_general", "owner", ""])("newRole '%s' is refused", (newRole) => {
    expect(decideFamilyRoleChange(args({ newRole }))).toEqual({
      allowed: false,
      code: "invalid-argument",
      message: "newRole must be scout, sergeant or captain",
    });
  });

  it("the creator's own role cannot be changed, by anyone", () => {
    for (const actorRole of ["creator", "captain"]) {
      for (const newRole of ["scout", "sergeant", "captain"]) {
        expect(decideFamilyRoleChange(args({ actorRole, currentRole: "creator", newRole }))).toEqual({
          allowed: false,
          code: "permission-denied",
          message: "The family creator's role cannot be changed",
        });
      }
    }
  });

  it("a retired general's role cannot be changed here", () => {
    expect(decideFamilyRoleChange(args({ currentRole: "retired_general", newRole: "scout" }))).toEqual({
      allowed: false,
      code: "failed-precondition",
      message: "This member's role cannot be changed",
    });
  });
});
