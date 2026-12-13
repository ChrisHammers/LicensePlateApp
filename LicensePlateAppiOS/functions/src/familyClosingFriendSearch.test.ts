/**
 * L27 (b) with P1 (pc03): no write the family-closing order or the nightly finisher makes to
 * `users/{uid}` brings back a deleted adult's friend-search rows.
 *
 * Every write to `users/{uid}` runs `onUserProfileSearchIndexSync`, and Firestore does not
 * promise when (a late run was seen live on 2026-08-29). So each test records every write
 * the code under test makes to `users/{uid}`, lets the deletion finish (rows cleared,
 * `users/{uid}` deleted), and only THEN replays the REAL trigger once per recorded write,
 * with that write's own before and after, every run for an update arriving after the run
 * for the delete: the latest any run can arrive. A deleted
 * adult must end with no `usernames` / `user_lookup_email` row naming it, and no re-created
 * `users/{uid}`. The aunt, who stays, is the positive control: her row is removed before
 * the replay and the same replay writes it again, so a replay that wrote nothing at all
 * cannot pass these tests.
 *
 * The writes to `users/{uid}` covered here:
 *  - deleteAccount's "deletion started" mark (the account's own uid);
 *  - the close write's leave update for every member (creator included while marked, M6);
 *  - each child's exit write (children: the trigger only deletes for them, FR-11);
 *  - the nightly job's alert stamp `pendingDeletionAlertSentAtMillis` (only on a marked doc);
 *  - the 36-month sweep's deletion of an unmarked adult creator: no write to the creator's
 *    users/{uid} before its delete (the pc03 fix; before it this test re-created the row).
 */

import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore, FAKE_FIELD_DELETE } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => FAKE_FIELD_DELETE,
    arrayUnion: (...values: unknown[]) => ({ __arrayUnion__: values }),
    increment: (n: number) => ({ __increment__: n }),
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  const auth: any = () => ({ deleteUser: async () => undefined });
  const messaging: any = () => ({ send: async () => "sent" });
  return { default: { firestore, auth, messaging }, firestore, auth, messaging };
});

import { FakeDocumentRef, type FakeFirestore } from "./testSupport/fakeFirestore";
import { deleteAccount, executeAccountDeletionForUser } from "./accountDeletion";
import { finishInterruptedClosingsPass } from "./interruptedClosings";
import { onUserProfileSearchIndexSync } from "./userSearch";

type Data = Record<string, unknown>;

const db = (): FakeFirestore => holder.db as FakeFirestore;
const HOUR = 60 * 60 * 1000;
const DAY = 24 * HOUR;
const PARENT = "parentP";
const AUNT = "auntA";
const KID = "kid1";

interface UserWrite {
  userId: string;
  before: Data | null;
  after: Data | null;
}

let userWrites: UserWrite[];
let restoreSpies: Array<() => void>;

/** Records every applied write to a top-level `users/{uid}` document. */
function recordUserWrites(): void {
  const proto = FakeDocumentRef.prototype as unknown as Record<string, any>;
  restoreSpies = [];
  for (const name of ["applySet", "applyUpdate", "applyDelete"]) {
    const original = proto[name];
    proto[name] = function (this: FakeDocumentRef, ...args: unknown[]) {
      const match = /^users\/([^/]+)$/.exec(this.path);
      const before = match ? structuredClone(db().store.get(this.path) ?? null) : null;
      const out = original.apply(this, args);
      if (match) {
        userWrites.push({
          userId: match[1],
          before,
          after: structuredClone(db().store.get(this.path) ?? null),
        });
      }
      return out;
    };
    restoreSpies.push(() => {
      proto[name] = original;
    });
  }
}

function stopRecording(): void {
  for (const restore of restoreSpies) restore();
  restoreSpies = [];
}

/**
 * The worst order of trigger runs: after everything else, the runs for the deletes of
 * `users/{uid}` first, then one run per other recorded write (each arriving after the
 * delete's own run, the late run P1 is about). The aunt's row is removed first, so the
 * positive control only passes if the replay writes.
 */
async function replayTriggerRunsLate(): Promise<void> {
  stopRecording();
  db().store.delete("usernames/aunt");
  const snap = (data: Data | null) => ({ exists: data !== null, data: () => data ?? undefined });
  const deletesFirst = [
    ...userWrites.filter((write) => write.after === null),
    ...userWrites.filter((write) => write.after !== null),
  ];
  for (const write of deletesFirst) {
    await (onUserProfileSearchIndexSync as unknown as {
      run: (change: unknown, context: unknown) => Promise<void>;
    }).run(
      { before: snap(write.before), after: snap(write.after) },
      { params: { userId: write.userId } }
    );
  }
}

function searchRowsNaming(userId: string): string[] {
  return db().docPathsMatching(
    (path, data) =>
      (path.startsWith("usernames/") || path.startsWith("user_lookup_email/")) &&
      data.userId === userId
  );
}

function writesTo(userId: string): UserWrite[] {
  return userWrites.filter((write) => write.userId === userId);
}

function seedAdult(uid: string, userName: string, familyId: string, extra: Data = {}): void {
  const lower = userName.toLowerCase();
  const email = `${lower}@example.com`;
  db().seed(`users/${uid}`, {
    activeFamilyId: familyId,
    userName,
    userNameLower: lower,
    isRegistered: true,
    ...extra,
  });
  db().seed(`users/${uid}/private/contact`, { email, emailLower: email });
  db().seed(`usernames/${lower}`, { userId: uid });
  db().seed(`user_lookup_email/${email}`, { userId: uid });
}

/** PARENT created famA (active) with AUNT (captain) and one child. */
function seedFamily(closing?: Data, parentExtra: Data = {}): void {
  db().seed("families/famA", {
    name: "Testers",
    creatorId: PARENT,
    status: "active",
    ...(closing ? { closing } : {}),
  });
  db().seed(`families/famA/members/${PARENT}`, { role: "creator" });
  db().seed(`families/famA/members/${AUNT}`, { role: "captain" });
  db().seed(`families/famA/members/${KID}`, { role: "scout", isChild: true });
  seedAdult(PARENT, "Parent", "famA", parentExtra);
  seedAdult(AUNT, "Aunt", "famA");
  db().seed(`users/${KID}`, { activeFamilyId: "famA", userName: "Kiddo", isChildAccount: true });
  db().seed(`users/${KID}/private/guardianship`, {
    guardianUid: PARENT,
    familyId: "famA",
    grantedAtMillis: 1,
  });
}

function expectParentGoneAndUnfindable(): void {
  expect(db().store.has(`users/${PARENT}`)).toBe(false);
  expect(searchRowsNaming(PARENT)).toEqual([]);
}

function expectAuntStillFindable(): void {
  expect(db().store.get("usernames/aunt")).toMatchObject({ userId: AUNT });
}

beforeEach(() => {
  db().store.clear();
  userWrites = [];
  recordUserWrites();
});

afterEach(() => {
  stopRecording();
});

describe("P1 holds for every users/{uid} write of the closing order and the nightly finisher", () => {
  it("Delete Account by a creator: the mark and the close write reach the parent's doc only while it is marked; late runs bring back no row", async () => {
    seedFamily();
    const nowSeconds = Math.floor(Date.now() / 1000);

    await (deleteAccount as unknown as {
      run: (data: unknown, context: unknown) => Promise<unknown>;
    }).run(
      { clientMetadata: null },
      {
        auth: {
          uid: PARENT,
          token: { auth_time: nowSeconds, firebase: { sign_in_provider: "password" } },
        },
      }
    );

    const parentWrites = writesTo(PARENT);
    // The mark, the close write's leave update (M6), then the delete of users/{uid}.
    expect(parentWrites.length).toBeGreaterThanOrEqual(3);
    expect(parentWrites[0].after?.pendingDeletionRequestedBy).toBe(PARENT);
    expect(parentWrites.at(-1)?.after).toBeNull();
    for (const write of parentWrites.slice(0, -1)) {
      expect(write.after?.pendingDeletionRequestedBy).toBe(PARENT);
    }
    // The child's exit write happened (the trigger only deletes for a child).
    expect(writesTo(KID).length).toBeGreaterThan(0);

    await replayTriggerRunsLate();

    expectParentGoneAndUnfindable();
    expectAuntStillFindable();
    expect(searchRowsNaming(KID)).toEqual([]);
  });

  it("the 36-month sweep's deletion of an unmarked creator writes nothing to the creator's doc before deleting it; late runs bring back no row", async () => {
    seedFamily();

    // The call `sweepInactiveAccounts` makes (no mark: the sweep writes none).
    await executeAccountDeletionForUser(db() as any, {
      userId: PARENT,
      actorId: "system:inactive_account_retention",
      clientMetadata: null,
      revenueCatApiKey: null,
    });

    const parentWrites = writesTo(PARENT);
    expect(parentWrites).toHaveLength(1);
    expect(parentWrites[0].after).toBeNull();
    // The family still closed in the owner's order.
    expect(db().store.get("families/famA")?.status).toBe("inactive");
    expect(db().store.get(`users/${AUNT}`)?.activeFamilyId).toBeUndefined();

    await replayTriggerRunsLate();

    expectParentGoneAndUnfindable();
    expectAuntStillFindable();
  });

  it("the nightly job finishing a stuck Delete Account: its close write and its alert stamp reach only the marked doc; after the retry, late runs bring back no row", async () => {
    const now = 1_900_000_000_000;
    const startedAtMillis = now - 2 * DAY;
    seedFamily(
      {
        startedAtMillis,
        reason: "creator_account_deleted",
        method: "delete_account",
        actorId: PARENT,
        actorRole: "creator",
        creatorId: PARENT,
      },
      { pendingDeletionRequestedBy: PARENT, pendingDeletionRequestedAtMillis: startedAtMillis }
    );
    const sent: unknown[] = [];

    const result = await finishInterruptedClosingsPass(db() as any, {
      nowMillis: now,
      envLabel: "DEV",
      apiKey: "test-key",
      from: "RoadTrip Royale <support@roadtriproyale.com>",
      sendEmail: async (params) => {
        sent.push(params);
      },
      logger: { info: () => undefined, error: () => undefined },
    });

    expect(result.finishedFamilyIds).toEqual(["famA"]);
    expect(sent).toHaveLength(1); // the stuck account, reported (counts only)
    const nightlyParentWrites = writesTo(PARENT);
    // The close write's leave update (M6) and the alert stamp, both on the marked doc.
    expect(nightlyParentWrites.length).toBeGreaterThanOrEqual(2);
    for (const write of nightlyParentWrites) {
      expect(write.after?.pendingDeletionRequestedBy).toBe(PARENT);
    }
    expect(
      nightlyParentWrites.some((write) => typeof write.after?.pendingDeletionAlertSentAtMillis === "number")
    ).toBe(true);

    // The person's retry (or the 36-month sweep) finishes the deletion.
    await executeAccountDeletionForUser(db() as any, {
      userId: PARENT,
      actorId: PARENT,
      clientMetadata: null,
      revenueCatApiKey: null,
    });

    await replayTriggerRunsLate();

    expectParentGoneAndUnfindable();
    expectAuntStillFindable();
  });
});
