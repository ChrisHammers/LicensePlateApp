/**
 * Owner, 2026-12-03 (decisions A): when an account is deleted, every `device_transfer_codes`
 * row that names it — as the child, as the parent who made it, or as the account that used
 * it — is deleted in the same deletion. Codes of living accounts keep the 30-day schedule.
 *
 * The driver is db-parameterized, so the FakeFirestore passes straight in.
 */

import { describe, it, expect, beforeEach } from "vitest";
import type * as admin from "firebase-admin";
import { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  DEVICE_TRANSFER_CODE_COLLECTION,
  DEVICE_TRANSFER_CODE_UID_FIELDS,
} from "./deviceTransferCore";
import {
  deleteDeviceTransferCodesForDeletedUser,
  findDeviceTransferCodesNamingUser,
} from "./deviceTransferRetention";

function asFirestore(db: FakeFirestore): admin.firestore.Firestore {
  return db as unknown as admin.firestore.Firestore;
}

const GONE = "uid_gone";

let db: FakeFirestore;

function codePaths(): string[] {
  return db
    .docPathsMatching((path) => path.startsWith(`${DEVICE_TRANSFER_CODE_COLLECTION}/`))
    .sort();
}

beforeEach(() => {
  db = new FakeFirestore();
  // Named as the child.
  db.seed(`${DEVICE_TRANSFER_CODE_COLLECTION}/asChild`, {
    code: "AAA111",
    childUserId: GONE,
    familyId: "fam1",
    createdBy: "parent",
    isRevoked: false,
  });
  // Named as the parent who made it.
  db.seed(`${DEVICE_TRANSFER_CODE_COLLECTION}/asCreator`, {
    code: "BBB222",
    childUserId: "kid",
    familyId: "fam1",
    createdBy: GONE,
    isRevoked: false,
  });
  // Named as the account that used it.
  db.seed(`${DEVICE_TRANSFER_CODE_COLLECTION}/asRedeemer`, {
    code: "CCC333",
    childUserId: "kid",
    familyId: "fam1",
    createdBy: "parent",
    isRevoked: true,
    redeemedByUserId: GONE,
    redeemedAtMillis: 1,
  });
  // Named twice: a parent who made a code and used it on their own device.
  db.seed(`${DEVICE_TRANSFER_CODE_COLLECTION}/selfRedeem`, {
    code: "DDD444",
    childUserId: "kid",
    familyId: "fam1",
    createdBy: GONE,
    isRevoked: true,
    redeemedByUserId: GONE,
    redeemedAtMillis: 2,
  });
  // A bystander row: names nobody being deleted.
  db.seed(`${DEVICE_TRANSFER_CODE_COLLECTION}/bystander`, {
    code: "EEE555",
    childUserId: "kid",
    familyId: "fam1",
    createdBy: "parent",
    isRevoked: true,
    redeemedByUserId: "newDevice",
    redeemedAtMillis: 3,
  });
});

describe("device transfer codes are deleted with the account (owner 2026-12-03)", () => {
  it("names the three account-id fields of a transfer-code row", () => {
    expect([...DEVICE_TRANSFER_CODE_UID_FIELDS]).toEqual([
      "childUserId",
      "createdBy",
      "redeemedByUserId",
    ]);
  });

  it("finds each row naming the account once, even when it names it in two fields", async () => {
    const rows = await findDeviceTransferCodesNamingUser(asFirestore(db), GONE);
    expect(rows.map((doc) => doc.ref.path).sort()).toEqual(
      ["asChild", "asCreator", "asRedeemer", "selfRedeem"]
        .map((id) => `${DEVICE_TRANSFER_CODE_COLLECTION}/${id}`)
        .sort()
    );
  });

  it("deletes every row naming the account in any field and leaves the bystander's", async () => {
    const result = await deleteDeviceTransferCodesForDeletedUser(asFirestore(db), GONE);
    expect(result).toEqual({ deleted: 4 });
    expect(codePaths()).toEqual([`${DEVICE_TRANSFER_CODE_COLLECTION}/bystander`]);
    // No surviving row carries the deleted uid anywhere.
    for (const path of codePaths()) {
      expect(JSON.stringify(db.store.get(path))).not.toContain(GONE);
    }
  });

  it("writes nothing on a second run", async () => {
    await deleteDeviceTransferCodesForDeletedUser(asFirestore(db), GONE);
    db.writeCount = 0;
    const result = await deleteDeviceTransferCodesForDeletedUser(asFirestore(db), GONE);
    expect(result).toEqual({ deleted: 0 });
    expect(db.writeCount).toBe(0);
    expect(codePaths()).toEqual([`${DEVICE_TRANSFER_CODE_COLLECTION}/bystander`]);
  });

  it("deletes in batches under the 500-operation cap", async () => {
    for (let i = 0; i < 600; i += 1) {
      db.seed(`${DEVICE_TRANSFER_CODE_COLLECTION}/bulk${i}`, {
        code: `B${i}`,
        childUserId: GONE,
        familyId: "fam1",
        createdBy: "parent",
        isRevoked: true,
      });
    }
    const result = await deleteDeviceTransferCodesForDeletedUser(asFirestore(db), GONE);
    expect(result).toEqual({ deleted: 604 });
    expect(codePaths()).toEqual([`${DEVICE_TRANSFER_CODE_COLLECTION}/bystander`]);
  });
});
