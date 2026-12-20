/**
 * Server-set sign-in date at profile set-up (owner, 2026-12-02: "lets do the server side fix,
 * so in production we never have this situation with no date").
 *
 * The first sweep of `purgeInactiveAccounts` (FR-77 / NP-3 row 11) skips any `users/{uid}`
 * with no `lastDateLoggedIn` — absent evidence is never deleted on. Until now only the app wrote that
 * field, as a separate write after the profile, and on dev that write sometimes never landed,
 * leaving accounts the 36-month rule could never reach. `ensureUserProgressionDocument` — which
 * the app calls right after it saves a profile — now stamps the date server-side when, and only
 * when, the user document exists and has none.
 *
 * What is pinned here:
 *  - it stamps a document that exists without a date;
 *  - it never changes an existing date, nor any other field;
 *  - it never CREATES a users document (update, never set / merge);
 *  - the unconsented-child refusal still runs first, and nothing at all is written then;
 *  - a failure of the stamp does not fail the bootstrap;
 *  - the stamped value is read as a date by the inactivity job's own reader.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

// Stand-in for the time Firestore gives a server timestamp when it commits it. FakeFirestore
// JSON-clones every write, so — exactly as in `inactiveAccountRetention.test.ts` — a stored
// Timestamp is represented by raw millis, the form `lastAuthenticatedActivityMillis` reads in
// this harness.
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
import { ensureUserProgressionDocument } from "./progressionBootstrap";
import {
  LAST_AUTHENTICATED_ACTIVITY_FIELD,
  lastAuthenticatedActivityMillis,
} from "./inactiveAccountRetention";

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

function bootstrap(uid: string): Promise<unknown> {
  return (ensureUserProgressionDocument as unknown as Runnable).run(
    {},
    { auth: { uid, token: { firebase: { sign_in_provider: "password" } } } }
  );
}

const UID = "user-1";
const USER_PATH = `users/${UID}`;
const EARLIER = SERVER_NOW - 400 * 24 * 60 * 60 * 1000;

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  vi.restoreAllMocks();
});

describe("ensureUserProgressionDocument: server-set sign-in date", () => {
  it("stamps lastDateLoggedIn when the user document exists without one", async () => {
    db().seed(USER_PATH, { userName: "Road Hog", isChildAccount: false });

    await expect(bootstrap(UID)).resolves.toEqual({ ok: true });

    const user = db().store.get(USER_PATH)!;
    expect(user[LAST_AUTHENTICATED_ACTIVITY_FIELD]).toBe(SERVER_NOW);
    // Nothing else on the document moved.
    expect(user).toEqual({
      userName: "Road Hog",
      isChildAccount: false,
      [LAST_AUTHENTICATED_ACTIVITY_FIELD]: SERVER_NOW,
    });
  });

  it("stamps a value the inactivity job's own reader reads as a date", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });

    await bootstrap(UID);

    expect(lastAuthenticatedActivityMillis(db().store.get(USER_PATH))).toBe(SERVER_NOW);
  });

  it("stamps when the stored value is one the inactivity job does not read as a date", async () => {
    // The two must agree on what "no date" means: an explicit null is skipped by the job
    // as absent evidence, so it is stamped here.
    db().seed(USER_PATH, { userName: "Road Hog", [LAST_AUTHENTICATED_ACTIVITY_FIELD]: null });

    await bootstrap(UID);

    expect(lastAuthenticatedActivityMillis(db().store.get(USER_PATH))).toBe(SERVER_NOW);
  });

  it("leaves an existing date untouched", async () => {
    db().seed(USER_PATH, {
      userName: "Road Hog",
      [LAST_AUTHENTICATED_ACTIVITY_FIELD]: EARLIER,
    });

    await bootstrap(UID);

    expect(db().store.get(USER_PATH)).toEqual({
      userName: "Road Hog",
      [LAST_AUTHENTICATED_ACTIVITY_FIELD]: EARLIER,
    });
  });

  it("creates no users document when there is none", async () => {
    await expect(bootstrap(UID)).resolves.toEqual({ ok: true });

    expect(db().store.has(USER_PATH)).toBe(false);
    // The progression bootstrap itself still ran.
    expect(db().store.has(`user_progression/${UID}`)).toBe(true);
  });

  it("still refuses an unconsented child first, and writes nothing", async () => {
    db().seed(USER_PATH, { userName: "Kiddo", isChildAccount: true });

    await expect(bootstrap(UID)).rejects.toMatchObject({ code: "failed-precondition" });

    expect(db().store.get(USER_PATH)).toEqual({ userName: "Kiddo", isChildAccount: true });
    expect(db().store.has(`user_progression/${UID}`)).toBe(false);
    expect(db().writeCount).toBe(0);
  });

  it("does not fail the bootstrap when the stamp step fails", async () => {
    db().seed(USER_PATH, { userName: "Road Hog" });
    const original = FakeFirestore.prototype.runTransaction;
    let calls = 0;
    vi.spyOn(db(), "runTransaction").mockImplementation(async function (
      this: FakeFirestore,
      fn: any
    ) {
      calls += 1;
      if (calls === 2) throw new Error("simulated contention");
      return original.call(db(), fn);
    } as any);
    vi.spyOn(console, "error").mockImplementation(() => undefined);

    await expect(bootstrap(UID)).resolves.toEqual({ ok: true });

    expect(calls).toBe(2);
    expect(db().store.has(`user_progression/${UID}`)).toBe(true);
    expect(db().store.get(USER_PATH)).toEqual({ userName: "Road Hog" });
  });
});
