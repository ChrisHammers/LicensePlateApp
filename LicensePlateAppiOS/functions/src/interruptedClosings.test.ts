/**
 * The nightly finisher (SRS L27 (b), owner 2026-12-05): finds stale family-closing marks,
 * proves them before any write, finishes them in the owner's order, reports stuck account
 * deletions (never deletes), and sends one counts-only alert e-mail after the first failed
 * night.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any, authDeletes: [] as string[] }));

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
  const auth: any = () => ({
    deleteUser: async (uid: string) => {
      holder.authDeletes.push(uid);
    },
  });
  const messaging: any = () => ({ send: async () => "sent" });
  return { default: { firestore, auth, messaging }, firestore, auth, messaging };
});

import { FakeTransaction, type FakeFirestore } from "./testSupport/fakeFirestore";
import { inactivateFamily } from "./family";
import {
  FAMILY_FINISH_BUDGET_MILLIS,
  NOT_ATTEMPTED_LOG_TEXT,
  STUCK_LOG_TEXT,
  SUPPORT_ALERT_ADDRESS,
  UNPROVED_LOG_TEXT,
  finishInterruptedClosingsPass,
} from "./interruptedClosings";

const db = (): FakeFirestore => holder.db as FakeFirestore;
const HOUR = 60 * 60 * 1000;
const NOW = 1_900_000_000_000;
const PARENT = "parentP";
const AUNT = "auntA";

let sent: Array<{ to: string; subject: string; text: string; html: string }>;
let logs: Array<{ level: string; message: string; payload: unknown }>;
let sendFails: boolean;

beforeEach(() => {
  db().store.clear();
  sent = [];
  logs = [];
  sendFails = false;
  holder.authDeletes = [];
});

function night(nowMillis = NOW, secrets = { apiKey: "test-key", from: "RoadTrip Royale <support@roadtriproyale.com>" }) {
  return finishInterruptedClosingsPass(db() as any, {
    nowMillis,
    envLabel: "DEV",
    ...secrets,
    sendEmail: async (params) => {
      if (sendFails) throw new Error("provider down");
      sent.push(params);
    },
    logger: {
      info: (message: unknown, payload?: unknown) =>
        logs.push({ level: "info", message: String(message), payload }),
      error: (message: unknown, payload?: unknown) =>
        logs.push({ level: "error", message: String(message), payload }),
    },
  });
}

function seedFamily(familyId: string, kids: string[], closing?: Record<string, unknown>): void {
  db().seed(`families/${familyId}`, {
    name: "Testers",
    creatorId: PARENT,
    status: "active",
    ...(closing ? { closing } : {}),
  });
  db().seed(`families/${familyId}/members/${PARENT}`, { role: "creator" });
  db().seed(`families/${familyId}/members/${AUNT}`, { role: "captain" });
  db().seed(`users/${PARENT}`, { activeFamilyId: familyId, userName: "Parent" });
  db().seed(`users/${AUNT}`, { activeFamilyId: familyId, userName: "Aunt" });
  for (const kid of kids) {
    db().seed(`families/${familyId}/members/${kid}`, { role: "scout", isChild: true });
    db().seed(`users/${kid}`, { activeFamilyId: familyId, userName: `User${kid}`, isChildAccount: true });
    db().seed(`users/${kid}/private/guardianship`, { guardianUid: PARENT, familyId, grantedAtMillis: 1 });
    db().seed(`users/${kid}/private/fcm`, { token: "push" });
  }
}

function mark(startedAtMillis: number, method = "delete_account", reason = "creator_account_deleted") {
  return { startedAtMillis, reason, method, actorId: PARENT, actorRole: "creator", creatorId: PARENT };
}

function rows(eventType: string): Record<string, unknown>[] {
  return db()
    .docPathsMatching((path) => path.startsWith("audit_logs/"))
    .map((path) => db().store.get(path)!)
    .filter((row) => row.eventType === eventType);
}

function failGuardianshipRead(kid: string): () => void {
  const proto = FakeTransaction.prototype as unknown as Record<string, any>;
  const originalGet = proto.get;
  proto.get = function (ref: { path?: string }) {
    if (ref.path === `users/${kid}/private/guardianship`) {
      return Promise.reject(new Error("guardianship read failed"));
    }
    return originalGet.call(this, ref);
  };
  return () => {
    proto.get = originalGet;
  };
}

describe("finding and proving marks", () => {
  it("finishes a stale mark with the mark's who and why, and ignores a fresh one", async () => {
    seedFamily("famOld", ["kid1"], mark(NOW - 2 * HOUR));
    // deleteAccount marks the account before the close (fresher than a day: not reported).
    db().seed(`users/${PARENT}`, {
      activeFamilyId: "famOld",
      userName: "Parent",
      pendingDeletionRequestedBy: PARENT,
      pendingDeletionRequestedAtMillis: NOW - 2 * HOUR,
    });
    db().seed("families/famNew", { name: "N", creatorId: "other", status: "active", closing: { ...mark(NOW - 10 * 60 * 1000), creatorId: "other" } });
    db().seed("families/famNew/members/other", { role: "creator" });

    const result = await night();

    expect(result.finishedFamilyIds).toEqual(["famOld"]);
    expect(db().store.get("families/famOld")).toEqual({ status: "inactive", updatedAt: "__serverTimestamp__" });
    expect(db().store.get("users/kid1")?.activeFamilyId).toBeUndefined();
    const revoked = rows("AUDIT_PARENTAL_CONSENT_REVOKED");
    expect(revoked).toHaveLength(1);
    expect(revoked[0]).toMatchObject({ actorId: PARENT, metadata: expect.objectContaining({ reason: "creator_account_deleted" }) });
    expect(rows("AUDIT_FAMILY_INACTIVATED")).toEqual([
      expect.objectContaining({ actorId: PARENT, subjectId: "famOld", metadata: expect.objectContaining({ reason: "creator_account_deleted" }) }),
    ]);
    // M6: the creator's own user doc gets the leave update too, while it carries the mark (pc03).
    expect(db().store.get(`users/${PARENT}`)?.activeFamilyId).toBeUndefined();
    expect(db().store.get("families/famNew")?.closing).toEqual({ ...mark(NOW - 10 * 60 * 1000), creatorId: "other" });
    expect(sent).toHaveLength(0);
  });

  it("a client-made family (no member rows) gets no write and no e-mail, only its id in one log line", async () => {
    const fake = { name: "Fake", creatorId: "mallory", status: "active", closing: { ...mark(NOW - 5 * HOUR), creatorId: "mallory" } };
    db().seed("families/famFake", fake);

    const result = await night();

    expect(db().store.get("families/famFake")).toEqual(fake);
    expect(rows("AUDIT_FAMILY_INACTIVATED")).toHaveLength(0);
    expect(result.unprovedFamilyIds).toEqual(["famFake"]);
    expect(sent).toHaveLength(0);
    const unproved = logs.filter((l) => l.message.startsWith(UNPROVED_LOG_TEXT));
    expect(unproved).toEqual([expect.objectContaining({ payload: { familyIds: ["famFake"] } })]);
    expect(logs.some((l) => l.message === STUCK_LOG_TEXT)).toBe(false);
  });

  it("a mark whose creatorId differs from the family's creatorId gets no write and no e-mail, even with a creator row", async () => {
    seedFamily("famMismatch", ["kid1"], { ...mark(NOW - 5 * HOUR), creatorId: AUNT });
    db().seed(`families/famMismatch/members/${AUNT}`, { role: "creator" });
    const before = db().store.get("families/famMismatch");

    const result = await night();

    expect(db().store.get("families/famMismatch")).toEqual(before);
    expect(db().store.get("users/kid1")?.activeFamilyId).toBe("famMismatch");
    expect(rows("AUDIT_PARENTAL_CONSENT_REVOKED")).toHaveLength(0);
    expect(rows("AUDIT_FAMILY_INACTIVATED")).toHaveLength(0);
    expect(result.unprovedFamilyIds).toEqual(["famMismatch"]);
    expect(sent).toHaveLength(0);
  });

  it("an already inactive family that still carries a mark gets no write", async () => {
    seedFamily("famInactive", ["kid1"], mark(NOW - 5 * HOUR));
    const inactive = { ...db().store.get("families/famInactive")!, status: "inactive" };
    db().seed("families/famInactive", inactive);

    const result = await night();

    expect(db().store.get("families/famInactive")).toEqual(inactive);
    expect(db().store.get("users/kid1")?.activeFamilyId).toBe("famInactive");
    expect(rows("AUDIT_FAMILY_INACTIVATED")).toHaveLength(0);
    expect(result.unprovedFamilyIds).toEqual(["famInactive"]);
    expect(sent).toHaveLength(0);
  });

  it("a proof read that throws counts as unproved: no write, no e-mail", async () => {
    seedFamily("famThrow", ["kid1"], mark(NOW - 5 * HOUR));
    const before = db().store.get("families/famThrow");
    const proto = FakeTransaction.prototype as unknown as Record<string, any>;
    const originalGet = proto.get;
    proto.get = function (ref: { path?: string }) {
      if (ref.path === "families/famThrow") return Promise.reject(new Error("proof read failed"));
      return originalGet.call(this, ref);
    };
    let result: Awaited<ReturnType<typeof night>>;
    try {
      result = await night();
    } finally {
      proto.get = originalGet;
    }

    expect(db().store.get("families/famThrow")).toEqual(before);
    expect(result.unprovedFamilyIds).toEqual(["famThrow"]);
    expect(result.stuckFamilies).toEqual([]);
    expect(sent).toHaveLength(0);
    expect(logs.some((l) => l.message === STUCK_LOG_TEXT)).toBe(false);
  });

  it("a family reached after the time budget is not attempted tonight: an ERROR line, no write, no e-mail", async () => {
    seedFamily("famLate", ["kid1"], mark(NOW - 5 * HOUR));
    const before = db().store.get("families/famLate");
    let calls = 0;
    // First call is the run start; every later call is past the budget.
    const clock = () => (calls++ === 0 ? 0 : FAMILY_FINISH_BUDGET_MILLIS + 1);

    const result = await finishInterruptedClosingsPass(db() as any, {
      nowMillis: NOW,
      clock,
      envLabel: "DEV",
      apiKey: "test-key",
      from: "RoadTrip Royale <support@roadtriproyale.com>",
      sendEmail: async (params) => {
        sent.push(params);
      },
      logger: {
        info: (message: unknown, payload?: unknown) => logs.push({ level: "info", message: String(message), payload }),
        error: (message: unknown, payload?: unknown) => logs.push({ level: "error", message: String(message), payload }),
      },
    });

    expect(result.notAttemptedFamilyIds).toEqual(["famLate"]);
    expect(db().store.get("families/famLate")).toEqual(before);
    expect(sent).toHaveLength(0);
    expect(logs).toContainEqual(
      expect.objectContaining({ level: "error", message: expect.stringContaining(NOT_ATTEMPTED_LOG_TEXT), payload: { familyIds: ["famLate"] } })
    );
  });
});

describe("failures, the e-mail and the stamps", () => {
  it("counts attempts; one e-mail on the first failed night, none on the second; stamp after the send", async () => {
    seedFamily("famStuck", ["kid1"], mark(NOW - 3 * HOUR));
    const restore = failGuardianshipRead("kid1");
    try {
      const first = await night();
      expect(first.stuckFamilies).toEqual([expect.objectContaining({ familyId: "famStuck", attempts: 1 })]);
      expect(sent).toHaveLength(1);
      expect(sent[0].to).toBe(SUPPORT_ALERT_ADDRESS);
      expect(sent[0].subject.startsWith("[DEV] ")).toBe(true);
      expect(db().store.get("families/famStuck")?.closing).toMatchObject({ nightlyAttempts: 1, alertSentAtMillis: NOW });

      await night(NOW + 24 * HOUR);
      expect(db().store.get("families/famStuck")?.closing).toMatchObject({ nightlyAttempts: 2, alertSentAtMillis: NOW });
      expect(sent).toHaveLength(1);
      expect(logs.filter((l) => l.message === STUCK_LOG_TEXT)).toHaveLength(2);
    } finally {
      restore();
    }
    // The child was never half-ended.
    expect(db().store.get("users/kid1")?.activeFamilyId).toBe("famStuck");
    expect(rows("AUDIT_PARENTAL_CONSENT_REVOKED")).toHaveLength(0);
  });

  it("a send failure or a missing secret writes no stamp and never hides the log line", async () => {
    seedFamily("famStuck", ["kid1"], mark(NOW - 3 * HOUR));
    const restore = failGuardianshipRead("kid1");
    try {
      sendFails = true;
      expect((await night()).alert).toBe("send_failed");
      expect(db().store.get("families/famStuck")?.closing?.alertSentAtMillis).toBeUndefined();

      sendFails = false;
      expect((await night(NOW, { apiKey: " ", from: "" })).alert).toBe("missing_secret");
      expect(sent).toHaveLength(0);
      expect(db().store.get("families/famStuck")?.closing?.alertSentAtMillis).toBeUndefined();
      expect(logs.filter((l) => l.message === STUCK_LOG_TEXT)).toHaveLength(2);
      expect(logs.some((l) => l.message.includes("missing RESEND_API_KEY or WELCOME_EMAIL_FROM"))).toBe(true);

      expect((await night()).alert).toBe("sent");
      expect(sent).toHaveLength(1);
    } finally {
      restore();
    }
  });

  it("the e-mail holds counts only: no account id, no family id, no name, no address", async () => {
    seedFamily("famStuck", ["kid1"], mark(NOW - 3 * HOUR));
    db().seed("users/acctStuck", { userName: "Dormant", pendingDeletionRequestedBy: "acctStuck", pendingDeletionRequestedAtMillis: NOW - 50 * HOUR });
    const restore = failGuardianshipRead("kid1");
    try {
      await night();
    } finally {
      restore();
    }
    expect(sent).toHaveLength(1);
    const mail = `${sent[0].subject}\n${sent[0].text}\n${sent[0].html}`;
    for (const secret of ["famStuck", "acctStuck", "kid1", PARENT, AUNT, "Testers", "Dormant", "Parent", "@"]) {
      expect(mail).not.toContain(secret);
    }
    expect(sent[0].text).toContain("Family closings still unfinished after the night's attempt: 1");
    expect(sent[0].text).toContain("Account deletions started more than a day ago and not finished: 1");
    expect(sent[0].text).toContain(STUCK_LOG_TEXT);
    // The ids are in the log line.
    const stuck = logs.find((l) => l.message === STUCK_LOG_TEXT);
    expect(JSON.stringify(stuck?.payload)).toContain("famStuck");
    expect(JSON.stringify(stuck?.payload)).toContain("acctStuck");
  });

  it("an account mark older than a day is reported and never deleted; a fresher one is not reported", async () => {
    db().seed("users/acctOld", { userName: "Old", pendingDeletionRequestedBy: "acctOld", pendingDeletionRequestedAtMillis: NOW - 30 * HOUR });
    db().seed("users/acctNew", { userName: "New", pendingDeletionRequestedBy: "acctNew", pendingDeletionRequestedAtMillis: NOW - 2 * HOUR });

    const result = await night();

    expect(result.stuckAccounts.map((a) => a.userId)).toEqual(["acctOld"]);
    expect(db().store.has("users/acctOld")).toBe(true);
    expect(db().store.has("users/acctNew")).toBe(true);
    expect(holder.authDeletes).toEqual([]);
    expect(rows("AUDIT_ACCOUNT_DELETED")).toHaveLength(0);
    expect(db().store.get("users/acctOld")?.pendingDeletionAlertSentAtMillis).toBe(NOW);
    expect(db().store.get("users/acctNew")?.pendingDeletionAlertSentAtMillis).toBeUndefined();
  });
});

describe("a close finished by the job equals a close finished by a person", () => {
  type Snapshot = Record<string, unknown>;
  function endState(): Snapshot {
    const out: Snapshot = {};
    for (const path of db().docPathsMatching((p) => !p.startsWith("audit_logs/"))) {
      out[path] = db().store.get(path);
    }
    out.audit = db()
      .docPathsMatching((p) => p.startsWith("audit_logs/"))
      .map((p) => JSON.stringify(db().store.get(p)))
      .sort();
    return out;
  }
  const deleteFamily = () =>
    (inactivateFamily as unknown as { run: (d: unknown, c: unknown) => Promise<unknown> }).run(
      { familyId: "fam1" },
      { auth: { uid: PARENT, token: { firebase: { sign_in_provider: "password" } } } }
    );

  it("'Delete family' stopped after the mark: the job's end state is the person's end state", async () => {
    // One fixed clock for both runs, so the record-end times compare equal.
    const clock = vi.spyOn(Date, "now").mockReturnValue(NOW);
    seedFamily("fam1", ["kid1", "kid2"]);
    await deleteFamily();
    const byPerson = endState();

    db().store.clear();
    seedFamily("fam1", ["kid1", "kid2"]);
    db().failNextCommit({ skip: 1 }); // the mark lands, the first child's write fails
    await expect(deleteFamily()).rejects.toThrow(/simulated commit failure/);
    const result = await night(NOW + 2 * HOUR);
    clock.mockRestore();

    expect(result.finishedFamilyIds).toEqual(["fam1"]);
    expect(endState()).toEqual(byPerson);
    expect(rows("AUDIT_PARENTAL_CONSENT_REVOKED")).toHaveLength(2);
    expect(rows("AUDIT_FAMILY_INACTIVATED")).toHaveLength(1);
    expect(sent).toHaveLength(0);
  });
});
