/**
 * SRS L96 (owner 2026-12-16): the nightly count of consents that went through without the
 * Founder decision, and its counts-only e-mail to support. The mark itself is written by
 * `commitGuardianConfirmation` (pinned in consentRequests.test.ts).
 */

import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";

const holder = vi.hoisted(() => ({
  db: undefined as any,
  sent: [] as Array<{ to: string; subject: string; text: string; html: string }>,
  // For the scheduled job's run: make only the Founder e-mail fail or hang.
  founderSend: "ok" as "ok" | "throw" | "hang",
}));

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

// The scheduled job's provider call: captured, never sent.
vi.mock("./utils/email", () => ({
  sendTransactionalEmail: async (params: { to: string; subject: string; text: string; html: string }) => {
    if (params.subject.includes("Founder decision")) {
      if (holder.founderSend === "throw") throw new Error("provider down for founder_consent_failures/reqA");
      if (holder.founderSend === "hang") return new Promise(() => undefined);
    }
    holder.sent.push(params);
    return { providerMessageId: "msg_test" };
  },
}));

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  FOUNDER_CONSENT_FAILURES_COLLECTION,
  FOUNDER_DECISION_FAILED_LOG_TEXT,
  FOUNDER_FAILURES_BUDGET_MILLIS,
  FOUNDER_FAILURES_FOUND_LOG_TEXT,
  alertFounderAtConsentFailuresPass,
  logFounderDecisionFailedAtConsent,
  runFounderAtConsentFailuresPassWithinBudget,
} from "./founderAtConsentFailures";
import { ACCOUNT_DELETION_ALERT_FIELD, SUPPORT_ALERT_ADDRESS } from "./interruptedClosings";
import { finishInterruptedClosings } from "./retention";

const db = (): FakeFirestore => holder.db as FakeFirestore;
const HOUR = 60 * 60 * 1000;
const NOW = 1_900_000_000_000;
const markPath = (id: string) => `${FOUNDER_CONSENT_FAILURES_COLLECTION}/${id}`;

let logs: Array<{ level: string; message: string; payload: unknown }>;
let sendFails: boolean;

beforeEach(() => {
  db().store.clear();
  holder.sent = [];
  holder.founderSend = "ok";
  logs = [];
  sendFails = false;
});

const logger = {
  info: (message: unknown, payload?: unknown) => logs.push({ level: "info", message: String(message), payload }),
  error: (message: unknown, payload?: unknown) => logs.push({ level: "error", message: String(message), payload }),
};

function night(nowMillis = NOW, secrets = { apiKey: "test-key", from: "RoadTrip Royale <support@roadtriproyale.com>" }) {
  return alertFounderAtConsentFailuresPass(db() as any, {
    nowMillis,
    envLabel: "DEV",
    ...secrets,
    sendEmail: async (params) => {
      if (sendFails) throw new Error("provider down");
      holder.sent.push(params);
    },
    logger,
  });
}

function seedMark(id: string, failedAt: number, code = "parse_failed", extra: Record<string, unknown> = {}): void {
  db().seed(markPath(id), { founderDecisionFailedAtMillis: failedAt, founderDecisionErrorCode: code, ...extra });
}

describe("the failure log line", () => {
  it("carries the code and the consent's time only", () => {
    const lines: unknown[][] = [];
    logFounderDecisionFailedAtConsent("read_failed", NOW, { error: (...args) => lines.push(args) });
    expect(lines).toEqual([
      [FOUNDER_DECISION_FAILED_LOG_TEXT, { errorCode: "read_failed", consentAt: new Date(NOW).toISOString() }],
    ]);
  });
});

describe("the nightly pass", () => {
  it("zero marks: sends nothing, logs nothing", async () => {
    expect(await night()).toEqual({ counted: 0, alert: "none_needed", stamped: 0 });
    expect(holder.sent).toEqual([]);
    expect(logs).toEqual([]);
  });

  it("unstamped marks: ONE e-mail, counts only, pinned text; then each mark is stamped", async () => {
    seedMark("reqAlpha111", NOW - 30 * HOUR, "parse_failed");
    seedMark("reqBravo222", NOW - 2 * HOUR, "read_failed");
    seedMark("reqCharlie3", NOW - 5 * HOUR, "parse_failed");

    expect(await night()).toEqual({ counted: 3, alert: "sent", stamped: 3 });
    expect(holder.sent).toHaveLength(1);
    const mail = holder.sent[0];
    expect(mail.to).toBe(SUPPORT_ALERT_ADDRESS);
    expect(mail.subject).toBe("[DEV] RoadTrip Royale: consents that went through without the Founder decision");
    expect(mail.text).toBe(
      [
        "The nightly job finishInterruptedClosings found parental consents that went through",
        "while the Founder programme record could not be read, so the child did not get the",
        '"founder" tag.',
        "",
        "Consents without the Founder decision: 3",
        "  Oldest one went through 30 hours ago",
        "  Error codes: parse_failed 2, read_failed 1",
        "",
        "This e-mail holds counts only. Each consent has a mark in the database:",
        '  Firestore collection "founder_consent_failures", one document per consent',
        '  request (the document id is the consent request id), field "founderDecisionFailedAtMillis".',
        'What to do: the by-hand duty "A consent that went through without the Founder decision" in MANUAL_DUTIES.md.',
        "Each item is in this e-mail once. A mark stays until it is deleted after the fix.",
      ].join("\n")
    );
    for (const id of ["reqAlpha111", "reqBravo222", "reqCharlie3"]) {
      expect(mail.text).not.toContain(id);
      expect(mail.html).not.toContain(id);
      expect(db().store.get(markPath(id))?.founderAlertSentAtMillis).toBe(NOW);
    }
    // Its own log line, counts only.
    expect(logs).toEqual([
      {
        level: "error",
        message: FOUNDER_FAILURES_FOUND_LOG_TEXT,
        payload: { count: 3, oldestAgeHours: 30, errorCodes: "parse_failed 2, read_failed 1" },
      },
    ]);
    expect(JSON.stringify(logs)).not.toContain("req");
  });

  it("a code outside the fixed list is shown as unknown, never as its text", async () => {
    seedMark("reqOdd", NOW - HOUR, "Error: users/kid123 not found");
    await night();
    expect(holder.sent[0].text).toContain("Error codes: unknown 1");
    expect(holder.sent[0].text).not.toContain("kid123");
    expect(JSON.stringify(logs)).not.toContain("kid123");
  });

  it("a failed send stamps nothing; the next night sends them", async () => {
    seedMark("reqA", NOW - HOUR);
    sendFails = true;
    expect(await night()).toEqual({ counted: 1, alert: "send_failed", stamped: 0 });
    expect(db().store.get(markPath("reqA"))?.founderAlertSentAtMillis).toBeUndefined();
    expect(JSON.stringify(logs)).not.toContain("provider down");

    sendFails = false;
    expect(await night(NOW + 24 * HOUR)).toEqual({ counted: 1, alert: "sent", stamped: 1 });
    expect(holder.sent).toHaveLength(1);
    expect(holder.sent[0].text).toContain("Oldest one went through 25 hours ago");
  });

  it("missing secrets: no send, no stamp", async () => {
    seedMark("reqA", NOW - HOUR);
    expect(await night(NOW, { apiKey: " ", from: "" })).toEqual({ counted: 1, alert: "missing_secret", stamped: 0 });
    expect(holder.sent).toEqual([]);
    expect(db().store.get(markPath("reqA"))?.founderAlertSentAtMillis).toBeUndefined();
  });

  it("a stamped mark is not sent again; only the new one is counted", async () => {
    seedMark("reqOld", NOW - 50 * HOUR, "parse_failed", { founderAlertSentAtMillis: NOW - 24 * HOUR });
    expect(await night()).toEqual({ counted: 0, alert: "none_needed", stamped: 0 });
    expect(holder.sent).toEqual([]);

    seedMark("reqNew", NOW - 3 * HOUR, "read_failed");
    expect(await night()).toEqual({ counted: 1, alert: "sent", stamped: 1 });
    expect(holder.sent[0].text).toContain("Consents without the Founder decision: 1");
    expect(holder.sent[0].text).toContain("Oldest one went through 3 hours ago");
    expect(db().store.get(markPath("reqOld"))?.founderAlertSentAtMillis).toBe(NOW - 24 * HOUR);
  });

  it("a mark deleted (fixed) between the count and the stamp is not re-created", async () => {
    seedMark("reqA", NOW - HOUR);
    await alertFounderAtConsentFailuresPass(db() as any, {
      nowMillis: NOW,
      envLabel: "",
      apiKey: "k",
      from: "f",
      sendEmail: async () => {
        db().store.delete(markPath("reqA"));
      },
      logger,
    });
    expect(db().store.get(markPath("reqA"))).toBeUndefined();
  });
});

describe("the budget guard", () => {
  afterEach(() => vi.useRealTimers());

  it("an error ends this pass only: it returns failed and never throws, with no error text logged", async () => {
    const lines: unknown[][] = [];
    const outcome = await runFounderAtConsentFailuresPassWithinBudget(
      db() as any,
      () => {
        throw new Error("secret read failed for founder_consent_failures/reqA");
      },
      1_000,
      { error: (...args) => lines.push(args) }
    );
    expect(outcome).toBe("failed");
    expect(JSON.stringify(lines)).not.toContain("reqA");
  });

  it("a send that never answers: returns timed_out at the budget, nothing stamped", async () => {
    seedMark("reqA", NOW - HOUR);
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    let outcome: unknown;
    const running = runFounderAtConsentFailuresPassWithinBudget(
      db() as any,
      () => ({ nowMillis: NOW, envLabel: "", apiKey: "k", from: "f", sendEmail: () => new Promise(() => undefined), logger }),
      FOUNDER_FAILURES_BUDGET_MILLIS,
      logger
    ).then((value) => {
      outcome = value;
    });
    await vi.advanceTimersByTimeAsync(FOUNDER_FAILURES_BUDGET_MILLIS - 1);
    expect(outcome).toBeUndefined();
    await vi.advanceTimersByTimeAsync(1);
    await running;
    expect(outcome).toBe("timed_out");
    expect(db().store.get(markPath("reqA"))?.founderAlertSentAtMillis).toBeUndefined();
  });
});

describe("the scheduled finishInterruptedClosings: the closings pass first, unchanged", () => {
  const savedEnv = { ...process.env };
  beforeEach(() => {
    process.env.GCLOUD_PROJECT = "demo-test";
    process.env.RESEND_API_KEY = "test-key";
    process.env.WELCOME_EMAIL_FROM = "noreply@example.test";
  });
  afterEach(() => {
    process.env = { ...savedEnv };
    vi.useRealTimers();
  });

  /** A stuck account deletion: the closings pass reports it, e-mails and stamps it. */
  function seedClosingsWork(): void {
    db().seed("users/stuckUser", {
      pendingDeletionRequestedBy: "stuckUser",
      pendingDeletionRequestedAtMillis: Date.now() - 48 * HOUR,
    });
  }
  const run = () => (finishInterruptedClosings as unknown as { run: (context: unknown) => Promise<unknown> }).run({});
  const closingsMails = () => holder.sent.filter((m) => m.subject.includes("unfinished family closings"));
  const founderMails = () => holder.sent.filter((m) => m.subject.includes("Founder decision"));

  it("both passes on a healthy night: the closings e-mail first, then the Founder e-mail", async () => {
    seedClosingsWork();
    seedMark("reqA", Date.now() - HOUR);
    await run();
    expect(holder.sent.map((m) => m.subject)).toEqual([
      "RoadTrip Royale: unfinished family closings or account deletions",
      "RoadTrip Royale: consents that went through without the Founder decision",
    ]);
    expect(typeof db().store.get("users/stuckUser")?.[ACCOUNT_DELETION_ALERT_FIELD]).toBe("number");
    expect(typeof db().store.get(markPath("reqA"))?.founderAlertSentAtMillis).toBe("number");
  });

  it("the Founder send throws: the closings result is the same and the run still succeeds", async () => {
    seedClosingsWork();
    seedMark("reqA", Date.now() - HOUR);
    holder.founderSend = "throw";
    await expect(run()).resolves.toBeNull();
    expect(closingsMails()).toHaveLength(1);
    expect(typeof db().store.get("users/stuckUser")?.[ACCOUNT_DELETION_ALERT_FIELD]).toBe("number");
    expect(founderMails()).toEqual([]);
    expect(db().store.get(markPath("reqA"))?.founderAlertSentAtMillis).toBeUndefined();
  });

  it("the Founder pass hangs: the closings work is already done, and the run ends at the budget", async () => {
    seedClosingsWork();
    seedMark("reqA", Date.now() - HOUR);
    holder.founderSend = "hang";
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    let done = false;
    const running = run().then(() => {
      done = true;
    });
    await vi.advanceTimersByTimeAsync(0);
    // The closings pass finished before the Founder pass started.
    expect(closingsMails()).toHaveLength(1);
    expect(typeof db().store.get("users/stuckUser")?.[ACCOUNT_DELETION_ALERT_FIELD]).toBe("number");
    expect(done).toBe(false);
    await vi.advanceTimersByTimeAsync(FOUNDER_FAILURES_BUDGET_MILLIS);
    await running;
    expect(done).toBe(true);
    expect(db().store.get(markPath("reqA"))?.founderAlertSentAtMillis).toBeUndefined();
  });

  it("the closings pass throws: the run fails with that same error, and the Founder pass still sends and stamps (review 2026-12-16)", async () => {
    // retention.ts promises both: the Founder pass runs in `finally`, and the closings
    // error stays the run's result (no catch swallows it).
    seedMark("reqA", Date.now() - HOUR);
    const closingsError = new Error("users query refused");
    const realCollection = db().collection.bind(db());
    const spy = vi.spyOn(db(), "collection").mockImplementation((name: string) => {
      if (name === "users") throw closingsError;
      return realCollection(name);
    });
    try {
      await expect(run()).rejects.toBe(closingsError);
    } finally {
      spy.mockRestore();
    }
    expect(closingsMails()).toEqual([]);
    expect(founderMails()).toHaveLength(1);
    expect(typeof db().store.get(markPath("reqA"))?.founderAlertSentAtMillis).toBe("number");
  });

  it("no marks: the closings pass alone sends its e-mail, nothing else", async () => {
    seedClosingsWork();
    await run();
    expect(holder.sent).toHaveLength(1);
    expect(closingsMails()).toHaveLength(1);
  });
});
