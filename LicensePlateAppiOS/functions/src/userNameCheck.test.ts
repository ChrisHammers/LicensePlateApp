/**
 * `isUserNameTaken` run as the real exported handler (`CloudFunction.run` is the raw
 * handler in firebase-functions v1) with `firebase-admin` replaced by a `FakeFirestore`.
 * Pins: the answer is `{ taken }` only; a child's name answers exactly like an adult's;
 * `excludingUserId` works only for the caller's own uid; only registered callers are
 * answered.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { isUserNameTaken, USER_NAME_CHECK_MAX_LENGTH } from "./userNameCheck";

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

  it("answers only registered callers", async () => {
    await expect(check("guest", { userName: "RoadKing" }, "anonymous")).rejects.toMatchObject({ code: "failed-precondition" });
    await expect(check("kid", { userName: "RoadKing" }, "custom")).rejects.toMatchObject({ code: "failed-precondition" });
    await expect(
      (isUserNameTaken as unknown as { run: (d: unknown, c: unknown) => Promise<unknown> }).run({ userName: "RoadKing" }, {})
    ).rejects.toMatchObject({ code: "unauthenticated" });
  });

  it("refuses a missing, empty or overlong name", async () => {
    for (const userName of [undefined, 42, "", "   ", "x".repeat(USER_NAME_CHECK_MAX_LENGTH + 1)]) {
      await expect(check("asker", { userName })).rejects.toMatchObject({ code: "invalid-argument" });
    }
  });
});
