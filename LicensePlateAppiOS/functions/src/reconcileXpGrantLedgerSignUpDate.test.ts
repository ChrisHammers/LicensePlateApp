/**
 * SRS L109: `reconcileXpGrantLedger` (called at every online app start) is the make-up path
 * for the sign-up date at users/{uid}.signedUpAt. It stamps after the unconsented-child
 * refusal and before any XP work; the XP work, its audit row and its reply are unchanged, and
 * a failing stamp never fails the call.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const SERVER_NOW = 1_800_000_000_000;

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => 1_800_000_000_000,
    delete: () => "__delete__",
    increment: (n: number) => ({ __increment__: n }),
    arrayUnion: (...values: unknown[]) => ({ __arrayUnion__: values }),
  };
  firestore.FieldPath = { documentId: () => "__name__" };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  const auth: any = () => ({ deleteUser: async () => undefined });
  const messaging: any = () => ({ send: async () => "sent" });
  return { default: { firestore, auth, messaging }, firestore, auth, messaging };
});

import { FakeFirestore } from "./testSupport/fakeFirestore";
import { reconcileXpGrantLedger } from "./reconcileXpGrantLedger";
import { SIGN_UP_DATE_FIELD } from "./signUpDate";

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

const UID = "adult-1";
const USER_PATH = `users/${UID}`;
const EARLIER = SERVER_NOW - 30 * 24 * 60 * 60 * 1000;

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

/** The sign-up date on the user record, or undefined when the field is absent. */
function signedUpAt(): unknown {
  return db().store.get(USER_PATH)?.[SIGN_UP_DATE_FIELD];
}

function hasSignUpDate(): boolean {
  return SIGN_UP_DATE_FIELD in (db().store.get(USER_PATH) ?? {});
}

function reconcile(provider: string, uid = UID): Promise<unknown> {
  return (reconcileXpGrantLedger as unknown as Runnable).run(
    {},
    { auth: { uid, token: { firebase: { sign_in_provider: provider } } } }
  );
}

function reconcileAuditRows(): Record<string, unknown>[] {
  return db()
    .docPathsMatching(
      (path, data) =>
        path.startsWith("audit_logs/") && data.eventType === "xp_grant_ledger_reconciled"
    )
    .map((path) => db().store.get(path)!);
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  vi.restoreAllMocks();
});

describe("reconcileXpGrantLedger: the sign-up date make-up (SRS L109)", () => {
  it("password token: the date is set and the reply equals the reply with the date already present", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });

    const first = await reconcile("password");
    expect(signedUpAt()).toBe(SERVER_NOW);

    const second = await reconcile("password");
    expect(second).toEqual(first);
    expect(Object.keys(second as object).sort()).toEqual(
      [
        "backfilledAchievementGrants",
        "grantCount",
        "legacyAmount",
        "ok",
        "totalXp",
        "totalXpMatchesGrants",
        "verifiedTotalXp",
      ].sort()
    );
    expect(reconcileAuditRows()).toHaveLength(2);
  });

  it("a second call leaves an earlier value", async () => {
    db().seed(USER_PATH, { userName: "Road Hog", [SIGN_UP_DATE_FIELD]: EARLIER });

    await reconcile("password");
    await reconcile("password");

    expect(signedUpAt()).toBe(EARLIER);
  });

  it("anonymous token: no date, reply ok", async () => {
    db().seed(USER_PATH, { userName: "Guest" });

    await expect(reconcile("anonymous")).resolves.toMatchObject({ ok: true });

    expect(hasSignUpDate()).toBe(false);
  });

  it("unconsented child: the refusal is thrown and no date", async () => {
    db().seed(USER_PATH, { userName: "Kiddo", isChildAccount: true });
    const transaction = vi.spyOn(db(), "runTransaction");

    await expect(reconcile("password")).rejects.toMatchObject({
      code: "failed-precondition",
      details: { reason: "unconsented_child" },
    });

    expect(hasSignUpDate()).toBe(false);
    expect(db().writeCount).toBe(0);
    expect(transaction).not.toHaveBeenCalled();
  });

  it("the stamp finishes before any XP work starts", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });
    const collection = db().collection.bind(db());
    let recordAtXpStart: boolean | undefined;
    vi.spyOn(db(), "collection").mockImplementation(((name: string) => {
      if (name === "user_progression" && recordAtXpStart === undefined) {
        recordAtXpStart = hasSignUpDate();
      }
      return collection(name);
    }) as any);

    await reconcile("password");

    expect(recordAtXpStart).toBe(true);
  });

  it("the stamp's commit fails: the reconcile still resolves", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });
    db().failNextCommit();
    const logged = vi.spyOn(console, "error").mockImplementation(() => undefined);

    await expect(reconcile("password")).resolves.toMatchObject({ ok: true });

    expect(hasSignUpDate()).toBe(false);
    expect(reconcileAuditRows()).toHaveLength(1);
    expect(logged).toHaveBeenCalledTimes(1);
  });

  it("child-marked account (consented) with a password token: no date", async () => {
    db().seed(USER_PATH, { userName: "Kiddo", isChildAccount: true, activeFamilyId: "fam-1" });

    await expect(reconcile("password")).resolves.toMatchObject({ ok: true });

    expect(hasSignUpDate()).toBe(false);
  });
});
