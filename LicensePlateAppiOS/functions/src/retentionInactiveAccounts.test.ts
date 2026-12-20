/**
 * The scheduled `purgeInactiveAccounts`: the first sweep, then the second pass
 * (`sweepUndatedInactiveAccounts`), also when the first threw. Both sweeps are replaced here; their own
 * behaviour is pinned in inactiveAccountRetention.test.ts and
 * inactiveAccountRetentionUndated.test.ts.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({
  calls: [] as string[],
  firstThrows: false,
  secondThrows: false,
  secondOptions: undefined as undefined | { cutoffMillis: number },
}));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  const fake = new FakeFirestore();
  const firestore: any = () => fake;
  firestore.FieldValue = { serverTimestamp: () => "__serverTimestamp__", delete: () => "__delete__" };
  firestore.Timestamp = { fromMillis: (ms: number) => ms, now: () => Date.now() };
  const auth: any = () => ({ deleteUser: async () => undefined });
  const messaging: any = () => ({ send: async () => "sent" });
  return { default: { firestore, auth, messaging }, firestore, auth, messaging };
});

vi.mock("./utils/email", () => ({ sendTransactionalEmail: async () => ({ providerMessageId: "x" }) }));

vi.mock("./inactiveAccountRetention", async (importOriginal) => {
  const original = await importOriginal<typeof import("./inactiveAccountRetention")>();
  return {
    ...original,
    sweepInactiveAccounts: async () => {
      holder.calls.push("first");
      if (holder.firstThrows) throw new Error("first sweep failed");
      return {};
    },
    sweepUndatedInactiveAccounts: async (_db: unknown, options: { cutoffMillis: number }) => {
      holder.calls.push("second");
      holder.secondOptions = options;
      if (holder.secondThrows) throw new Error("second pass failed");
      return { refreshTimeUnavailable: false, failedUids: [] };
    },
  };
});

import { purgeInactiveAccounts } from "./retention";

const run = () =>
  (purgeInactiveAccounts as unknown as { run: (context: unknown) => Promise<unknown> }).run({});

const DAY = 24 * 60 * 60 * 1000;

beforeEach(() => {
  holder.calls = [];
  holder.firstThrows = false;
  holder.secondThrows = false;
  holder.secondOptions = undefined;
  process.env.GCLOUD_PROJECT = "demo-test";
});

describe("purgeInactiveAccounts: two passes", () => {
  it("runs the first sweep, then the second pass", async () => {
    await expect(run()).resolves.toBeNull();
    expect(holder.calls).toEqual(["first", "second"]);
  });

  it("the first sweep throws: the second pass still runs and the run rejects with the first error", async () => {
    holder.firstThrows = true;
    await expect(run()).rejects.toThrow("first sweep failed");
    expect(holder.calls).toEqual(["first", "second"]);
  });

  it("both throw: the second pass still ran and the run rejects with the first error", async () => {
    holder.firstThrows = true;
    holder.secondThrows = true;
    await expect(run()).rejects.toThrow("first sweep failed");
    expect(holder.calls).toEqual(["first", "second"]);
  });

  it("only the second pass throws: the run fails", async () => {
    holder.secondThrows = true;
    await expect(run()).rejects.toThrow("second pass failed");
  });

  it("the dev knob at 0 does not shrink the second pass's window below 36 months", async () => {
    const saved = process.env.INACTIVE_ACCOUNT_RETENTION_DAYS;
    process.env.INACTIVE_ACCOUNT_RETENTION_DAYS = "0";
    const before = Date.now();
    try {
      await run();
    } finally {
      if (saved === undefined) delete process.env.INACTIVE_ACCOUNT_RETENTION_DAYS;
      else process.env.INACTIVE_ACCOUNT_RETENTION_DAYS = saved;
    }
    const cutoff = holder.secondOptions!.cutoffMillis;
    expect(cutoff).toBeLessThanOrEqual(Date.now() - 1095 * DAY);
    expect(cutoff).toBeGreaterThanOrEqual(before - 1095 * DAY);
  });
});
