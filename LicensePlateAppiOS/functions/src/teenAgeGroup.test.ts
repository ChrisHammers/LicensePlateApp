/**
 * SRS L125 — the teen group is set the way a child is set (owner 2026-12-22: "Teen should be
 * similar to child, in terms of how it is set ... the 72 hour rule and other minor items like
 * that should be the same for both").
 *
 * Pinned here against the REAL callables with `firebase-admin` replaced by a `FakeFirestore`
 * (same shape as `consentBoundaryChain.test.ts`):
 *  - `declareTeenRegistration`: the player's own answer, first capture wins, a child is left
 *    alone, refusals with `details.reason`;
 *  - `setFamilyMemberChildStatus` with `ageGroup`: set as a teen, set as an adult, the child
 *    correction to a teen, the child mark of a teen, refusals;
 *  - `approveFamilyJoinRequest_CaptainStep` with `ageGroup`: the same choices at approval and
 *    the same 72-hour rule for a teen set as an adult;
 *  - a teen given an EARLIER month is a clear toward older (reason; at approval also both
 *    acknowledgements and the 72-hour rule); a later month is protective; a teen is never the
 *    "other adult" of the 72-hour rule; the child correction refuses a member who is no child;
 *  - the join request's `requesterIsTeen`, the family's copy `isTeen`, and the change-log row
 *    (`age_group_changed`, uid-only, never the month).
 */

import { describe, it, expect, beforeAll, afterAll, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore, FAKE_FIELD_DELETE } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    // Real field removal from update(), so a removed key can be asserted absent.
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
import { LAUNCH_CONSENT_PAYLOAD } from "./testSupport/consentTestHelpers";
import {
  approveFamilyJoinRequest_CaptainStep,
  createFamily,
  respondToFamilyInvite_UserStep,
} from "./family";
import { createShareCode, redeemShareCode } from "./shareCodes";
import {
  declareTeenRegistration,
  setFamilyMemberChildStatus,
} from "./familyChildStatus";
import {
  AUDIT_AGE_GROUP_CHANGED,
  CHILD_CONSENT_EVENT_TYPES,
  ageGroupOf,
  buildAgeGroupChangedMetadata,
  consentMetadataPiiViolations,
  isValidAdultYearMonth,
  teenMonthChange,
  utcYearMonth,
} from "./childAccountCore";
import { AUDIT_RETENTION_EXEMPT_EVENT_TYPES } from "./retentionCore";
import { pendingRequestIdentityRemoval } from "./pendingJoinRequestExpiry";
import {
  ADULT_YEAR_MONTH_INVALID_REASON,
  AGE_GROUP_INVALID_REASON,
  FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON,
  MEMBER_IS_CHILD_REASON,
  MEMBER_NOT_CHILD_REASON,
  MEMBER_NOT_TEEN_REASON,
  TEEN_CLEAR_EVIDENCE_REQUIRED_REASON,
  TEEN_CLEAR_REASON_REQUIRED_REASON,
  TEEN_SOURCE_INVALID_REASON,
  TEEN_CANNOT_CREATE_FAMILY_REASON,
} from "./callableRefusalReasons";
import {
  FAMILY_TOO_NEW_FOR_CHILD_CLEAR_REASON,
  GUARDIAN_CLEAR_SEASONING_WINDOW_MS,
  GUARDIAN_TEEN_CLEAR_SEASONING_MESSAGE,
} from "./familyJoinRequestIntegrity";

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

// The clock is pinned to the middle of the real UTC month (Date only; timers stay real), so a
// run that crosses midnight at a month's end cannot move THIS_MONTH under the callables.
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
/** Later than TEEN_MONTH: the protective direction. */
const OTHER_TEEN_MONTH = (NOW.getUTCFullYear() + 4) * 100 + 11;
/** Earlier than TEEN_MONTH (and still valid): the member becomes older. */
const EARLIER_TEEN_MONTH = (NOW.getUTCFullYear() + 2) * 100 + 2;
const CLIENT_METADATA = {
  phoneModel: "iPhone 16",
  phoneModelIdentifier: "iPhone17,3",
  phoneOSVersion: "19.0",
  clientAppVersion: "1.0",
  clientAppBuild: "42",
};

function ageRecord(uid: string): Record<string, unknown> | undefined {
  return db().store.get(`users/${uid}/private/age`);
}

function ageRows(): Array<Record<string, unknown>> {
  return [...db().store.entries()]
    .filter(([path, row]) => path.startsWith("audit_logs/") && row.eventType === AUDIT_AGE_GROUP_CHANGED)
    .map(([, row]) => row);
}

function rowsOfType(eventType: string): Array<Record<string, unknown>> {
  return [...db().store.entries()]
    .filter(([path, row]) => path.startsWith("audit_logs/") && row.eventType === eventType)
    .map(([, row]) => row);
}

/** Every key of a change-log row's metadata is one of these (brief point 7). */
const ALLOWED_METADATA_KEYS = [
  "memberUserId",
  "familyId",
  "fromGroup",
  "toGroup",
  "setBy",
  "source",
  "reason",
  "change",
];

function expectUidOnlyRow(row: Record<string, unknown>): Record<string, unknown> {
  const metadata = row.metadata as Record<string, unknown>;
  expect(Object.keys(metadata).every((key) => ALLOWED_METADATA_KEYS.includes(key))).toBe(true);
  expect(consentMetadataPiiViolations(metadata)).toEqual([]);
  expect(JSON.stringify(metadata)).not.toContain(String(TEEN_MONTH));
  expect(JSON.stringify(metadata)).not.toContain(String(OTHER_TEEN_MONTH));
  expect(JSON.stringify(metadata)).not.toContain(String(EARLIER_TEEN_MONTH));
  return metadata;
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
});

// ---------------------------------------------------------------------------
// Pure helpers
// ---------------------------------------------------------------------------

describe("the month the player turns 18 and the group", () => {
  it("runs on the pinned clock (the middle of the real UTC month)", () => {
    expect(new Date().getTime()).toBe(NOW.getTime());
    expect(Date.now()).toBe(NOW.getTime());
  });

  it("accepts this month up to December six years ahead, and nothing else", () => {
    const year = NOW.getUTCFullYear();
    expect(isValidAdultYearMonth(THIS_MONTH, NOW)).toBe(true);
    expect(isValidAdultYearMonth((year + 6) * 100 + 12, NOW)).toBe(true);
    expect(isValidAdultYearMonth(LAST_MONTH, NOW)).toBe(false);
    expect(isValidAdultYearMonth((year + 7) * 100 + 1, NOW)).toBe(false);
    expect(isValidAdultYearMonth((year + 2) * 100, NOW)).toBe(false);
    expect(isValidAdultYearMonth((year + 2) * 100 + 13, NOW)).toBe(false);
    expect(isValidAdultYearMonth(TEEN_MONTH + 0.5, NOW)).toBe(false);
    expect(isValidAdultYearMonth(String(TEEN_MONTH), NOW)).toBe(false);
    expect(isValidAdultYearMonth(undefined, NOW)).toBe(false);
    expect(isValidAdultYearMonth(-TEEN_MONTH, NOW)).toBe(false);
  });

  it("child wins; a current record is a teen; a passed month is an adult", () => {
    const record = { adultYearMonth: TEEN_MONTH };
    expect(ageGroupOf({ userData: { isChildAccount: true }, ageRecord: record, now: NOW })).toBe("child");
    expect(ageGroupOf({ userData: {}, ageRecord: record, now: NOW })).toBe("teen");
    expect(ageGroupOf({ userData: undefined, ageRecord: { adultYearMonth: THIS_MONTH }, now: NOW })).toBe("teen");
    expect(ageGroupOf({ userData: {}, ageRecord: { adultYearMonth: LAST_MONTH }, now: NOW })).toBe("adult");
    expect(ageGroupOf({ userData: {}, ageRecord: undefined, now: NOW })).toBe("adult");
    expect(ageGroupOf({ userData: {}, ageRecord: { adultYearMonth: "203105" }, now: NOW })).toBe("adult");
  });

  it("the change-log metadata holds the allowed keys only and passes the uid-only check", () => {
    const metadata = buildAgeGroupChangedMetadata({
      memberUserId: "m1",
      familyId: "f1",
      fromGroup: "adult",
      toGroup: "teen",
      setBy: "captain",
      source: "family_settings",
    });
    expect(metadata).toEqual({
      memberUserId: "m1",
      familyId: "f1",
      fromGroup: "adult",
      toGroup: "teen",
      setBy: "captain",
      source: "family_settings",
    });
    expect(consentMetadataPiiViolations(metadata)).toEqual([]);
  });

  it("another month for a teen names only the direction; the same month or no teen is no change", () => {
    expect(teenMonthChange("teen", TEEN_MONTH, EARLIER_TEEN_MONTH)).toBe("month_earlier");
    expect(teenMonthChange("teen", TEEN_MONTH, OTHER_TEEN_MONTH)).toBe("month_later");
    expect(teenMonthChange("teen", TEEN_MONTH, TEEN_MONTH)).toBeUndefined();
    expect(teenMonthChange("adult", TEEN_MONTH, EARLIER_TEEN_MONTH)).toBeUndefined();
    expect(teenMonthChange("teen", null, EARLIER_TEEN_MONTH)).toBeUndefined();
  });

  it("the change log is not a consent record and is not kept forever", () => {
    expect(AUDIT_AGE_GROUP_CHANGED).toBe("age_group_changed");
    expect(CHILD_CONSENT_EVENT_TYPES).not.toContain(AUDIT_AGE_GROUP_CHANGED);
    expect(AUDIT_RETENTION_EXEMPT_EVENT_TYPES).not.toContain(AUDIT_AGE_GROUP_CHANGED);
  });
});

// ---------------------------------------------------------------------------
// declareTeenRegistration
// ---------------------------------------------------------------------------

describe("declareTeenRegistration", () => {
  const declare = (uid: string, data: Record<string, unknown>, context = anonymousContext(uid)) =>
    call(declareTeenRegistration, { clientMetadata: CLIENT_METADATA, ...data }, context);

  it("an anonymous new account (no users record yet) gets the record and one change-log row", async () => {
    const result = await declare("newteen", { adultYearMonth: TEEN_MONTH, source: "age_screen" });

    expect(result).toEqual({
      success: true,
      group: "teen",
      adultYearMonth: TEEN_MONTH,
      alreadyDeclared: false,
    });
    expect(ageRecord("newteen")).toEqual({
      adultYearMonth: TEEN_MONTH,
      setBy: "self",
      source: "age_screen",
      setAt: "__serverTimestamp__",
    });
    // No users record is invented.
    expect(db().store.has("users/newteen")).toBe(false);

    const rows = ageRows();
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ actorId: "newteen", subjectType: "user", subjectId: "newteen" });
    expect(expectUidOnlyRow(rows[0])).toEqual({
      memberUserId: "newteen",
      fromGroup: "adult",
      toGroup: "teen",
      setBy: "self",
      source: "age_screen",
    });
    // The actor is a player under 18: the row keeps no device details.
    expect(rows[0].clientMetadata).toBeUndefined();
  });

  it("Apple's answer is stored with source apple", async () => {
    db().seed("users/appleteen", { userName: "AppleTeen" });
    await declare("appleteen", { adultYearMonth: TEEN_MONTH, source: "apple" });
    expect(ageRecord("appleteen")).toMatchObject({ setBy: "self", source: "apple" });
    expect(expectUidOnlyRow(ageRows()[0]).source).toBe("apple");
  });

  it("a member of an active family: the family's copy says teen and the row names the family", async () => {
    db().seed("users/memberteen", { userName: "MemberTeen", activeFamilyId: "fam1" });
    db().seed("families/fam1/members/memberteen", { role: "scout" });

    await declare("memberteen", { adultYearMonth: TEEN_MONTH, source: "age_screen" }, registeredContext("memberteen"));

    expect(db().store.get("families/fam1/members/memberteen")).toMatchObject({
      role: "scout",
      isTeen: true,
    });
    expect(expectUidOnlyRow(ageRows()[0]).familyId).toBe("fam1");
  });

  it("an activeFamilyId without a member row writes no copy and names no family", async () => {
    db().seed("users/loose", { userName: "Loose", activeFamilyId: "famGone" });
    await declare("loose", { adultYearMonth: TEEN_MONTH, source: "age_screen" });
    expect(db().docPathsMatching((path) => path.startsWith("families/"))).toEqual([]);
    expect(expectUidOnlyRow(ageRows()[0])).not.toHaveProperty("familyId");
  });

  it("a child: no write at all, even with a month that would be refused", async () => {
    db().seed("users/kid", { userName: "Kid", isChildAccount: true });
    const before = new Map(db().store);

    const result = await declare("kid", { adultYearMonth: "nonsense", source: "nowhere" });

    expect(result).toEqual({ success: true, group: "child", alreadyDeclared: true });
    expect(db().store).toEqual(before);
    expect(db().writeCount).toBe(0);
  });

  it("first capture wins: a stored month is kept and returned, nothing is written", async () => {
    db().seed("users/teen", { userName: "Teen" });
    await declare("teen", { adultYearMonth: TEEN_MONTH, source: "age_screen" });
    const writes = db().writeCount;

    const again = await declare("teen", { adultYearMonth: OTHER_TEEN_MONTH, source: "apple" });

    expect(again).toEqual({
      success: true,
      group: "teen",
      adultYearMonth: TEEN_MONTH,
      alreadyDeclared: true,
    });
    expect(ageRecord("teen")).toMatchObject({ adultYearMonth: TEEN_MONTH, source: "age_screen" });
    expect(db().writeCount).toBe(writes);
    expect(ageRows()).toHaveLength(1);
  });

  it("a parent's record is kept too (the player's answer never overrules it)", async () => {
    db().seed("users/teen", { userName: "Teen" });
    db().seed("users/teen/private/age", { adultYearMonth: TEEN_MONTH, setBy: "parent", setByRole: "creator" });
    const result = await declare("teen", { adultYearMonth: OTHER_TEEN_MONTH, source: "age_screen" });
    expect(result).toMatchObject({ group: "teen", adultYearMonth: TEEN_MONTH, alreadyDeclared: true });
    expect(ageRecord("teen")).toMatchObject({ setBy: "parent" });
  });

  it.each([
    ["missing", undefined],
    ["last month", LAST_MONTH],
    ["month 13", (NOW.getUTCFullYear() + 2) * 100 + 13],
    ["month 0", (NOW.getUTCFullYear() + 2) * 100],
    ["seven years ahead", (NOW.getUTCFullYear() + 7) * 100 + 1],
    ["a string", String(TEEN_MONTH)],
    ["a fraction", TEEN_MONTH + 0.5],
  ])("an invalid month (%s) is refused with adult_year_month_invalid and writes nothing", async (_label, month) => {
    const error = await declare("teen", { adultYearMonth: month, source: "age_screen" }).catch((e) => e);
    expect(error).toMatchObject({
      code: "invalid-argument",
      details: { reason: ADULT_YEAR_MONTH_INVALID_REASON },
    });
    expect(db().writeCount).toBe(0);
    expect(ageRecord("teen")).toBeUndefined();
  });

  it("an unknown source is refused with teen_source_invalid and writes nothing", async () => {
    const error = await declare("teen", { adultYearMonth: TEEN_MONTH, source: "settings" }).catch((e) => e);
    expect(error).toMatchObject({
      code: "invalid-argument",
      details: { reason: TEEN_SOURCE_INVALID_REASON },
    });
    expect(db().writeCount).toBe(0);
  });

  it("an unauthenticated caller is refused", async () => {
    await expect(
      call(declareTeenRegistration, { adultYearMonth: TEEN_MONTH, source: "age_screen" }, {})
    ).rejects.toMatchObject({ code: "unauthenticated" });
  });
});

// ---------------------------------------------------------------------------
// setFamilyMemberChildStatus with ageGroup (family settings)
// ---------------------------------------------------------------------------

describe("setFamilyMemberChildStatus: the teen group in family settings", () => {
  /** creator "parent", captain "cap", scouts "grown" (adult), "teen" (teen), "kid" (child). */
  function seedFamily(): void {
    db().seed("families/fam1", { name: "Testers", creatorId: "parent", status: "active" });
    db().seed("families/fam1/members/parent", { role: "creator" });
    db().seed("families/fam1/members/cap", { role: "captain" });
    db().seed("families/fam1/members/scout2", { role: "scout" });
    db().seed("families/fam1/members/grown", { role: "scout" });
    db().seed("families/fam1/members/teen", { role: "scout", isTeen: true });
    db().seed("families/fam1/members/kid", { role: "scout", isChild: true });
    db().seed("users/parent", { activeFamilyId: "fam1", userName: "Parent" });
    db().seed("users/parent/private/contact", { email: "parent@example.com" });
    db().seed("users/cap", { activeFamilyId: "fam1", userName: "Cap" });
    db().seed("users/scout2", { activeFamilyId: "fam1", userName: "Scout2" });
    db().seed("users/grown", { activeFamilyId: "fam1", userName: "Grown" });
    db().seed("users/teen", { activeFamilyId: "fam1", userName: "Teen" });
    db().seed("users/teen/private/age", {
      adultYearMonth: TEEN_MONTH,
      setBy: "self",
      source: "age_screen",
    });
    db().seed("users/kid", { activeFamilyId: "fam1", userName: "Kid", isChildAccount: true });
  }

  const set = (actor: string, data: Record<string, unknown>) =>
    call(
      setFamilyMemberChildStatus,
      { familyId: "fam1", clientMetadata: CLIENT_METADATA, ...data },
      registeredContext(actor)
    );

  beforeEach(seedFamily);

  it("Set as a teen: the record (set by the parent), the family's copy, one row; no consent request", async () => {
    const result = await set("parent", { memberId: "grown", ageGroup: "teen", adultYearMonth: TEEN_MONTH });

    expect(result).toEqual({ success: true, isChildAccount: false, ageGroup: "teen" });
    expect(ageRecord("grown")).toEqual({
      adultYearMonth: TEEN_MONTH,
      setBy: "parent",
      setByRole: "creator",
      setAt: "__serverTimestamp__",
    });
    expect(db().store.get("families/fam1/members/grown")).toMatchObject({ isTeen: true });
    expect(db().store.get("users/grown")?.isChildAccount).toBeUndefined();

    const rows = ageRows();
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ actorId: "parent", subjectType: "user", subjectId: "grown" });
    expect(expectUidOnlyRow(rows[0])).toEqual({
      memberUserId: "grown",
      familyId: "fam1",
      fromGroup: "adult",
      toGroup: "teen",
      setBy: "creator",
      source: "family_settings",
    });
    expect(db().docPathsMatching((path) => path.startsWith("consent_requests/"))).toEqual([]);
  });

  it("Set as a teen by a captain records the captain", async () => {
    await set("cap", { memberId: "grown", ageGroup: "teen", adultYearMonth: TEEN_MONTH });
    expect(ageRecord("grown")).toMatchObject({ setBy: "parent", setByRole: "captain" });
    expect(expectUidOnlyRow(ageRows()[0]).setBy).toBe("captain");
  });

  it("Set as a teen on a teen with a LATER month needs no reason; one row names month_later", async () => {
    const result = await set("parent", { memberId: "teen", ageGroup: "teen", adultYearMonth: OTHER_TEEN_MONTH });
    expect(result.ageGroup).toBe("teen");
    expect(ageRecord("teen")).toMatchObject({ adultYearMonth: OTHER_TEEN_MONTH, setBy: "parent" });
    expect(db().store.get("families/fam1/members/teen")).toMatchObject({ isTeen: true });
    const rows = ageRows();
    expect(rows).toHaveLength(1);
    expect(expectUidOnlyRow(rows[0])).toEqual({
      memberUserId: "teen",
      familyId: "fam1",
      fromGroup: "teen",
      toGroup: "teen",
      setBy: "creator",
      source: "family_settings",
      change: "month_later",
    });
  });

  it("Set as a teen on a teen with the SAME month writes no row", async () => {
    await set("parent", { memberId: "teen", ageGroup: "teen", adultYearMonth: TEEN_MONTH });
    expect(ageRecord("teen")).toMatchObject({ adultYearMonth: TEEN_MONTH, setBy: "parent" });
    expect(ageRows()).toHaveLength(0);
  });

  it.each([[undefined], ["child_turned_13"], ["felt_like_it"]])(
    "Set as a teen on a teen with an EARLIER month and reason %s is refused with teen_clear_reason_required",
    async (reason) => {
      const before = new Map(db().store);
      const error = await set("cap", {
        memberId: "teen",
        ageGroup: "teen",
        adultYearMonth: EARLIER_TEEN_MONTH,
        correctionReason: reason,
      }).catch((e) => e);
      expect(error).toMatchObject({ code: "invalid-argument", details: { reason: TEEN_CLEAR_REASON_REQUIRED_REASON } });
      expect(db().store).toEqual(before);
    }
  );

  it("Set as a teen on a teen with an EARLIER month and a reason: the record, one row with month_earlier", async () => {
    const result = await set("cap", {
      memberId: "teen",
      ageGroup: "teen",
      adultYearMonth: EARLIER_TEEN_MONTH,
      correctionReason: "flag_set_in_error",
    });
    expect(result).toEqual({ success: true, isChildAccount: false, ageGroup: "teen" });
    expect(ageRecord("teen")).toMatchObject({ adultYearMonth: EARLIER_TEEN_MONTH, setBy: "parent", setByRole: "captain" });
    expect(db().store.get("families/fam1/members/teen")).toMatchObject({ isTeen: true });
    const rows = ageRows();
    expect(rows).toHaveLength(1);
    expect(expectUidOnlyRow(rows[0])).toEqual({
      memberUserId: "teen",
      familyId: "fam1",
      fromGroup: "teen",
      toGroup: "teen",
      setBy: "captain",
      source: "family_settings",
      reason: "flag_set_in_error",
      change: "month_earlier",
    });
  });

  it("Set as a teen with any month for an adult whose month has passed needs no reason (adult to teen)", async () => {
    db().seed("users/teen/private/age", { adultYearMonth: LAST_MONTH, setBy: "self", source: "age_screen" });
    await set("parent", { memberId: "teen", ageGroup: "teen", adultYearMonth: EARLIER_TEEN_MONTH });
    expect(ageRecord("teen")).toMatchObject({ adultYearMonth: EARLIER_TEEN_MONTH });
    expect(expectUidOnlyRow(ageRows()[0])).toMatchObject({ fromGroup: "adult", toGroup: "teen" });
    expect(expectUidOnlyRow(ageRows()[0])).not.toHaveProperty("change");
  });

  it("Set as a teen on a child is refused with member_is_child; nothing is written", async () => {
    const before = new Map(db().store);
    const error = await set("parent", { memberId: "kid", ageGroup: "teen", adultYearMonth: TEEN_MONTH }).catch((e) => e);
    expect(error).toMatchObject({ code: "failed-precondition", details: { reason: MEMBER_IS_CHILD_REASON } });
    expect(db().store).toEqual(before);
  });

  it("Set as a teen with an invalid month is refused with adult_year_month_invalid", async () => {
    const before = new Map(db().store);
    for (const month of [undefined, LAST_MONTH, (NOW.getUTCFullYear() + 7) * 100 + 1]) {
      const error = await set("parent", { memberId: "grown", ageGroup: "teen", adultYearMonth: month }).catch((e) => e);
      expect(error).toMatchObject({ code: "invalid-argument", details: { reason: ADULT_YEAR_MONTH_INVALID_REASON } });
    }
    expect(db().store).toEqual(before);
  });

  it("an unknown ageGroup is refused with age_group_invalid", async () => {
    const error = await set("parent", { memberId: "grown", ageGroup: "senior" }).catch((e) => e);
    expect(error).toMatchObject({ code: "invalid-argument", details: { reason: AGE_GROUP_INVALID_REASON } });
  });

  it("the same role checks as the child mark: a scout, oneself, the creator", async () => {
    await expect(
      set("scout2", { memberId: "grown", ageGroup: "teen", adultYearMonth: TEEN_MONTH })
    ).rejects.toMatchObject({ code: "permission-denied" });
    await expect(
      set("cap", { memberId: "cap", ageGroup: "teen", adultYearMonth: TEEN_MONTH })
    ).rejects.toMatchObject({ code: "failed-precondition" });
    await expect(
      set("cap", { memberId: "parent", ageGroup: "teen", adultYearMonth: TEEN_MONTH })
    ).rejects.toMatchObject({ code: "failed-precondition" });
    await expect(
      set("cap", { memberId: "parent", ageGroup: "adult", correctionReason: "teen_turned_18" })
    ).rejects.toMatchObject({ code: "failed-precondition" });
    expect(ageRows()).toHaveLength(0);
  });

  it("Set as an adult: the record goes, the copy says not a teen, one row with the reason", async () => {
    const result = await set("cap", { memberId: "teen", ageGroup: "adult", correctionReason: "teen_turned_18" });

    expect(result).toEqual({ success: true, isChildAccount: false, ageGroup: "adult" });
    expect(ageRecord("teen")).toBeUndefined();
    expect(db().store.get("families/fam1/members/teen")).toMatchObject({ isTeen: false });
    expect(expectUidOnlyRow(ageRows()[0])).toEqual({
      memberUserId: "teen",
      familyId: "fam1",
      fromGroup: "teen",
      toGroup: "adult",
      setBy: "captain",
      source: "family_settings",
      reason: "teen_turned_18",
    });
  });

  it.each([[undefined], ["child_turned_13"], ["felt_like_it"]])(
    "Set as an adult with reason %s is refused with teen_clear_reason_required",
    async (reason) => {
      const error = await set("parent", { memberId: "teen", ageGroup: "adult", correctionReason: reason }).catch((e) => e);
      expect(error).toMatchObject({ code: "invalid-argument", details: { reason: TEEN_CLEAR_REASON_REQUIRED_REASON } });
      expect(ageRecord("teen")).toBeDefined();
    }
  );

  it("Set as an adult for an adult is refused with member_not_teen", async () => {
    const error = await set("parent", { memberId: "grown", ageGroup: "adult", correctionReason: "flag_set_in_error" }).catch((e) => e);
    expect(error).toMatchObject({ code: "failed-precondition", details: { reason: MEMBER_NOT_TEEN_REASON } });
  });

  it("Set as an adult for a child is refused with member_is_child", async () => {
    const error = await set("parent", { memberId: "kid", ageGroup: "adult", correctionReason: "flag_set_in_error" }).catch((e) => e);
    expect(error).toMatchObject({ code: "failed-precondition", details: { reason: MEMBER_IS_CHILD_REASON } });
    expect(db().store.get("users/kid")?.isChildAccount).toBe(true);
  });

  it("Set as an adult when the month has passed removes the record and the copy, with no row (time, not a decision)", async () => {
    db().seed("users/teen/private/age", { adultYearMonth: LAST_MONTH, setBy: "self", source: "age_screen" });
    const result = await set("parent", { memberId: "teen", ageGroup: "adult", correctionReason: "teen_turned_18" });
    expect(result.ageGroup).toBe("adult");
    expect(ageRecord("teen")).toBeUndefined();
    expect(db().store.get("families/fam1/members/teen")).toMatchObject({ isTeen: false });
    expect(ageRows()).toHaveLength(0);
  });

  it("Set as an adult when only the family's copy still says teen fixes the copy", async () => {
    db().store.delete("users/teen/private/age");
    await set("parent", { memberId: "teen", ageGroup: "adult", correctionReason: "teen_turned_18" });
    expect(db().store.get("families/fam1/members/teen")).toMatchObject({ isTeen: false });
    expect(ageRows()).toHaveLength(0);
  });

  it("the child correction to a teen: today's clear, the record, the copy, CORRECTED and one row", async () => {
    const result = await set("parent", {
      memberId: "kid",
      isChild: false,
      correctionReason: "child_turned_13",
      ageGroup: "teen",
      adultYearMonth: TEEN_MONTH,
    });

    expect(result).toEqual({ success: true, isChildAccount: false, ageGroup: "teen" });
    expect(db().store.get("users/kid")?.isChildAccount).toBe(false);
    expect(db().store.get("families/fam1/members/kid")).toMatchObject({ isChild: false, isTeen: true });
    expect(ageRecord("kid")).toMatchObject({ adultYearMonth: TEEN_MONTH, setBy: "parent", setByRole: "creator" });
    expect(rowsOfType("AUDIT_PARENTAL_CONSENT_CORRECTED")).toHaveLength(1);
    expect(expectUidOnlyRow(ageRows()[0])).toEqual({
      memberUserId: "kid",
      familyId: "fam1",
      fromGroup: "child",
      toGroup: "teen",
      setBy: "creator",
      source: "family_settings",
      reason: "child_turned_13",
    });
  });

  it("the child correction to a teen with an invalid month clears nothing", async () => {
    const before = new Map(db().store);
    const error = await set("parent", {
      memberId: "kid",
      isChild: false,
      correctionReason: "flag_set_in_error",
      ageGroup: "teen",
      adultYearMonth: LAST_MONTH,
    }).catch((e) => e);
    expect(error).toMatchObject({ code: "invalid-argument", details: { reason: ADULT_YEAR_MONTH_INVALID_REASON } });
    expect(db().store).toEqual(before);
  });

  it("the child correction to an adult (or with no ageGroup) is today's clear: no record, no row", async () => {
    const result = await set("parent", {
      memberId: "kid",
      isChild: false,
      correctionReason: "flag_set_in_error",
      ageGroup: "adult",
    });
    expect(result).toEqual({ success: true, isChildAccount: false, ageGroup: "adult" });
    expect(db().store.get("users/kid")?.isChildAccount).toBe(false);
    expect(ageRecord("kid")).toBeUndefined();
    expect(db().store.get("families/fam1/members/kid")).not.toHaveProperty("isTeen");
    expect(rowsOfType("AUDIT_PARENTAL_CONSENT_CORRECTED")).toHaveLength(1);
    expect(ageRows()).toHaveLength(0);
  });

  it.each([
    ["a teen, to a teen", "teen", { ageGroup: "teen", adultYearMonth: OTHER_TEEN_MONTH }],
    ["a teen, with no ageGroup", "teen", {}],
    ["an adult", "grown", { ageGroup: "adult" }],
  ] as const)(
    "the child correction on %s (no child) is refused with member_not_child; nothing is written",
    async (_label, memberId, extra) => {
      const before = new Map(db().store);
      const error = await set("parent", {
        memberId,
        isChild: false,
        correctionReason: "flag_set_in_error",
        ...extra,
      }).catch((e) => e);
      expect(error).toMatchObject({ code: "failed-precondition", details: { reason: MEMBER_NOT_CHILD_REASON } });
      expect(db().store).toEqual(before);
      expect(rowsOfType("AUDIT_PARENTAL_CONSENT_CORRECTED")).toHaveLength(0);
    }
  );

  it("the child correction still repairs a family copy that says child when the account flag does not", async () => {
    db().seed("users/kid", { activeFamilyId: "fam1", userName: "Kid" });
    const result = await set("parent", { memberId: "kid", isChild: false, correctionReason: "flag_set_in_error" });
    expect(result).toMatchObject({ isChildAccount: false, ageGroup: "adult" });
    expect(db().store.get("families/fam1/members/kid")).toMatchObject({ isChild: false });
  });

  it("Mark as a child on a teen: the record goes, the copy says child and not teen, one row", async () => {
    const result = await set("parent", {
      memberId: "teen",
      isChild: true,
      consentAcknowledged: true,
      guardianAffirmed: true,
      expectedAgeOutYearMonth: (NOW.getUTCFullYear() + 1) * 100 + 3,
      ...LAUNCH_CONSENT_PAYLOAD,
      // Ignored on isChild: true.
      ageGroup: "teen",
      adultYearMonth: TEEN_MONTH,
    });

    expect(result).toMatchObject({ success: true, isChildAccount: true, ageGroup: "child" });
    expect(db().store.get("users/teen")?.isChildAccount).toBe(true);
    expect(ageRecord("teen")).toBeUndefined();
    expect(db().store.get("families/fam1/members/teen")).toMatchObject({ isChild: true, isTeen: false });
    expect(expectUidOnlyRow(ageRows()[0])).toEqual({
      memberUserId: "teen",
      familyId: "fam1",
      fromGroup: "teen",
      toGroup: "child",
      setBy: "creator",
      source: "family_settings",
    });
  });

  it("Mark as a child on an adult writes the copy's isTeen false and no change-log row", async () => {
    await set("parent", {
      memberId: "grown",
      isChild: true,
      consentAcknowledged: true,
      guardianAffirmed: true,
      expectedAgeOutYearMonth: (NOW.getUTCFullYear() + 1) * 100 + 3,
      ...LAUNCH_CONSENT_PAYLOAD,
    });
    expect(db().store.get("families/fam1/members/grown")).toMatchObject({ isChild: true, isTeen: false });
    expect(ageRows()).toHaveLength(0);
  });
});

// ---------------------------------------------------------------------------
// The join request and its approval
// ---------------------------------------------------------------------------

describe("the join request carries the requester's group, and the approval sets it", () => {
  const run = {
    createFamily: (uid: string, name: string) =>
      call(createFamily, { name }, registeredContext(uid)) as Promise<{ familyId: string }>,
    createShareCode: (uid: string, familyId: string) =>
      call(createShareCode, { type: "family", familyId }, registeredContext(uid)) as Promise<{
        code: string;
      }>,
    redeemShareCode: (uid: string, code: string) =>
      call(redeemShareCode, { code, expectedType: "family" }, registeredContext(uid)) as Promise<{
        inviteId: string;
      }>,
    acceptInvite: (uid: string, inviteId: string) =>
      call(respondToFamilyInvite_UserStep, { inviteId, response: "accept" }, registeredContext(uid)),
    approve: (uid: string, payload: Record<string, unknown>) =>
      call(
        approveFamilyJoinRequest_CaptainStep,
        { response: "approve", clientMetadata: CLIENT_METADATA, ...payload },
        registeredContext(uid)
      ),
  };

  beforeEach(() => {
    db().seed("users/captainA", { userName: "CaptainA" });
    db().seed("users/captainA/private/contact", { email: "captain@example.com" });
    db().seed("users/joiner", { userName: "Joiner" });
  });

  /** A family made by captainA, and a pending row from `joiner` with real lineage. */
  async function joinRequest(): Promise<{ familyId: string; requestId: string; row: Record<string, unknown> }> {
    const { familyId } = await run.createFamily("captainA", "Real Family");
    const { code } = await run.createShareCode("captainA", familyId);
    const { inviteId } = await run.redeemShareCode("joiner", code);
    await run.acceptInvite("joiner", inviteId);
    const prefix = `families/${familyId}/pending/`;
    const rows = [...db().store.entries()].filter(([path]) => path.startsWith(prefix));
    expect(rows).toHaveLength(1);
    return { familyId, requestId: rows[0][0].slice(prefix.length), row: rows[0][1] };
  }

  function addSecondAdult(familyId: string): void {
    db().seed("users/otherparent", { userName: "OtherParent", activeFamilyId: familyId });
    db().seed(`families/${familyId}/members/otherparent`, { role: "captain" });
  }

  /** A teen captain: never the "other adult" of the 72-hour rule. */
  function addTeenMember(familyId: string): void {
    db().seed("users/teencap", { userName: "TeenCap", activeFamilyId: familyId });
    db().seed(`families/${familyId}/members/teencap`, { role: "captain", isTeen: true });
  }

  function seasonFamily(familyId: string, requestId: string): void {
    const family = db().store.get(`families/${familyId}`)!;
    db().seed(`families/${familyId}`, {
      ...family,
      createdAt: Date.now() - GUARDIAN_CLEAR_SEASONING_WINDOW_MS - 60_000,
    });
    const requestPath = `families/${familyId}/pending/${requestId}`;
    db().seed(requestPath, { ...db().store.get(requestPath)!, createdAt: Date.now() });
  }

  const member = (familyId: string) => db().store.get(`families/${familyId}/members/joiner`);

  it.each([
    ["a teen", { adultYearMonth: TEEN_MONTH }, {}, true],
    ["an adult", undefined, {}, false],
    ["a passed month", { adultYearMonth: LAST_MONTH }, {}, false],
    ["a child holding a record", { adultYearMonth: TEEN_MONTH }, { isChildAccount: true, ageOutYearMonth: 203703 }, false],
  ] as const)("the pending row from %s carries requesterIsTeen", async (_label, record, userExtra, expected) => {
    db().seed("users/joiner", { userName: "Joiner", ...userExtra });
    if (record) db().seed("users/joiner/private/age", record);
    const { row } = await joinRequest();
    expect(row.requesterIsTeen).toBe(expected);
    // Never the month.
    expect(JSON.stringify(row)).not.toContain(String(TEEN_MONTH));
  });

  it("requesterIsTeen goes with the username and avatar when the row is approved", async () => {
    db().seed("users/joiner", { userName: "Joiner", avatarId: "scout_otter" });
    db().seed("users/joiner/private/age", { adultYearMonth: TEEN_MONTH, setBy: "self", source: "age_screen" });
    const { familyId, requestId, row } = await joinRequest();
    expect(row).toMatchObject({ requesterIsTeen: true, userName: "Joiner", avatarId: "scout_otter" });

    await run.approve("captainA", { familyId, requestId });

    const decided = db().store.get(`families/${familyId}/pending/${requestId}`)!;
    expect(decided.status).toBe("approved");
    for (const key of ["requesterIsTeen", "userName", "avatarId"]) {
      expect(decided).not.toHaveProperty(key);
    }
  });

  it("requesterIsTeen goes with the username and avatar when the row is declined", async () => {
    db().seed("users/joiner", { userName: "Joiner", avatarId: "scout_otter" });
    const { familyId, requestId, row } = await joinRequest();
    expect(row.requesterIsTeen).toBe(false);

    await call(
      approveFamilyJoinRequest_CaptainStep,
      { familyId, requestId, response: "decline" },
      registeredContext("captainA")
    );

    const decided = db().store.get(`families/${familyId}/pending/${requestId}`)!;
    expect(decided.status).toBe("declined");
    for (const key of ["requesterIsTeen", "userName", "avatarId"]) {
      expect(decided).not.toHaveProperty(key);
    }
  });

  it("the removal every decided row and invite spreads names requesterIsTeen with the identity", () => {
    expect(Object.keys(pendingRequestIdentityRemoval()).sort()).toEqual(
      ["avatarId", "requesterIsTeen", "userName"].sort()
    );
  });

  it("a teen approved with no ageGroup keeps the record; the copy says teen; no row", async () => {
    db().seed("users/joiner/private/age", { adultYearMonth: TEEN_MONTH, setBy: "self", source: "age_screen" });
    const { familyId, requestId } = await joinRequest();

    await run.approve("captainA", { familyId, requestId });

    expect(member(familyId)).toMatchObject({ role: "scout", isTeen: true });
    expect(ageRecord("joiner")).toMatchObject({ adultYearMonth: TEEN_MONTH });
    expect(ageRows()).toHaveLength(0);
  });

  it("an adult approved with no ageGroup gets isTeen false", async () => {
    const { familyId, requestId } = await joinRequest();
    await run.approve("captainA", { familyId, requestId });
    expect(member(familyId)).toMatchObject({ isTeen: false });
    expect(ageRows()).toHaveLength(0);
  });

  it("an adult approved as a teen: record, copy, one row; no acknowledgements needed, even in a new family", async () => {
    const { familyId, requestId } = await joinRequest();

    await run.approve("captainA", { familyId, requestId, ageGroup: "teen", adultYearMonth: TEEN_MONTH });

    expect(member(familyId)).toMatchObject({ isTeen: true });
    expect(db().store.get("users/joiner")?.activeFamilyId).toBe(familyId);
    expect(ageRecord("joiner")).toEqual({
      adultYearMonth: TEEN_MONTH,
      setBy: "parent",
      setByRole: "creator",
      setAt: "__serverTimestamp__",
    });
    const rows = ageRows();
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ actorId: "captainA", subjectId: "joiner" });
    expect(expectUidOnlyRow(rows[0])).toEqual({
      memberUserId: "joiner",
      familyId,
      fromGroup: "adult",
      toGroup: "teen",
      setBy: "creator",
      source: "join_approval",
    });
  });

  it("an adult approved as a teen with an invalid month is refused and not admitted", async () => {
    const { familyId, requestId } = await joinRequest();
    const error = await run
      .approve("captainA", { familyId, requestId, ageGroup: "teen", adultYearMonth: LAST_MONTH })
      .catch((e) => e);
    expect(error).toMatchObject({ code: "invalid-argument", details: { reason: ADULT_YEAR_MONTH_INVALID_REASON } });
    expect(member(familyId)).toBeUndefined();
    expect(ageRecord("joiner")).toBeUndefined();
  });

  it("an adult approved as an adult changes nothing", async () => {
    const { familyId, requestId } = await joinRequest();
    await run.approve("captainA", { familyId, requestId, ageGroup: "adult" });
    expect(member(familyId)).toMatchObject({ isTeen: false });
    expect(ageRows()).toHaveLength(0);
  });

  describe("a teen set as an adult at approval", () => {
    const EVIDENCE = {
      ageGroup: "adult",
      consentAcknowledged: true,
      guardianAffirmed: true,
      correctionReason: "teen_turned_18",
    };

    beforeEach(() => {
      db().seed("users/joiner/private/age", { adultYearMonth: TEEN_MONTH, setBy: "self", source: "age_screen" });
    });

    it("the 72-hour rule: a new single-adult family is refused with family_too_new_for_teen_clear", async () => {
      const { familyId, requestId } = await joinRequest();
      const error = await run.approve("captainA", { familyId, requestId, ...EVIDENCE }).catch((e) => e);
      expect(error).toMatchObject({
        code: "failed-precondition",
        message: GUARDIAN_TEEN_CLEAR_SEASONING_MESSAGE,
        details: { reason: FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON },
      });
      expect(member(familyId)).toBeUndefined();
      expect(ageRecord("joiner")).toBeDefined();
      expect(ageRows()).toHaveLength(0);
    });

    it("a second adult in the family lets it through: record gone, copy not teen, one row", async () => {
      const { familyId, requestId } = await joinRequest();
      addSecondAdult(familyId);

      await run.approve("captainA", { familyId, requestId, ...EVIDENCE });

      expect(member(familyId)).toMatchObject({ isTeen: false });
      expect(ageRecord("joiner")).toBeUndefined();
      expect(expectUidOnlyRow(ageRows()[0])).toEqual({
        memberUserId: "joiner",
        familyId,
        fromGroup: "teen",
        toGroup: "adult",
        setBy: "creator",
        source: "join_approval",
        reason: "teen_turned_18",
      });
    });

    it("a teen in the family is not the other adult: still family_too_new_for_teen_clear", async () => {
      const { familyId, requestId } = await joinRequest();
      addTeenMember(familyId);
      const error = await run.approve("captainA", { familyId, requestId, ...EVIDENCE }).catch((e) => e);
      expect(error).toMatchObject({ details: { reason: FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON } });
      expect(member(familyId)).toBeUndefined();
      expect(ageRecord("joiner")).toBeDefined();
    });

    it("a family older than the window lets it through", async () => {
      const { familyId, requestId } = await joinRequest();
      seasonFamily(familyId, requestId);
      await run.approve("captainA", { familyId, requestId, ...EVIDENCE, correctionReason: "flag_set_in_error" });
      expect(ageRecord("joiner")).toBeUndefined();
      expect(expectUidOnlyRow(ageRows()[0]).reason).toBe("flag_set_in_error");
    });

    it.each([
      ["no acknowledgements", { consentAcknowledged: undefined, guardianAffirmed: undefined }, "failed-precondition"],
      ["one acknowledgement", { guardianAffirmed: false }, "failed-precondition"],
      ["no reason", { correctionReason: undefined }, "invalid-argument"],
      ["a child's reason", { correctionReason: "child_turned_13" }, "invalid-argument"],
    ] as const)("%s is refused with teen_clear_evidence_required", async (_label, patch, code) => {
      const { familyId, requestId } = await joinRequest();
      addSecondAdult(familyId);
      const error = await run.approve("captainA", { familyId, requestId, ...EVIDENCE, ...patch }).catch((e) => e);
      expect(error).toMatchObject({ code, details: { reason: TEEN_CLEAR_EVIDENCE_REQUIRED_REASON } });
      expect(member(familyId)).toBeUndefined();
      expect(ageRecord("joiner")).toBeDefined();
    });

    it("an unknown ageGroup is refused with age_group_invalid", async () => {
      const { familyId, requestId } = await joinRequest();
      const error = await run.approve("captainA", { familyId, requestId, ageGroup: "elder" }).catch((e) => e);
      expect(error).toMatchObject({ code: "invalid-argument", details: { reason: AGE_GROUP_INVALID_REASON } });
    });
  });

  describe("a teen given another month at approval", () => {
    const EARLIER = {
      ageGroup: "teen",
      adultYearMonth: EARLIER_TEEN_MONTH,
      consentAcknowledged: true,
      guardianAffirmed: true,
      correctionReason: "flag_set_in_error",
    };

    beforeEach(() => {
      db().seed("users/joiner/private/age", { adultYearMonth: TEEN_MONTH, setBy: "self", source: "age_screen" });
    });

    it("a LATER month needs no acknowledgements, even in a new family; one row names month_later", async () => {
      const { familyId, requestId } = await joinRequest();
      await run.approve("captainA", { familyId, requestId, ageGroup: "teen", adultYearMonth: OTHER_TEEN_MONTH });
      expect(member(familyId)).toMatchObject({ isTeen: true });
      expect(ageRecord("joiner")).toMatchObject({ adultYearMonth: OTHER_TEEN_MONTH, setBy: "parent" });
      expect(expectUidOnlyRow(ageRows()[0])).toEqual({
        memberUserId: "joiner",
        familyId,
        fromGroup: "teen",
        toGroup: "teen",
        setBy: "creator",
        source: "join_approval",
        change: "month_later",
      });
    });

    it("the SAME month writes no row", async () => {
      const { familyId, requestId } = await joinRequest();
      await run.approve("captainA", { familyId, requestId, ageGroup: "teen", adultYearMonth: TEEN_MONTH });
      expect(member(familyId)).toMatchObject({ isTeen: true });
      expect(ageRows()).toHaveLength(0);
    });

    it("an EARLIER month in a new single-adult family is refused with family_too_new_for_teen_clear", async () => {
      const { familyId, requestId } = await joinRequest();
      const error = await run.approve("captainA", { familyId, requestId, ...EARLIER }).catch((e) => e);
      expect(error).toMatchObject({
        code: "failed-precondition",
        details: { reason: FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON },
      });
      expect(member(familyId)).toBeUndefined();
      expect(ageRecord("joiner")).toMatchObject({ adultYearMonth: TEEN_MONTH });
      expect(ageRows()).toHaveLength(0);
    });

    it("an EARLIER month with only a teen as the other member is still refused", async () => {
      const { familyId, requestId } = await joinRequest();
      addTeenMember(familyId);
      const error = await run.approve("captainA", { familyId, requestId, ...EARLIER }).catch((e) => e);
      expect(error).toMatchObject({ details: { reason: FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON } });
      expect(ageRecord("joiner")).toMatchObject({ adultYearMonth: TEEN_MONTH });
    });

    it("an EARLIER month with a second adult and the evidence: the record, one row with month_earlier", async () => {
      const { familyId, requestId } = await joinRequest();
      addSecondAdult(familyId);
      await run.approve("captainA", { familyId, requestId, ...EARLIER });
      expect(member(familyId)).toMatchObject({ isTeen: true });
      expect(ageRecord("joiner")).toMatchObject({ adultYearMonth: EARLIER_TEEN_MONTH, setBy: "parent" });
      expect(expectUidOnlyRow(ageRows()[0])).toEqual({
        memberUserId: "joiner",
        familyId,
        fromGroup: "teen",
        toGroup: "teen",
        setBy: "creator",
        source: "join_approval",
        reason: "flag_set_in_error",
        change: "month_earlier",
      });
    });

    it("an EARLIER month in a family older than the window lets it through", async () => {
      const { familyId, requestId } = await joinRequest();
      seasonFamily(familyId, requestId);
      await run.approve("captainA", { familyId, requestId, ...EARLIER, correctionReason: "teen_turned_18" });
      expect(ageRecord("joiner")).toMatchObject({ adultYearMonth: EARLIER_TEEN_MONTH });
      expect(expectUidOnlyRow(ageRows()[0])).toMatchObject({ reason: "teen_turned_18", change: "month_earlier" });
    });

    it.each([
      ["no acknowledgements", { consentAcknowledged: undefined, guardianAffirmed: undefined }, "failed-precondition"],
      ["one acknowledgement", { consentAcknowledged: false }, "failed-precondition"],
      ["no reason", { correctionReason: undefined }, "invalid-argument"],
      ["a child's reason", { correctionReason: "child_turned_13" }, "invalid-argument"],
    ] as const)("an EARLIER month with %s is refused with teen_clear_evidence_required", async (_label, patch, code) => {
      const { familyId, requestId } = await joinRequest();
      addSecondAdult(familyId);
      const error = await run.approve("captainA", { familyId, requestId, ...EARLIER, ...patch }).catch((e) => e);
      expect(error).toMatchObject({ code, details: { reason: TEEN_CLEAR_EVIDENCE_REQUIRED_REASON } });
      expect(member(familyId)).toBeUndefined();
      expect(ageRecord("joiner")).toMatchObject({ adultYearMonth: TEEN_MONTH });
    });
  });

  describe("a child requester", () => {
    const CLEAR = {
      isChild: false,
      consentAcknowledged: true,
      guardianAffirmed: true,
      correctionReason: "child_turned_13",
    };

    beforeEach(() => {
      db().seed("users/joiner", { userName: "Joiner", isChildAccount: true, ageOutYearMonth: 203703 });
    });

    it("set as a teen: today's clear, then the record and the copy; CORRECTED and one row", async () => {
      const { familyId, requestId } = await joinRequest();
      addSecondAdult(familyId);

      await run.approve("captainA", { familyId, requestId, ...CLEAR, ageGroup: "teen", adultYearMonth: TEEN_MONTH });

      expect(db().store.get("users/joiner")?.isChildAccount).toBe(false);
      expect(member(familyId)).toMatchObject({ isChild: false, isTeen: true });
      expect(ageRecord("joiner")).toMatchObject({ adultYearMonth: TEEN_MONTH, setBy: "parent", setByRole: "creator" });
      expect(rowsOfType("AUDIT_PARENTAL_CONSENT_CORRECTED")).toHaveLength(1);
      expect(expectUidOnlyRow(ageRows()[0])).toEqual({
        memberUserId: "joiner",
        familyId,
        fromGroup: "child",
        toGroup: "teen",
        setBy: "creator",
        source: "join_approval",
        reason: "child_turned_13",
      });
    });

    it("set as a teen in a new single-adult family keeps the child's rule and reason", async () => {
      const { familyId, requestId } = await joinRequest();
      const error = await run
        .approve("captainA", { familyId, requestId, ...CLEAR, ageGroup: "teen", adultYearMonth: TEEN_MONTH })
        .catch((e) => e);
      expect(error).toMatchObject({ details: { reason: FAMILY_TOO_NEW_FOR_CHILD_CLEAR_REASON } });
      expect(db().store.get("users/joiner")?.isChildAccount).toBe(true);
      expect(ageRecord("joiner")).toBeUndefined();
    });

    it("a teen in the family is not the other adult for a child's clear either", async () => {
      const { familyId, requestId } = await joinRequest();
      addTeenMember(familyId);
      const error = await run.approve("captainA", { familyId, requestId, ...CLEAR }).catch((e) => e);
      expect(error).toMatchObject({ details: { reason: FAMILY_TOO_NEW_FOR_CHILD_CLEAR_REASON } });
      expect(db().store.get("users/joiner")?.isChildAccount).toBe(true);
      expect(member(familyId)).toBeUndefined();
    });

    it("set as a teen with an invalid month is refused before anything moves", async () => {
      const { familyId, requestId } = await joinRequest();
      addSecondAdult(familyId);
      const error = await run
        .approve("captainA", { familyId, requestId, ...CLEAR, ageGroup: "teen", adultYearMonth: "soon" })
        .catch((e) => e);
      expect(error).toMatchObject({ code: "invalid-argument", details: { reason: ADULT_YEAR_MONTH_INVALID_REASON } });
      expect(db().store.get("users/joiner")?.isChildAccount).toBe(true);
      expect(member(familyId)).toBeUndefined();
    });

    it("set as an adult is today's clear: no record, isTeen false, no change-log row", async () => {
      const { familyId, requestId } = await joinRequest();
      addSecondAdult(familyId);
      await run.approve("captainA", { familyId, requestId, ...CLEAR, ageGroup: "adult" });
      expect(db().store.get("users/joiner")?.isChildAccount).toBe(false);
      expect(member(familyId)).toMatchObject({ isChild: false, isTeen: false });
      expect(ageRecord("joiner")).toBeUndefined();
      expect(ageRows()).toHaveLength(0);
    });
  });
});

// ---------------------------------------------------------------------------
// createFamily: the creator's copy
// ---------------------------------------------------------------------------

// SRS L126 (owner 2026-12-23, "Adults only"): a teen can join a family, not create one. Until
// that day a teen creator got the family's copy `isTeen`.
describe("createFamily refuses a teen and gives an adult creator no isTeen key", () => {
  const create = (uid: string) =>
    call(createFamily, { name: "Fam", clientMetadata: CLIENT_METADATA }, registeredContext(uid)) as Promise<{
      familyId: string;
    }>;

  it.each([
    ["a month three years ahead", TEEN_MONTH, "apple"],
    ["this month, which still counts as a teen", THIS_MONTH, "age_screen"],
  ])("a caller whose teen record holds %s is refused and no family is written", async (_label, month, source) => {
    db().seed("users/teencreator", { userName: "TeenCreator" });
    db().seed("users/teencreator/private/age", { adultYearMonth: month, setBy: "self", source });
    await expect(create("teencreator")).rejects.toMatchObject({
      code: "permission-denied",
      message: "Only an adult can create a family",
      details: { reason: TEEN_CANNOT_CREATE_FAMILY_REASON },
    });
    expect([...db().store.keys()].filter((path) => path.startsWith("families/"))).toEqual([]);
    expect(db().store.get("users/teencreator")?.activeFamilyId).toBeUndefined();
  });

  it.each([
    ["no record", undefined],
    ["a passed month", { adultYearMonth: LAST_MONTH, setBy: "self", source: "age_screen" }],
  ])("a creator with %s gets no isTeen key", async (_label, record) => {
    db().seed("users/grownup", { userName: "Grownup" });
    if (record) db().seed("users/grownup/private/age", record);
    const { familyId } = await create("grownup");
    const copy = db().store.get(`families/${familyId}/members/grownup`)!;
    expect(copy.role).toBe("creator");
    expect(copy).not.toHaveProperty("isTeen");
  });
});
