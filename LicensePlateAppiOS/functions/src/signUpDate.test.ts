/**
 * SRS L109: the server-set sign-up date at users/{uid}.signedUpAt (owner 2026-12-17: on the
 * main record).
 *
 * Pinned here: the helper sets the one field once with the server's time and changes nothing
 * else on the record, never rewrites it (whatever value it holds), never writes for a missing
 * user document, a child-marked account or an account whose deletion has started, and settles
 * two runs at once on one value. The callable entry point makes no read at all for a session
 * with no sign-in method, and swallows (and logs) a failure.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";
import type * as functions from "firebase-functions/v1";
import type * as admin from "firebase-admin";

// Stand-in for the time Firestore gives a server timestamp when it commits it (FakeFirestore
// JSON-clones every write, so raw millis stand for the Timestamp).
const SERVER_NOW = 1_800_000_000_000;

vi.mock("firebase-admin", async () => {
  const firestore: any = () => {
    throw new Error("signUpDate must use the db it is given");
  };
  firestore.FieldValue = {
    serverTimestamp: () => 1_800_000_000_000,
  };
  return { default: { firestore }, firestore };
});

import { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  SIGN_UP_DATE_FIELD,
  stampSignUpDateBestEffort,
  stampSignUpDateIfAbsent,
} from "./signUpDate";

const UID = "adult-1";
const USER_PATH = `users/${UID}`;
const EARLIER = SERVER_NOW - 30 * 24 * 60 * 60 * 1000;

let fake: FakeFirestore;

function asFirestore(db: FakeFirestore): admin.firestore.Firestore {
  return db as unknown as admin.firestore.Firestore;
}

function contextWith(provider: unknown, uid = UID): functions.https.CallableContext {
  const firebase = provider === undefined ? {} : { sign_in_provider: provider };
  return { auth: { uid, token: { firebase } } } as unknown as functions.https.CallableContext;
}

function userRecord(): Record<string, unknown> | undefined {
  return fake.store.get(USER_PATH);
}

beforeEach(() => {
  fake = new FakeFirestore();
  vi.restoreAllMocks();
});

describe("stampSignUpDateIfAbsent", () => {
  it("(1) adds signedUpAt to an adult's record and changes nothing else on it", async () => {
    const userDoc = { userName: "Road Hog", isChildAccount: false, createdAt: 123, lastUpdated: 456 };
    fake.seed(USER_PATH, userDoc);

    await expect(stampSignUpDateIfAbsent(asFirestore(fake), UID)).resolves.toBe("stamped");

    expect(userRecord()).toEqual({ ...userDoc, [SIGN_UP_DATE_FIELD]: SERVER_NOW });
    expect(fake.store.size).toBe(1);
    expect(fake.writeCount).toBe(1);
  });

  it.each([
    ["a date", EARLIER],
    ["null", null],
    ["a non-date", "yesterday"],
  ])("(2) leaves a signedUpAt holding %s as it is", async (_label, existing) => {
    const userDoc = { userName: "Road Hog", [SIGN_UP_DATE_FIELD]: existing };
    fake.seed(USER_PATH, userDoc);

    await expect(stampSignUpDateIfAbsent(asFirestore(fake), UID)).resolves.toBe("already_dated");

    expect(userRecord()).toEqual(userDoc);
    expect(fake.writeCount).toBe(0);
  });

  it("(3) writes nothing when there is no users document (never creates one)", async () => {
    await expect(stampSignUpDateIfAbsent(asFirestore(fake), UID)).resolves.toBe(
      "no_user_document"
    );

    expect(fake.store.size).toBe(0);
    expect(fake.writeCount).toBe(0);
  });

  it("(4) writes nothing for a child-marked account", async () => {
    const userDoc = { userName: "Kiddo", isChildAccount: true, activeFamilyId: "fam-1" };
    fake.seed(USER_PATH, userDoc);

    await expect(stampSignUpDateIfAbsent(asFirestore(fake), UID)).resolves.toBe("child_account");

    expect(userRecord()).toEqual(userDoc);
    expect(fake.writeCount).toBe(0);
  });

  it.each([
    ["pendingDeletionRequestedBy", "self"],
    ["pendingDeletionRequestedAtMillis", SERVER_NOW - 1000],
  ])("(5) writes nothing once deletion has started (%s)", async (field, value) => {
    const userDoc = { userName: "Road Hog", [field]: value };
    fake.seed(USER_PATH, userDoc);

    await expect(stampSignUpDateIfAbsent(asFirestore(fake), UID)).resolves.toBe(
      "deletion_started"
    );

    expect(userRecord()).toEqual(userDoc);
    expect(fake.writeCount).toBe(0);
  });

  it("(6) two runs at once with two different values: exactly one write, one value", async () => {
    fake.seed(USER_PATH, { userName: "Road Hog" });

    const outcomes = await Promise.all([
      stampSignUpDateIfAbsent(asFirestore(fake), UID, 111),
      stampSignUpDateIfAbsent(asFirestore(fake), UID, 222),
    ]);

    expect([...outcomes].sort()).toEqual(["already_dated", "stamped"]);
    const winner = outcomes[0] === "stamped" ? 111 : 222;
    expect(userRecord()).toEqual({ userName: "Road Hog", [SIGN_UP_DATE_FIELD]: winner });
    expect(fake.writeCount).toBe(1);
  });

  it("(7) no private/signUp document is written", async () => {
    fake.seed(USER_PATH, { userName: "Road Hog" });

    await stampSignUpDateIfAbsent(asFirestore(fake), UID);

    expect(fake.store.has(`${USER_PATH}/private/signUp`)).toBe(false);
    expect([...fake.store.keys()]).toEqual([USER_PATH]);
  });
});

describe("stampSignUpDateBestEffort", () => {
  it("sets the date for a password session", async () => {
    fake.seed(USER_PATH, { userName: "Road Hog" });

    await stampSignUpDateBestEffort(asFirestore(fake), contextWith("password"), "test");

    expect(userRecord()).toEqual({ userName: "Road Hog", [SIGN_UP_DATE_FIELD]: SERVER_NOW });
  });

  it.each([
    ["anonymous", "anonymous"],
    ["custom", "custom"],
    ["a missing claim", undefined],
  ])("makes no read and no write for %s", async (_label, provider) => {
    fake.seed(USER_PATH, { userName: "Road Hog" });
    const collection = vi.spyOn(fake, "collection");
    const transaction = vi.spyOn(fake, "runTransaction");

    await expect(
      stampSignUpDateBestEffort(asFirestore(fake), contextWith(provider), "test")
    ).resolves.toBeUndefined();

    expect(collection).not.toHaveBeenCalled();
    expect(transaction).not.toHaveBeenCalled();
    expect(userRecord()).toEqual({ userName: "Road Hog" });
    expect(fake.writeCount).toBe(0);
  });

  it("makes no read with no auth", async () => {
    const transaction = vi.spyOn(fake, "runTransaction");

    await expect(
      stampSignUpDateBestEffort(
        asFirestore(fake),
        {} as functions.https.CallableContext,
        "test"
      )
    ).resolves.toBeUndefined();

    expect(transaction).not.toHaveBeenCalled();
  });

  it("swallows and logs a failing commit", async () => {
    fake.seed(USER_PATH, { userName: "Road Hog" });
    fake.failNextCommit();
    const logged = vi.spyOn(console, "error").mockImplementation(() => undefined);

    await expect(
      stampSignUpDateBestEffort(asFirestore(fake), contextWith("password"), "someCallable")
    ).resolves.toBeUndefined();

    expect(userRecord()).toEqual({ userName: "Road Hog" });
    expect(logged).toHaveBeenCalledTimes(1);
    expect(String(logged.mock.calls[0][0])).toContain("someCallable");
    expect(String(logged.mock.calls[0][0])).toContain(UID);
  });
});
