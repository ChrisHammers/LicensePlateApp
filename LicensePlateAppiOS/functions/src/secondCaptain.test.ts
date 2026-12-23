/**
 * SRS L126 (owner 2026-12-23): the second Captain, and "Adults only" for creating and managing
 * a family. The REAL callables with `firebase-admin` replaced by a `FakeFirestore` (the shape
 * of `teenAgeGroup.test.ts`). Each refusal's code, English message and `details.reason` are
 * pinned; the rules themselves are in `familyRoleChangePolicy.test.ts`.
 *
 * `createFamily` for a teen caller is pinned in `teenAgeGroup.test.ts`.
 */

import { describe, it, expect, beforeAll, afterAll, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore, FAKE_FIELD_DELETE } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => FAKE_FIELD_DELETE,
    arrayUnion: (...values: unknown[]) => ({ __arrayUnion__: values }),
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  const auth: any = () => ({
    getUser: async () => {
      throw new Error("no auth user in this harness");
    },
    deleteUser: async () => undefined,
  });
  const messaging: any = () => ({ send: async () => "sent" });
  return { default: { firestore, auth, messaging }, firestore, auth, messaging };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  LAUNCH_CONSENT_PAYLOAD,
  confirmGuardianConsent,
  findLiveConsentRequest,
} from "./testSupport/consentTestHelpers";
import { confirmationFailurePage } from "./consentRequests";
import {
  approveFamilyJoinRequest_CaptainStep,
  changeFamilyMemberRole,
  removeFamilyMember,
} from "./family";
import { setFamilyMemberChildStatus } from "./familyChildStatus";
import { utcYearMonth } from "./childAccountCore";
import {
  CAPTAIN_CHANGE_CREATOR_ONLY_REASON,
  CAPTAIN_LIMIT_REACHED_REASON,
  CAPTAIN_TARGET_IS_CHILD_REASON,
  CAPTAIN_TARGET_IS_TEEN_REASON,
  CAPTAIN_TARGET_NOT_REGISTERED_REASON,
  MANAGER_NOT_ADULT_REASON,
  MEMBER_IS_CAPTAIN_REASON,
} from "./callableRefusalReasons";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function registeredContext(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "password" } } } };
}

function anonymousContext(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "anonymous" } } } };
}

function call(fn: unknown, data: Record<string, unknown>, context: unknown): Promise<any> {
  return (fn as Runnable).run(data, context);
}

// The clock is pinned to the middle of the real UTC month, as in `teenAgeGroup.test.ts`.
const REAL_NOW = new Date();
const NOW = new Date(Date.UTC(REAL_NOW.getUTCFullYear(), REAL_NOW.getUTCMonth(), 15, 12));
beforeAll(() => {
  vi.useFakeTimers({ toFake: ["Date"], now: NOW });
});
afterAll(() => {
  vi.useRealTimers();
});
const THIS_MONTH = utcYearMonth(NOW);
const LAST_MONTH =
  NOW.getUTCMonth() === 0 ? (NOW.getUTCFullYear() - 1) * 100 + 12 : THIS_MONTH - 1;
const TEEN_MONTH = (NOW.getUTCFullYear() + 3) * 100 + 5;

const CLIENT_METADATA = {
  phoneModel: "iPhone 16",
  phoneModelIdentifier: "iPhone17,3",
  phoneOSVersion: "19.0",
  clientAppVersion: "1.0",
  clientAppBuild: "42",
};

const OFF = { canInvite: false, canEditSettings: false };
const ON = { canInvite: true, canEditSettings: true };

/**
 * One family: the creator `parent`, two adults with accounts (`mom`, `uncle`), a teen, a
 * child, a member who plays without an account, and a member whose teen month has passed.
 */
function seedFamily(): void {
  db().seed("families/fam1", { name: "Testers", creatorId: "parent", status: "active" });
  db().seed("families/fam1/members/parent", { role: "creator", permissions: ON });
  for (const uid of ["mom", "uncle", "teen", "kid", "guest", "wasteen"]) {
    db().seed(`families/fam1/members/${uid}`, {
      role: "scout",
      permissions: OFF,
      ...(uid === "teen" ? { isTeen: true } : {}),
      ...(uid === "kid" ? { isChild: true } : {}),
    });
  }
  db().seed("users/parent", { activeFamilyId: "fam1", userName: "Parent" });
  db().seed("users/parent/private/contact", { email: "parent@example.com" });
  db().seed("users/mom", { activeFamilyId: "fam1", userName: "Mom" });
  db().seed("users/mom/private/contact", { email: "mom@example.com" });
  db().seed("users/uncle", { activeFamilyId: "fam1", userName: "Uncle" });
  db().seed("users/teen", { activeFamilyId: "fam1", userName: "Teen" });
  db().seed("users/teen/private/age", { adultYearMonth: TEEN_MONTH, setBy: "self", source: "age_screen" });
  db().seed("users/kid", { activeFamilyId: "fam1", userName: "Kid", isChildAccount: true });
  db().seed("users/guest", { activeFamilyId: "fam1", userName: "Guest", isRegistered: false });
  db().seed("users/wasteen", { activeFamilyId: "fam1", userName: "WasTeen" });
  db().seed("users/wasteen/private/age", { adultYearMonth: LAST_MONTH, setBy: "self", source: "age_screen" });
  db().seed("users/outsider", { userName: "Outsider" });
}

function member(uid: string): Record<string, unknown> | undefined {
  return db().store.get(`families/fam1/members/${uid}`);
}

function roleRows(): Array<Record<string, unknown>> {
  return [...db().store.entries()]
    .filter(([path, row]) => path.startsWith("audit_logs/") && row.eventType === "AUDIT_FAMILY_ROLE_CHANGED")
    .map(([, row]) => row);
}

const setRole = (actor: string, memberId: string, newRole: string, context = registeredContext(actor)) =>
  call(changeFamilyMemberRole, { familyId: "fam1", memberId, newRole, clientMetadata: CLIENT_METADATA }, context);

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  seedFamily();
});

// ---------------------------------------------------------------------------
// changeFamilyMemberRole
// ---------------------------------------------------------------------------

describe("the creator names a Captain and takes the role back", () => {
  it("naming: the role, the stored permissions and one change-log row", async () => {
    const result = await setRole("parent", "mom", "captain");

    expect(result).toEqual({ success: true, role: "captain", changed: true });
    expect(member("mom")).toMatchObject({ role: "captain", permissions: ON, updatedAt: "__serverTimestamp__" });
    expect(roleRows()).toHaveLength(1);
    expect(roleRows()[0]).toMatchObject({
      actorId: "parent",
      subjectType: "family",
      subjectId: "fam1",
      metadata: { memberId: "mom", oldRole: "scout", newRole: "captain" },
    });
    // Nobody else's row moved.
    expect(member("parent")).toMatchObject({ role: "creator", permissions: ON });
    expect(member("uncle")).toMatchObject({ role: "scout", permissions: OFF });
  });

  it("taking it back: stored as scout again, permissions off, a second row", async () => {
    await setRole("parent", "mom", "captain");
    const result = await setRole("parent", "mom", "scout");

    expect(result).toEqual({ success: true, role: "scout", changed: true });
    expect(member("mom")).toMatchObject({ role: "scout", permissions: OFF });
    expect(roleRows().map((row) => (row.metadata as any).newRole).sort()).toEqual(["captain", "scout"]);
  });

  it("after the role is back, another adult can be named", async () => {
    await setRole("parent", "mom", "captain");
    await setRole("parent", "mom", "scout");
    await expect(setRole("parent", "uncle", "captain")).resolves.toMatchObject({ changed: true });
    expect(member("uncle")).toMatchObject({ role: "captain", permissions: ON });
  });

  it("naming the Captain again changes nothing and writes no row", async () => {
    await setRole("parent", "mom", "captain");
    const writesBefore = db().writeCount;
    await expect(setRole("parent", "mom", "captain")).resolves.toEqual({
      success: true,
      role: "captain",
      changed: false,
    });
    expect(db().writeCount).toBe(writesBefore);
    expect(roleRows()).toHaveLength(1);
  });

  it("a member whose teen month has passed is an adult and can be named", async () => {
    await expect(setRole("parent", "wasteen", "captain")).resolves.toMatchObject({ changed: true });
    expect(member("wasteen")).toMatchObject({ role: "captain" });
  });
});

describe("who cannot be named, each with its own reason", () => {
  it("a second Captain besides the creator", async () => {
    await setRole("parent", "mom", "captain");
    await expect(setRole("parent", "uncle", "captain")).rejects.toMatchObject({
      code: "failed-precondition",
      message: "This family already has its second Captain",
      details: { reason: CAPTAIN_LIMIT_REACHED_REASON },
    });
    expect(member("uncle")).toMatchObject({ role: "scout", permissions: OFF });
  });

  it("a member marked as a child", async () => {
    await expect(setRole("parent", "kid", "captain")).rejects.toMatchObject({
      code: "failed-precondition",
      message: "A member marked as a child cannot be a Captain",
      details: { reason: CAPTAIN_TARGET_IS_CHILD_REASON },
    });
    expect(member("kid")).toMatchObject({ role: "scout" });
  });

  it("a member marked as a teen", async () => {
    await expect(setRole("parent", "teen", "captain")).rejects.toMatchObject({
      code: "failed-precondition",
      message: "A member marked as a teen cannot be a Captain",
      details: { reason: CAPTAIN_TARGET_IS_TEEN_REASON },
    });
    expect(member("teen")).toMatchObject({ role: "scout" });
  });

  it("a member who plays without an account", async () => {
    await expect(setRole("parent", "guest", "captain")).rejects.toMatchObject({
      code: "failed-precondition",
      message: "A Captain needs a registered account",
      details: { reason: CAPTAIN_TARGET_NOT_REGISTERED_REASON },
    });
    expect(member("guest")).toMatchObject({ role: "scout" });
  });

  it("a member with no user row is not a registered account", async () => {
    db().seed("families/fam1/members/ghost", { role: "scout", permissions: OFF });
    await expect(setRole("parent", "ghost", "captain")).rejects.toMatchObject({
      details: { reason: CAPTAIN_TARGET_NOT_REGISTERED_REASON },
    });
  });

  it("someone who is not a member", async () => {
    await expect(setRole("parent", "outsider", "captain")).rejects.toMatchObject({
      code: "not-found",
      message: "Member not found",
    });
  });

  it("no refusal writes a change-log row", async () => {
    for (const target of ["kid", "teen", "guest", "outsider"]) {
      await setRole("parent", target, "captain").catch(() => undefined);
    }
    expect(roleRows()).toHaveLength(0);
  });
});

describe("who cannot give or take back the role", () => {
  beforeEach(async () => {
    await setRole("parent", "mom", "captain");
  });

  it("a Captain cannot name a Captain", async () => {
    await setRole("parent", "mom", "scout");
    db().seed("families/fam1/members/mom", { role: "captain", permissions: ON });
    await expect(setRole("mom", "uncle", "captain")).rejects.toMatchObject({
      code: "permission-denied",
      message: "Only the family creator can give or take back the Captain role",
      details: { reason: CAPTAIN_CHANGE_CREATOR_ONLY_REASON },
    });
    expect(member("uncle")).toMatchObject({ role: "scout" });
  });

  it("a Captain cannot give up the role by this call (they can leave the family)", async () => {
    await expect(setRole("mom", "mom", "scout")).rejects.toMatchObject({
      details: { reason: CAPTAIN_CHANGE_CREATOR_ONLY_REASON },
    });
    expect(member("mom")).toMatchObject({ role: "captain" });
  });

  it("a Captain cannot change the creator's role", async () => {
    await expect(setRole("mom", "parent", "scout")).rejects.toMatchObject({
      code: "permission-denied",
      message: "The family creator's role cannot be changed",
    });
    expect(member("parent")).toMatchObject({ role: "creator", permissions: ON });
  });

  it("a Captain still changes scout to wayfinder and back, as before", async () => {
    await expect(setRole("mom", "uncle", "sergeant")).resolves.toMatchObject({ changed: true });
    expect(member("uncle")).toMatchObject({ role: "sergeant", permissions: OFF });
    await expect(setRole("mom", "uncle", "scout")).resolves.toMatchObject({ changed: true });
    expect(member("uncle")).toMatchObject({ role: "scout", permissions: OFF });
  });

  it("a member without a manager role, a non-member and a guest caller keep their old answers", async () => {
    await expect(setRole("uncle", "wasteen", "captain")).rejects.toMatchObject({
      code: "permission-denied",
      message: "Only Captains can change roles",
    });
    await expect(setRole("outsider", "uncle", "captain")).rejects.toMatchObject({
      code: "permission-denied",
      message: "Not a family member",
    });
    // A session without a credential is stopped before any role is read.
    await expect(
      setRole("parent", "uncle", "captain", anonymousContext("parent"))
    ).rejects.toMatchObject({ code: "failed-precondition" });
    expect(member("uncle")).toMatchObject({ role: "scout" });
  });

  it("an unknown role and missing fields are invalid arguments", async () => {
    await expect(setRole("parent", "uncle", "creator")).rejects.toMatchObject({
      code: "invalid-argument",
      message: "newRole must be scout, sergeant or captain",
    });
    await expect(
      call(changeFamilyMemberRole, { familyId: "fam1", memberId: "uncle" }, registeredContext("parent"))
    ).rejects.toMatchObject({ code: "invalid-argument" });
    await expect(
      call(
        changeFamilyMemberRole,
        { familyId: "fam1", memberId: { $ne: "" }, newRole: "captain" },
        registeredContext("parent")
      )
    ).rejects.toMatchObject({ code: "invalid-argument" });
  });
});

// ---------------------------------------------------------------------------
// What a Captain cannot do to the creator, and what cannot be done to a Captain
// ---------------------------------------------------------------------------

describe("the creator and the Captain are protected from each other's rows", () => {
  beforeEach(async () => {
    await setRole("parent", "mom", "captain");
  });

  it("a Captain cannot remove the creator", async () => {
    await expect(
      call(removeFamilyMember, { familyId: "fam1", memberId: "parent" }, registeredContext("mom"))
    ).rejects.toMatchObject({
      code: "permission-denied",
      message: "Captains cannot remove the family creator",
    });
    expect(member("parent")).toMatchObject({ role: "creator" });
    expect(db().store.get("users/parent")?.activeFamilyId).toBe("fam1");
  });

  it.each([
    [
      "Mark as a child",
      {
        isChild: true,
        consentAcknowledged: true,
        guardianAffirmed: true,
        expectedAgeOutYearMonth: (NOW.getUTCFullYear() + 1) * 100 + 3,
        ...LAUNCH_CONSENT_PAYLOAD,
      },
    ],
    ["Set as a teen", { ageGroup: "teen", adultYearMonth: TEEN_MONTH }],
  ])("%s on a Captain is refused: the role is taken back first", async (_label, payload) => {
    await expect(
      call(
        setFamilyMemberChildStatus,
        { familyId: "fam1", memberId: "mom", clientMetadata: CLIENT_METADATA, ...payload },
        registeredContext("parent")
      )
    ).rejects.toMatchObject({
      code: "failed-precondition",
      message: "A Captain cannot be marked as a child or a teen; take the Captain role away first",
      details: { reason: MEMBER_IS_CAPTAIN_REASON },
    });
    expect(db().store.get("users/mom")?.isChildAccount).toBeUndefined();
    expect(db().store.has("users/mom/private/age")).toBe(false);
    expect(member("mom")).toMatchObject({ role: "captain" });
  });

  it("once the role is back the member can be set as a teen", async () => {
    await setRole("parent", "mom", "scout");
    await expect(
      call(
        setFamilyMemberChildStatus,
        {
          familyId: "fam1",
          memberId: "mom",
          ageGroup: "teen",
          adultYearMonth: TEEN_MONTH,
          clientMetadata: CLIENT_METADATA,
        },
        registeredContext("parent")
      )
    ).resolves.toMatchObject({ ageGroup: "teen" });
  });

  it("a Captain marks another member, as the creator can", async () => {
    await expect(
      call(
        setFamilyMemberChildStatus,
        {
          familyId: "fam1",
          memberId: "uncle",
          ageGroup: "teen",
          adultYearMonth: TEEN_MONTH,
          clientMetadata: CLIENT_METADATA,
        },
        registeredContext("mom")
      )
    ).resolves.toMatchObject({ ageGroup: "teen" });
    expect(member("uncle")).toMatchObject({ isTeen: true });
  });
});

// ---------------------------------------------------------------------------
// Adults only: a manager who holds a current teen record
// ---------------------------------------------------------------------------

describe("adults only: a manager who is not an adult", () => {
  /** A family made before the rule, or a manager who got a teen record later. */
  function makeTeenManager(uid: "parent" | "mom"): void {
    if (uid === "mom") db().seed("families/fam1/members/mom", { role: "captain", permissions: ON });
    db().seed(`users/${uid}/private/age`, { adultYearMonth: TEEN_MONTH, setBy: "self", source: "age_screen" });
  }

  const refusal = {
    code: "permission-denied",
    message: "Only an adult can manage a family",
    details: { reason: MANAGER_NOT_ADULT_REASON },
  };

  it.each(["parent", "mom"] as const)("%s cannot approve a join request", async (uid) => {
    makeTeenManager(uid);
    await expect(
      call(
        approveFamilyJoinRequest_CaptainStep,
        { familyId: "fam1", requestId: "req1", response: "approve", clientMetadata: CLIENT_METADATA },
        registeredContext(uid)
      )
    ).rejects.toMatchObject(refusal);
  });

  it("declining is not refused by the adult check", async () => {
    makeTeenManager("parent");
    const outcome = await call(
      approveFamilyJoinRequest_CaptainStep,
      { familyId: "fam1", requestId: "req1", response: "decline", clientMetadata: CLIENT_METADATA },
      registeredContext("parent")
    ).then(
      (value) => ({ value }),
      (error) => ({ error })
    );
    // There is no such request, so the call ends some other way; never with the teen refusal.
    expect((outcome as any).error?.details?.reason).not.toBe(MANAGER_NOT_ADULT_REASON);
  });

  it.each(["parent", "mom"] as const)("%s cannot mark a member", async (uid) => {
    makeTeenManager(uid);
    await expect(
      call(
        setFamilyMemberChildStatus,
        {
          familyId: "fam1",
          memberId: "uncle",
          ageGroup: "teen",
          adultYearMonth: TEEN_MONTH,
          clientMetadata: CLIENT_METADATA,
        },
        registeredContext(uid)
      )
    ).rejects.toMatchObject(refusal);
    expect(db().store.has("users/uncle/private/age")).toBe(false);
  });

  it("a member without a manager role keeps the role answer, teen or not", async () => {
    await expect(
      call(
        setFamilyMemberChildStatus,
        {
          familyId: "fam1",
          memberId: "uncle",
          ageGroup: "teen",
          adultYearMonth: TEEN_MONTH,
          clientMetadata: CLIENT_METADATA,
        },
        registeredContext("teen")
      )
    ).rejects.toMatchObject({ code: "permission-denied", message: "Only Captains can manage child status" });
  });

  it("a teen creator cannot name a Captain, and can still take the role back", async () => {
    await setRole("parent", "mom", "captain");
    makeTeenManager("parent");
    await setRole("parent", "mom", "scout");
    expect(member("mom")).toMatchObject({ role: "scout" });
    await expect(setRole("parent", "uncle", "captain")).rejects.toMatchObject(refusal);
    expect(member("uncle")).toMatchObject({ role: "scout" });
  });

  it("a manager whose teen month has passed is an adult", async () => {
    db().seed("users/parent/private/age", { adultYearMonth: LAST_MONTH, setBy: "self", source: "age_screen" });
    await expect(setRole("parent", "mom", "captain")).resolves.toMatchObject({ changed: true });
  });

  // The review's finding (2026-12-23): a manager refused as a teen must not get through by
  // declaring themselves younger. What that declaration leaves: the child flag, no record.
  it.each(["parent", "mom"] as const)("%s marked as a child is refused on all three steps", async (uid) => {
    if (uid === "mom") db().seed("families/fam1/members/mom", { role: "captain", permissions: ON });
    db().seed(`users/${uid}`, { activeFamilyId: "fam1", userName: uid, isChildAccount: true });

    await expect(
      call(
        approveFamilyJoinRequest_CaptainStep,
        { familyId: "fam1", requestId: "req1", response: "approve", clientMetadata: CLIENT_METADATA },
        registeredContext(uid)
      )
    ).rejects.toMatchObject(refusal);
    await expect(
      call(
        setFamilyMemberChildStatus,
        {
          familyId: "fam1",
          memberId: "uncle",
          ageGroup: "teen",
          adultYearMonth: TEEN_MONTH,
          clientMetadata: CLIENT_METADATA,
        },
        registeredContext(uid)
      )
    ).rejects.toMatchObject(refusal);
    if (uid === "parent") {
      await expect(setRole("parent", "uncle", "captain")).rejects.toMatchObject(refusal);
    }
    expect(member("uncle")).toMatchObject({ role: "scout" });
    expect(db().store.has("users/uncle/private/age")).toBe(false);
  });
});

// ---------------------------------------------------------------------------
// The family's own copy on the member row counts too
// ---------------------------------------------------------------------------

describe("the role change reads the family's copy of the age group", () => {
  it("a member row that says teen is refused, though the account's month has passed", async () => {
    // The creator's screen still shows the Teen badge; "Set as an adult" clears it first.
    db().seed("families/fam1/members/wasteen", { role: "scout", permissions: OFF, isTeen: true });
    await expect(setRole("parent", "wasteen", "captain")).rejects.toMatchObject({
      details: { reason: CAPTAIN_TARGET_IS_TEEN_REASON },
    });
    expect(member("wasteen")).toMatchObject({ role: "scout" });
  });

  it("a member row that says child is refused, though the account's flag is not set", async () => {
    db().seed("families/fam1/members/uncle", { role: "scout", permissions: OFF, isChild: true });
    await expect(setRole("parent", "uncle", "captain")).rejects.toMatchObject({
      details: { reason: CAPTAIN_TARGET_IS_CHILD_REASON },
    });
    expect(member("uncle")).toMatchObject({ role: "scout" });
  });

  it("child wins over teen when the two disagree", async () => {
    db().seed("families/fam1/members/teen", { role: "scout", permissions: OFF, isTeen: true, isChild: true });
    await expect(setRole("parent", "teen", "captain")).rejects.toMatchObject({
      details: { reason: CAPTAIN_TARGET_IS_CHILD_REASON },
    });
  });
});

// ---------------------------------------------------------------------------
// The consent link of an adult who no longer manages the family
// ---------------------------------------------------------------------------

describe("a consent link completes only for an adult who still manages the family", () => {
  /** `actor` marks `uncle` as a child: the consent waits for the actor's e-mail link. */
  async function markUncleAsChild(actor: "parent" | "mom"): Promise<void> {
    await call(
      setFamilyMemberChildStatus,
      {
        familyId: "fam1",
        memberId: "uncle",
        isChild: true,
        consentAcknowledged: true,
        guardianAffirmed: true,
        expectedAgeOutYearMonth: (NOW.getUTCFullYear() + 1) * 100 + 3,
        ...LAUNCH_CONSENT_PAYLOAD,
        clientMetadata: CLIENT_METADATA,
      },
      registeredContext(actor)
    );
    expect(findLiveConsentRequest(db(), { familyId: "fam1", childUserId: "uncle" })?.data.guardianUid).toBe(actor);
  }

  const confirm = () => confirmGuardianConsent(db(), { familyId: "fam1", childUserId: "uncle" });

  function consentGrantedRows(): number {
    return [...db().store.entries()].filter(
      ([path, row]) => path.startsWith("audit_logs/") && row.eventType === "AUDIT_PARENTAL_CONSENT_GRANTED"
    ).length;
  }

  beforeEach(async () => {
    await setRole("parent", "mom", "captain");
  });

  it("the Captain who marked the member confirms while still Captain", async () => {
    await markUncleAsChild("mom");
    await expect(confirm()).resolves.toMatchObject({ committed: true });
    expect(db().store.get("users/uncle/private/guardianship")).toMatchObject({ guardianUid: "mom" });
    expect(consentGrantedRows()).toBe(1);
  });

  it("the creator's own link is unaffected", async () => {
    await markUncleAsChild("parent");
    await expect(confirm()).resolves.toMatchObject({ committed: true });
    expect(db().store.get("users/uncle/private/guardianship")).toMatchObject({ guardianUid: "parent" });
  });

  it("after the role is taken back the link refuses and grants nothing", async () => {
    await markUncleAsChild("mom");
    await setRole("parent", "mom", "scout");

    await expect(confirm()).resolves.toEqual({ committed: false, reason: "guardian_not_manager" });
    expect(db().store.get("users/uncle/private/guardianship")).toBeUndefined();
    expect(consentGrantedRows()).toBe(0);
    // The request is still waiting: the creator or a captain does the step again.
    expect(findLiveConsentRequest(db(), { familyId: "fam1", childUserId: "uncle" })).not.toBeNull();
  });

  it("after the Captain left the family the link refuses", async () => {
    await markUncleAsChild("mom");
    await call(removeFamilyMember, { familyId: "fam1", memberId: "mom" }, registeredContext("mom"));
    expect(member("mom")).toBeUndefined();

    await expect(confirm()).resolves.toEqual({ committed: false, reason: "guardian_not_manager" });
    expect(db().store.get("users/uncle/private/guardianship")).toBeUndefined();
    expect(consentGrantedRows()).toBe(0);
  });

  it("given the role again, the same link completes", async () => {
    await markUncleAsChild("mom");
    await setRole("parent", "mom", "scout");
    await expect(confirm()).resolves.toMatchObject({ committed: false });
    await setRole("parent", "mom", "captain");
    await expect(confirm()).resolves.toMatchObject({ committed: true });
  });

  it("the refusal has its own page in English, Spanish and French", () => {
    const pages = {
      en: confirmationFailurePage("guardian_not_manager", "en"),
      es: confirmationFailurePage("guardian_not_manager", "es"),
      fr: confirmationFailurePage("guardian_not_manager", "fr"),
    };
    expect(pages.en).toContain("You no longer manage this family");
    expect(pages.es).toContain("Ya no administras esta familia");
    expect(pages.fr).toContain("Vous ne gérez plus cette famille");
    // Not the generic "try the link again in a moment" page: retrying never helps here.
    for (const page of Object.values(pages)) {
      expect(page).not.toBe(confirmationFailurePage("request_not_pending", "en"));
    }
    expect(pages.en).not.toContain("try the link again in a moment");
  });
});
