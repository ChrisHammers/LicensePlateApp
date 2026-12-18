/**
 * SRS L109: `ensureFounderEntitlementIfEligible` sets the sign-up date
 * (users/{uid}.signedUpAt) for a session with a sign-in method, before the Founder
 * decision and whatever the programme's state, and its own Founder reply, write and audit
 * row are exactly as before. A failing stamp never fails the call.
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
import { ensureFounderEntitlementIfEligible } from "./founderEntitlement";
import { SIGN_UP_DATE_FIELD } from "./signUpDate";

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

const UID = "adult-1";
const USER_PATH = `users/${UID}`;
const CONFIG_PATH = "app_config/founder_program";
const EARLIER = SERVER_NOW - 30 * 24 * 60 * 60 * 1000;

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

function callFounder(provider: string | undefined, uid = UID): Promise<unknown> {
  const firebase = provider === undefined ? {} : { sign_in_provider: provider };
  return (ensureFounderEntitlementIfEligible as unknown as Runnable).run(
    {},
    { auth: { uid, token: { firebase } } }
  );
}

/** The sign-up date on the user record, or undefined when the field is absent. */
function signedUpAt(): unknown {
  return db().store.get(USER_PATH)?.[SIGN_UP_DATE_FIELD];
}

function hasSignUpDate(): boolean {
  return SIGN_UP_DATE_FIELD in (db().store.get(USER_PATH) ?? {});
}

function auditRows(): Record<string, unknown>[] {
  return db()
    .docPathsMatching((path) => path.startsWith("audit_logs/"))
    .map((path) => db().store.get(path)!);
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  vi.restoreAllMocks();
});

describe("ensureFounderEntitlementIfEligible: the sign-up date (SRS L109)", () => {
  it("(1) password token, programme running: reply granted AND the date is set", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });

    await expect(callFounder("password")).resolves.toEqual({
      outcome: "granted",
      reason: "granted",
    });

    expect(signedUpAt()).toBe(SERVER_NOW);
    expect(db().store.get(USER_PATH)).toMatchObject({
      entitlementTags: { __arrayUnion__: ["founder"] },
    });
    const rows = auditRows();
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({
      eventType: "founder_entitlement_granted",
      actorId: UID,
      subjectId: UID,
    });
  });

  it("(2) programme disabled: reply skipped/program_disabled AND the date is set", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });
    db().seed(CONFIG_PATH, { enabled: false });

    await expect(callFounder("password")).resolves.toEqual({
      outcome: "skipped",
      reason: "program_disabled",
    });

    expect(signedUpAt()).toBe(SERVER_NOW);
    expect(auditRows()).toHaveLength(0);
  });

  it("(3) programme ended: reply skipped/program_ended AND the date is set", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });
    db().seed(CONFIG_PATH, { enabled: true, endsAt: "2020-01-01T00:00:00Z" });

    await expect(callFounder("password")).resolves.toEqual({
      outcome: "skipped",
      reason: "program_ended",
    });

    expect(signedUpAt()).toBe(SERVER_NOW);
    expect(auditRows()).toHaveLength(0);
  });

  it("(4) already granted: reply alreadyGranted AND the date is set", async () => {
    db().seed(USER_PATH, { userName: "Road Hog", entitlementTags: ["founder"] });

    await expect(callFounder("password")).resolves.toEqual({
      outcome: "alreadyGranted",
      reason: "already_granted",
    });

    expect(signedUpAt()).toBe(SERVER_NOW);
    expect(db().store.get(USER_PATH)).toEqual({
      userName: "Road Hog",
      entitlementTags: ["founder"],
      [SIGN_UP_DATE_FIELD]: SERVER_NOW,
    });
  });

  it("(5) a second call leaves an EARLIER value unchanged", async () => {
    db().seed(USER_PATH, {
      userName: "Road Hog",
      entitlementTags: ["founder"],
      [SIGN_UP_DATE_FIELD]: EARLIER,
    });

    await callFounder("password");
    await callFounder("password");

    expect(signedUpAt()).toBe(EARLIER);
  });

  it.each(["anonymous", "custom"])(
    "(6) %s token: ineligible/anonymous, no date, no write at all",
    async (provider) => {
      db().seed(USER_PATH, { userName: "Guest" });

      await expect(callFounder(provider)).resolves.toEqual({
        outcome: "ineligible",
        reason: "anonymous",
      });

      expect(hasSignUpDate()).toBe(false);
      expect(db().writeCount).toBe(0);
    }
  );

  it.each(["apple.com", "google.com"])("(7) %s token: the date is set", async (provider) => {
    db().seed(USER_PATH, { userName: "Road Hog" });

    await callFounder(provider);

    expect(signedUpAt()).toBe(SERVER_NOW);
  });

  it("(8) a token with no sign_in_provider claim: no date, Founder reply as today", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });

    await expect(callFounder(undefined)).resolves.toEqual({
      outcome: "granted",
      reason: "granted",
    });

    expect(hasSignUpDate()).toBe(false);
  });

  it("(9) child-marked account with a password token: no date", async () => {
    db().seed(USER_PATH, { userName: "Kiddo", isChildAccount: true, activeFamilyId: "fam-1" });

    await callFounder("password");

    expect(hasSignUpDate()).toBe(false);
  });

  it("(10) the stamp's commit fails: the call still resolves and Founder is granted", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });
    db().failNextCommit();
    const logged = vi.spyOn(console, "error").mockImplementation(() => undefined);

    await expect(callFounder("password")).resolves.toEqual({
      outcome: "granted",
      reason: "granted",
    });

    expect(hasSignUpDate()).toBe(false);
    expect(db().store.get(USER_PATH)).toMatchObject({
      entitlementTags: { __arrayUnion__: ["founder"] },
    });
    expect(auditRows()).toHaveLength(1);
    expect(logged).toHaveBeenCalledTimes(1);
  });

  it("(11) the reply has only outcome and reason", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });

    const reply = (await callFounder("password")) as Record<string, unknown>;

    expect(Object.keys(reply).sort()).toEqual(["outcome", "reason"]);
  });
});
