/**
 * FR-77 / NP-3 row 11, the second pass (`sweepUndatedInactiveAccounts`): the accounts the
 * first sweep cannot date (a profile with no `lastDateLoggedIn`, a sign-in record with no
 * profile), measured on the sign-in service's own clock with an injected list of sign-in
 * records. Same fakes as inactiveAccountRetention.test.ts.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";
import type * as adminTypes from "firebase-admin";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
    increment: (n: number) => ({ __increment__: n }),
  };
  firestore.FieldPath = { documentId: () => "__name__" };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  AuthUserRecordLike,
  INACTIVE_ACCOUNT_RETENTION_DAYS_DEFAULT,
  LAST_AUTHENTICATED_ACTIVITY_FIELD,
  sweepUndatedInactiveAccounts,
  undatedInactiveAccountRetentionDays,
} from "./inactiveAccountRetention";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

function asFirestore(fake: FakeFirestore): adminTypes.firestore.Firestore {
  return fake as unknown as adminTypes.firestore.Firestore;
}

const DAY = 24 * 60 * 60 * 1000;
const NOW = 1_800_000_000_000;
const CUTOFF = NOW - 1095 * DAY;
const STALE = CUTOFF - 30 * DAY;
const RECENT = CUTOFF + 30 * DAY;

const time = (millis: number) => new Date(millis).toUTCString();

/** A sign-in record; `refreshed` null = no last-refresh time. */
function record(
  uid: string,
  times: { created?: number | null; signedIn?: number | null; refreshed?: number | null } = {}
): AuthUserRecordLike {
  const { created = STALE, signedIn = created, refreshed = STALE } = times;
  return {
    uid,
    metadata: {
      creationTime: created === null ? null : time(created),
      lastSignInTime: signedIn === null ? null : time(signedIn),
      lastRefreshTime: refreshed === null ? null : time(refreshed),
    },
  };
}

let authDeleted: string[];
let authDeleteFails: Set<string>;
let pagesRequested: Array<string | undefined>;

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  authDeleted = [];
  authDeleteFails = new Set();
  pagesRequested = [];
});

/** Each inner array is one page; the token of page n is "page-n". */
function deps(pages: AuthUserRecordLike[][]) {
  return {
    deleteAuthUser: async (userId: string) => {
      if (authDeleteFails.has(userId)) throw new Error(`auth down for ${userId}`);
      authDeleted.push(userId);
    },
    accountDeletionDeps: {
      clearSearchIndexes: async () => undefined,
      deleteRevenueCatCustomer: async () => "deleted" as const,
    },
    listAuthUsers: async (pageToken?: string) => {
      pagesRequested.push(pageToken);
      const index = pageToken === undefined ? 0 : Number(pageToken.replace("page-", ""));
      const nextIndex = index + 1;
      return {
        users: pages[index] ?? [],
        pageToken: nextIndex < pages.length ? `page-${nextIndex}` : undefined,
      };
    },
  };
}

async function sweep(
  records: AuthUserRecordLike[] | AuthUserRecordLike[][],
  options: Partial<Parameters<typeof sweepUndatedInactiveAccounts>[1]> = {}
) {
  const pages = Array.isArray(records[0]) ? (records as AuthUserRecordLike[][]) : [records as AuthUserRecordLike[]];
  return sweepUndatedInactiveAccounts(
    asFirestore(db()),
    { cutoffMillis: CUTOFF, actorId: "system_retention", ...options },
    deps(pages)
  );
}

/** A record in use, so the listing carries a last-refresh time. */
const inUse = () => record("in-use", { refreshed: RECENT });

function auditRowsFor(uid: string): string[] {
  return db().docPathsMatching(
    (path, data) =>
      path.startsWith("audit_logs/") &&
      data.eventType === "AUDIT_ACCOUNT_DELETED" &&
      data.subjectId === uid &&
      data.actorId === "system_retention"
  );
}

describe("second pass: the delete cases", () => {
  it("a sign-in record with no users document, idle for the window: engine, Auth user last, one audit row", async () => {
    db().seed("user_progression/ghost", { totalXp: 5 });
    const order: string[] = [];
    const base = deps([[record("ghost"), inUse()]]);
    const result = await sweepUndatedInactiveAccounts(
      asFirestore(db()),
      { cutoffMillis: CUTOFF, actorId: "system_retention" },
      {
        ...base,
        accountDeletionDeps: {
          clearSearchIndexes: async () => {
            order.push("engine");
          },
          deleteRevenueCatCustomer: async () => "deleted" as const,
        },
        deleteAuthUser: async (uid) => {
          order.push(`auth:${uid}`);
          authDeleted.push(uid);
        },
      }
    );

    expect(result.deletedUids).toEqual(["ghost"]);
    expect(result.deleted).toBe(1);
    expect(order).toEqual(["engine", "auth:ghost"]);
    expect(db().store.has("user_progression/ghost")).toBe(false);
    expect(auditRowsFor("ghost").length).toBe(1);
  });

  it("a users document with no lastDateLoggedIn, idle: deleted", async () => {
    db().seed("users/undated", { userName: "u" });
    const result = await sweep([record("undated"), inUse()]);
    expect(result.deletedUids).toEqual(["undated"]);
    expect(db().store.has("users/undated")).toBe(false);
    expect(authDeleted).toEqual(["undated"]);
    expect(auditRowsFor("undated").length).toBe(1);
  });

  it("lastRefreshTime null with creation older than the window: deleted", async () => {
    const result = await sweep([record("old-guest", { refreshed: null }), inUse()]);
    expect(result.deletedUids).toEqual(["old-guest"]);
  });
});

describe("second pass: every skip fails safe toward retention", () => {
  it("a users document with a readable lastDateLoggedIn, even an old one: skipped as dated, untouched", async () => {
    db().seed("users/dated", { userName: "d", [LAST_AUTHENTICATED_ACTIVITY_FIELD]: STALE });
    const result = await sweep([record("dated"), inUse()]);
    expect(result.skipped.dated).toBe(1);
    expect(result.deleted).toBe(0);
    expect(db().store.has("users/dated")).toBe(true);
    expect(authDeleted).toEqual([]);
  });

  it("creation long ago but lastRefreshTime recent: kept, and no Firestore document is read", async () => {
    db().seed("users/player", { userName: "p" });
    const collectionSpy = vi.spyOn(db(), "collection");
    const result = await sweep([record("player", { refreshed: RECENT })]);
    expect(result.idle).toBe(0);
    expect(result.deleted).toBe(0);
    expect(collectionSpy).not.toHaveBeenCalled();
    collectionSpy.mockRestore();
    expect(db().store.has("users/player")).toBe(true);
  });

  it("an old creation with a recent sign-in and no refresh time: kept", async () => {
    const result = await sweep([
      record("back", { created: STALE, signedIn: RECENT, refreshed: null }),
      inUse(),
    ]);
    expect(result.idle).toBe(0);
    expect(result.deleted).toBe(0);
  });

  it("a recent creation with an old sign-in time and no refresh time: kept", async () => {
    const result = await sweep([
      record("odd", { created: RECENT, signedIn: STALE, refreshed: null }),
      inUse(),
    ]);
    expect(result.idle).toBe(0);
    expect(result.deleted).toBe(0);
  });

  it("an empty listing: nothing to do, and the safety net stays quiet", async () => {
    const result = await sweep([]);
    expect(result.listed).toBe(0);
    expect(result.refreshTimeUnavailable).toBe(false);
    expect(result.deleted).toBe(0);
  });

  it("a cutoff that is not a time is refused before anything is listed", async () => {
    await expect(sweep([record("ghost"), inUse()], { cutoffMillis: Number.NaN })).rejects.toThrow(
      "not a finite time"
    );
    expect(pagesRequested).toEqual([]);
    expect(authDeleted).toEqual([]);
  });

  it("last active exactly at the cutoff: kept", async () => {
    const result = await sweep([record("edge", { refreshed: CUTOFF }), inUse()]);
    expect(result.idle).toBe(0);
    expect(result.deleted).toBe(0);
  });

  it("lastRefreshTime null with creation inside the window: kept", async () => {
    const result = await sweep([record("new-guest", { created: RECENT, refreshed: null }), inUse()]);
    expect(result.idle).toBe(0);
    expect(result.deleted).toBe(0);
  });

  it("no parseable time at all: counted, never deleted", async () => {
    const result = await sweep([
      record("timeless", { created: null, signedIn: null, refreshed: null }),
      {
        uid: "garbled",
        metadata: { creationTime: "not a date", lastSignInTime: "", lastRefreshTime: "?" },
      },
      inUse(),
    ]);
    expect(result.skipped.noAuthDate).toBe(2);
    expect(result.deleted).toBe(0);
    expect(authDeleted).toEqual([]);
  });

  it("the safety net: idle records and not one has a refresh time: nothing deleted, flag set", async () => {
    db().seed("users/a", { userName: "a" });
    const result = await sweep([
      record("a", { refreshed: null }),
      record("b", { refreshed: null }),
      record("c", { refreshed: null }),
    ]);
    expect(result.refreshTimeUnavailable).toBe(true);
    expect(result.idle).toBe(3);
    expect(result.deleted).toBe(0);
    expect(authDeleted).toEqual([]);
    expect(db().store.has("users/a")).toBe(true);
  });

  it("a parent-directed deletion mark: skipped", async () => {
    db().seed("users/kid", { pendingDeletionRequestedBy: "parent-1", pendingDeletionRequestedAtMillis: 1 });
    const result = await sweep([record("kid"), inUse()]);
    expect(result.skipped.pendingDeletion).toBe(1);
    expect(db().store.has("users/kid")).toBe(true);
  });

  it("the account's own mark (a guest deletion that stopped, no date): deleted", async () => {
    db().seed("users/guest", { pendingDeletionRequestedBy: "guest", pendingDeletionRequestedAtMillis: 1 });
    const result = await sweep([record("guest"), inUse()]);
    expect(result.skipped.pendingDeletion).toBe(0);
    expect(result.deletedUids).toEqual(["guest"]);
  });

  it("a live join request: skipped", async () => {
    db().seed("users/kid-waiting", { isChildAccount: true });
    db().seed("families/fam-1/pending/req-1", { userId: "kid-waiting", status: "awaiting_guardian" });
    const result = await sweep([record("kid-waiting"), inUse()]);
    expect(result.skipped.liveJoinRequest).toBe(1);
    expect(db().store.has("users/kid-waiting")).toBe(true);
  });

  it("a parent's mark is read before the join request: an account with both counts as pending deletion", async () => {
    db().seed("users/both", { pendingDeletionRequestedBy: "parent-1", pendingDeletionRequestedAtMillis: 1 });
    db().seed("families/fam-1/pending/req-2", { userId: "both", status: "pending" });
    const result = await sweep([record("both"), inUse()]);
    expect(result.skipped.pendingDeletion).toBe(1);
    expect(result.skipped.liveJoinRequest).toBe(0);
  });

  it("an error from the live-join-request query: skipped", async () => {
    db().seed("users/kid", { isChildAccount: true });
    const groupSpy = vi.spyOn(db(), "collectionGroup").mockImplementation(() => {
      throw new Error("index not built");
    });
    const errorSpy = vi.spyOn(console, "error").mockImplementation(() => undefined);
    const result = await sweep([record("kid"), inUse()]);
    groupSpy.mockRestore();
    errorSpy.mockRestore();
    expect(result.skipped.liveJoinRequest).toBe(1);
    expect(db().store.has("users/kid")).toBe(true);
  });

  it("a child without consent: kept while the sign-in clock is fresh, deleted when idle with no live request", async () => {
    db().seed("users/kid", { isChildAccount: true, childDeclaredAt: STALE });
    const fresh = await sweep([record("kid", { refreshed: RECENT })]);
    expect(fresh.deleted).toBe(0);
    expect(db().store.has("users/kid")).toBe(true);

    const idle = await sweep([record("kid"), inUse()]);
    expect(idle.deletedUids).toEqual(["kid"]);
    expect(db().store.has("users/kid")).toBe(false);
  });
});

describe("second pass: failures and caps", () => {
  it("one failing account does not stop the next, is not counted as deleted, and does not use the cap", async () => {
    authDeleteFails.add("bad");
    const errorSpy = vi.spyOn(console, "error").mockImplementation(() => undefined);
    const result = await sweep([record("bad"), record("good"), inUse()], { maxDeletes: 1 });
    errorSpy.mockRestore();
    expect(result.failedUids).toEqual(["bad"]);
    expect(result.deletedUids).toEqual(["good"]);
    expect(result.deleted).toBe(1);
    expect(result.truncated).toBe(false);
  });

  it("stops after 25 failures in one run", async () => {
    const records = Array.from({ length: 30 }, (_, i) => record(`bad-${i}`));
    records.forEach((r) => authDeleteFails.add(r.uid));
    const errorSpy = vi.spyOn(console, "error").mockImplementation(() => undefined);
    const result = await sweep([...records, inUse()]);
    errorSpy.mockRestore();
    expect(result.failedUids.length).toBe(25);
    expect(result.deleted).toBe(0);
    expect(result.truncated).toBe(true);
  });

  it("keeps at most the idle cap and reports truncation", async () => {
    const result = await sweep([record("a"), record("b"), record("c"), inUse()], { maxIdle: 2 });
    expect(result.idle).toBe(2);
    expect(result.truncated).toBe(true);
    expect(result.deletedUids).toEqual(["a", "b"]);
  });

  it("stops at the delete cap and reports truncation", async () => {
    const result = await sweep([record("a"), record("b"), record("c"), inUse()], { maxDeletes: 2 });
    expect(result.deletedUids).toEqual(["a", "b"]);
    expect(result.truncated).toBe(true);
  });

  it("follows the page token over three pages and stops when none is returned", async () => {
    const result = await sweep([[record("p1"), inUse()], [record("p2")], [record("p3")]]);
    expect(pagesRequested).toEqual([undefined, "page-1", "page-2"]);
    expect(result.listed).toBe(4);
    expect(result.deletedUids).toEqual(["p1", "p2", "p3"]);
    expect(result.truncated).toBe(false);
  });

  it("the page cap sets truncated", async () => {
    const result = await sweep([[record("p1"), inUse()], [record("p2")], [record("p3")]], {
      maxPages: 2,
    });
    expect(pagesRequested).toEqual([undefined, "page-1"]);
    expect(result.truncated).toBe(true);
    expect(result.deletedUids).toEqual(["p1", "p2"]);
  });
});

describe("second pass: the window", () => {
  it("is never shorter than 36 months", () => {
    expect(INACTIVE_ACCOUNT_RETENTION_DAYS_DEFAULT).toBe(1095);
    expect(undatedInactiveAccountRetentionDays(0)).toBe(1095);
    expect(undatedInactiveAccountRetentionDays(30)).toBe(1095);
    expect(undatedInactiveAccountRetentionDays(1500)).toBe(1500);
    expect(undatedInactiveAccountRetentionDays(Number.NaN)).toBe(1095);
  });
});
