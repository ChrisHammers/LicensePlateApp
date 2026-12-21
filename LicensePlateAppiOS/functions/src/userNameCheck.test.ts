/**
 * `isUserNameTaken` run as the real exported handler (`CloudFunction.run` is the raw
 * handler in firebase-functions v1) with `firebase-admin` replaced by a `FakeFirestore`.
 * Pins: the answer is `{ taken }` only; a child's name answers exactly like an adult's;
 * `excludingUserId` works only for the caller's own uid; every signed-in caller is
 * answered (a guest at sign-up, a child), a caller with no sign-in is not; each caller has
 * thirty checks an hour, and the refusal past that carries the reason the app reads.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = { serverTimestamp: () => "__serverTimestamp__" };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { isUserNameTaken, USER_NAME_CHECK_MAX_LENGTH } from "./userNameCheck";
import {
  INVITE_RATE_LIMIT_COLLECTION,
  INVITE_RATE_LIMITED_REASON,
  USER_NAME_CHECK_MAX_PER_WINDOW,
  inviteRateLimitDocId,
} from "./inviteRateLimitCore";

function counter(uid: string): any {
  return db().store.get(
    `${INVITE_RATE_LIMIT_COLLECTION}/${inviteRateLimitDocId("user_name_check", uid)}`
  );
}

function seedFullCounter(uid: string): void {
  db().seed(`${INVITE_RATE_LIMIT_COLLECTION}/${inviteRateLimitDocId("user_name_check", uid)}`, {
    userId: uid,
    scope: "user_name_check",
    windowStartAtMs: Date.now(),
    count: USER_NAME_CHECK_MAX_PER_WINDOW,
  });
}

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

async function check(
  callerId: string,
  data: Record<string, unknown>,
  provider = "password"
): Promise<unknown> {
  return (isUserNameTaken as unknown as {
    run: (data: unknown, context: unknown) => Promise<unknown>;
  }).run(data, {
    auth: { uid: callerId, token: { firebase: { sign_in_provider: provider } } },
  });
}

describe("isUserNameTaken", () => {
  beforeEach(() => {
    db().store.clear();
    db().seed("users/asker", { userName: "Asker", isRegistered: true });
    db().seed("users/adult", { userName: "RoadKing", isRegistered: true });
    db().seed("users/kid", {
      userName: "LittleRider",
      isChildAccount: true,
      activeFamilyId: "fam1",
      isRegistered: false,
    });
  });

  it("answers taken for an adult's name, with nothing but the answer", async () => {
    await expect(check("asker", { userName: "RoadKing" })).resolves.toStrictEqual({ taken: true });
  });

  it("answers a child's name exactly like an adult's", async () => {
    await expect(check("asker", { userName: "LittleRider" })).resolves.toStrictEqual({ taken: true });
  });

  it("answers free for a name nobody has, and keeps the exact spelling", async () => {
    await expect(check("asker", { userName: "NobodyHasThis" })).resolves.toStrictEqual({ taken: false });
    await expect(check("asker", { userName: "roadking" })).resolves.toStrictEqual({ taken: false });
  });

  it("trims the name as the app does", async () => {
    await expect(check("asker", { userName: "  RoadKing " })).resolves.toStrictEqual({ taken: true });
  });

  it("excludes the caller's own record only when asked", async () => {
    await expect(check("asker", { userName: "Asker", excludingUserId: "asker" })).resolves.toStrictEqual({ taken: false });
    await expect(check("asker", { userName: "Asker" })).resolves.toStrictEqual({ taken: true });
  });

  it("ignores an exclusion of anyone else, so the answer cannot link a uid to a name", async () => {
    await expect(check("asker", { userName: "LittleRider", excludingUserId: "kid" })).resolves.toStrictEqual({ taken: true });
    await expect(check("asker", { userName: "RoadKing", excludingUserId: "adult" })).resolves.toStrictEqual({ taken: true });
  });

  it("still answers taken when the caller shares the name with someone else", async () => {
    db().seed("users/twin", { userName: "Asker", isRegistered: true });
    await expect(check("asker", { userName: "Asker", excludingUserId: "asker" })).resolves.toStrictEqual({ taken: true });
  });

  it("answers a guest and a child the same way, so their own picks are checked too", async () => {
    db().seed("users/guest", { userName: "GuestName", isRegistered: false });
    await expect(check("guest", { userName: "RoadKing" }, "anonymous")).resolves.toStrictEqual({ taken: true });
    await expect(check("guest", { userName: "LittleRider" }, "anonymous")).resolves.toStrictEqual({ taken: true });
    await expect(check("guest", { userName: "GuestName", excludingUserId: "guest" }, "anonymous")).resolves.toStrictEqual({ taken: false });
    await expect(check("kid", { userName: "RoadKing" }, "custom")).resolves.toStrictEqual({ taken: true });
    await expect(check("kid", { userName: "LittleRider", excludingUserId: "kid" }, "anonymous")).resolves.toStrictEqual({ taken: false });
  });

  it("answers a guest's or an unconsented child's name as taken", async () => {
    db().seed("users/guest", { userName: "GuestName", isRegistered: false });
    db().seed("users/newkid", { userName: "NewKid", isChildAccount: true, isRegistered: false });
    await expect(check("asker", { userName: "GuestName" })).resolves.toStrictEqual({ taken: true });
    await expect(check("asker", { userName: "NewKid" })).resolves.toStrictEqual({ taken: true });
  });

  it("refuses a caller with no sign-in", async () => {
    await expect(
      (isUserNameTaken as unknown as { run: (d: unknown, c: unknown) => Promise<unknown> }).run({ userName: "RoadKing" }, {})
    ).rejects.toMatchObject({ code: "unauthenticated" });
  });

  it("refuses a missing, empty or overlong name", async () => {
    for (const userName of [undefined, 42, "", "   ", "x".repeat(USER_NAME_CHECK_MAX_LENGTH + 1)]) {
      await expect(check("asker", { userName })).rejects.toMatchObject({ code: "invalid-argument" });
    }
  });
  it("counts one check per call, for every caller kind", async () => {
    await check("asker", { userName: "RoadKing" });
    await check("asker", { userName: "NobodyHasThis" });
    expect(counter("asker")).toMatchObject({ userId: "asker", scope: "user_name_check", count: 2 });
    await check("guest", { userName: "RoadKing" }, "anonymous");
    expect(counter("guest")).toMatchObject({ count: 1 });
  });

  it("refuses past the limit with resource-exhausted and the rate-limit reason, and counts nothing more", async () => {
    seedFullCounter("asker");
    await expect(check("asker", { userName: "NobodyHasThis" })).rejects.toMatchObject({
      code: "resource-exhausted",
      details: { reason: INVITE_RATE_LIMITED_REASON },
    });
    expect(counter("asker")).toMatchObject({ count: USER_NAME_CHECK_MAX_PER_WINDOW });
  });

  it("allows exactly the limit, then refuses", async () => {
    for (let i = 0; i < USER_NAME_CHECK_MAX_PER_WINDOW; i += 1) {
      await expect(check("guest", { userName: "RoadKing" }, "anonymous")).resolves.toStrictEqual({ taken: true });
    }
    await expect(check("guest", { userName: "RoadKing" }, "anonymous")).rejects.toMatchObject({
      code: "resource-exhausted",
    });
  });

  it("is per caller: one caller at the limit does not block another", async () => {
    seedFullCounter("asker");
    await expect(check("adult", { userName: "LittleRider" })).resolves.toStrictEqual({ taken: true });
  });

  it("does not count a call refused before the lookup", async () => {
    await expect(check("asker", { userName: "" })).rejects.toMatchObject({ code: "invalid-argument" });
    await expect(
      (isUserNameTaken as unknown as { run: (d: unknown, c: unknown) => Promise<unknown> }).run({ userName: "RoadKing" }, {})
    ).rejects.toMatchObject({ code: "unauthenticated" });
    expect(counter("asker")).toBeUndefined();
  });
});
