/**
 * `expireInvitesAndCodes` (2026-12-02): every query it runs has its index declared, and one
 * failing pass no longer silences the others.
 *
 * On dev the device-transfer-code pass failed every run with FAILED_PRECONDITION (no composite
 * index for `isRevoked == false` + `expiresAt <`), and because the passes ran in a straight
 * line the join-request sweep after it never ran: requests older than 7 days kept the child's
 * nickname and avatar. Pinned here:
 *  - `firestore.indexes.json` declares the composite index every pass needs;
 *  - a failing pass is reported, and every other pass still runs — the join-request sweep
 *    included.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  return { default: { firestore }, firestore };
});

import type * as adminTypes from "firebase-admin";
import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { expiryFlipSpecs, expiryPasses, runExpiryPasses } from "./expirationCore";
import { DEVICE_TRANSFER_CODE_COLLECTION } from "./deviceTransferCore";

const DAY = 24 * 60 * 60 * 1000;
const NOW = 1_800_000_000_000;
const EXPIRED = NOW - 60 * 1000;

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

function asFirestore(fake: FakeFirestore): adminTypes.firestore.Firestore {
  return fake as unknown as adminTypes.firestore.Firestore;
}

interface IndexField {
  fieldPath: string;
  order?: string;
}
interface CompositeIndex {
  collectionGroup: string;
  queryScope: string;
  fields: IndexField[];
}

function declaredIndexes(): CompositeIndex[] {
  const path = join(__dirname, "..", "..", "firestore.indexes.json");
  return (JSON.parse(readFileSync(path, "utf8")) as { indexes: CompositeIndex[] }).indexes;
}

function hasIndex(
  collectionGroup: string,
  queryScope: "COLLECTION" | "COLLECTION_GROUP",
  fields: string[]
): boolean {
  return declaredIndexes().some(
    (index) =>
      index.collectionGroup === collectionGroup &&
      index.queryScope === queryScope &&
      index.fields.length === fields.length &&
      index.fields.every(
        (field, i) => field.fieldPath === fields[i] && field.order === "ASCENDING"
      )
  );
}

function seedOneOfEach(): void {
  db().seed("invites/lapsed", { status: "pending", expiresAt: EXPIRED });
  db().seed("trip_invites/lapsed", { status: "pending", expiresAt: EXPIRED });
  db().seed("share_codes/lapsed", { isRevoked: false, expiresAt: EXPIRED });
  db().seed(`${DEVICE_TRANSFER_CODE_COLLECTION}/lapsed`, {
    isRevoked: false,
    expiresAt: EXPIRED,
  });
  db().seed("families/fam-1/pending/req-1", {
    status: "pending",
    userId: "kid-1",
    userName: "Kiddo",
    createdAt: NOW - 8 * DAY,
  });
}

/** Make every query on one collection fail the way a missing index does in production. */
function failQueriesOn(collectionId: string): void {
  const fake = db();
  const original = fake.collection.bind(fake);
  vi.spyOn(fake, "collection").mockImplementation(((id: string) => {
    if (id !== collectionId) return original(id);
    const failing: any = {
      where: () => failing,
      orderBy: () => failing,
      limit: () => failing,
      get: async () => {
        throw Object.assign(new Error("9 FAILED_PRECONDITION: The query requires an index."), {
          code: 9,
        });
      },
    };
    return failing;
  }) as any);
}

beforeEach(() => {
  db().store.clear();
  vi.restoreAllMocks();
});

describe("expireInvitesAndCodes: every query has its composite index declared", () => {
  for (const spec of expiryFlipSpecs(NOW)) {
    it(`${spec.name}: (${spec.options.match.field}, ${spec.options.timestampField})`, () => {
      expect(
        hasIndex(spec.options.collection, "COLLECTION", [
          spec.options.match.field,
          spec.options.timestampField,
        ])
      ).toBe(true);
    });
  }

  it("unanswered join requests: pending collection group (status, createdAt)", () => {
    expect(hasIndex("pending", "COLLECTION_GROUP", ["status", "createdAt"])).toBe(true);
  });
});

describe("expireInvitesAndCodes: one failing pass does not stop the others", () => {
  it("runs every pass when none fails", async () => {
    seedOneOfEach();

    const result = await runExpiryPasses(
      expiryPasses(asFirestore(db()), { cutoff: NOW, nowMillis: NOW })
    );

    expect(result.failures).toEqual([]);
    expect(result.reports.map((r) => [r.name, r.changed])).toEqual([
      ["invites", 1],
      ["trip_invites", 1],
      ["share_codes", 1],
      [DEVICE_TRANSFER_CODE_COLLECTION, 1],
      ["unanswered_join_requests", 1],
    ]);
  });

  it("still sweeps join requests when the device-transfer-code query fails", async () => {
    seedOneOfEach();
    failQueriesOn(DEVICE_TRANSFER_CODE_COLLECTION);

    const result = await runExpiryPasses(
      expiryPasses(asFirestore(db()), { cutoff: NOW, nowMillis: NOW })
    );

    expect(result.failures.map((f) => f.name)).toEqual([DEVICE_TRANSFER_CODE_COLLECTION]);
    expect(String(result.failures[0].error)).toContain("FAILED_PRECONDITION");

    // The passes before and after the failing one all ran.
    expect(db().store.get("invites/lapsed")!.status).toBe("expired");
    expect(db().store.get("trip_invites/lapsed")!.status).toBe("expired");
    expect(db().store.get("share_codes/lapsed")!.isRevoked).toBe(true);
    const row = db().store.get("families/fam-1/pending/req-1")!;
    expect(row.status).toBe("expired");
    expect(row.userName).toBe("__delete__");
  });

  it("reports every failing pass, not only the first", async () => {
    seedOneOfEach();
    failQueriesOn("invites");

    const result = await runExpiryPasses([
      ...expiryPasses(asFirestore(db()), { cutoff: NOW, nowMillis: NOW }),
      {
        name: "always_fails",
        run: async () => {
          throw new Error("boom");
        },
      },
    ]);

    expect(result.failures.map((f) => f.name)).toEqual(["invites", "always_fails"]);
    expect(db().store.get("families/fam-1/pending/req-1")!.status).toBe("expired");
  });
});
