/**
 * Round 27 (owner 2026-12-05): the pure gate of `deleteGuestAccount`. Pins the order
 * (confirmation first), the registered refusal, and the shared FR-24 child refusal (no own
 * reason code, SRS L28).
 */

import { describe, it, expect } from "vitest";
import {
  GUEST_DELETION_CONFIRMATION_REQUIRED_REASON,
  GUEST_DELETION_REASONS,
  GUEST_DELETION_REASON_MESSAGES,
  GUEST_DELETION_REGISTERED_ACCOUNT_REASON,
  guestDeletionGate,
  type GuestDeletionGateInput,
} from "./guestAccountDeletionCore";

function gate(overrides: Partial<GuestDeletionGateInput>) {
  return guestDeletionGate({
    confirmed: true,
    signInProvider: "anonymous",
    authProviderCount: 0,
    userData: {},
    ...overrides,
  });
}

const CONFIRMATION = { kind: "refuse", reason: GUEST_DELETION_CONFIRMATION_REQUIRED_REASON };
const REGISTERED = { kind: "refuse", reason: GUEST_DELETION_REGISTERED_ACCOUNT_REASON };
const CHILD = { kind: "refuse_child" };
const ALLOW = { kind: "allow" };

describe("guestDeletionGate — 1. confirmation runs first", () => {
  it.each([undefined, false, "true", 1, null])("confirmed = %j → confirmation reason", (confirmed) => {
    expect(gate({ confirmed })).toEqual(CONFIRMATION);
  });

  it("wins over a registered caller", () => {
    expect(gate({ confirmed: false, signInProvider: "password" })).toEqual(CONFIRMATION);
  });

  it("wins over a custom (transferred child) caller", () => {
    expect(gate({ confirmed: undefined, signInProvider: "custom" })).toEqual(CONFIRMATION);
  });

  it("wins over a child document", () => {
    expect(gate({ confirmed: false, userData: { isChildAccount: true } })).toEqual(CONFIRMATION);
  });

  it("wins over a linked provider on the Auth record", () => {
    expect(gate({ confirmed: false, authProviderCount: 2 })).toEqual(CONFIRMATION);
  });
});

describe("guestDeletionGate — 2. a credentialed provider is a registered account", () => {
  it.each(["password", "google.com", "apple.com", "phone", undefined, ""])(
    "provider %j → registered reason",
    (signInProvider) => {
      expect(gate({ signInProvider })).toEqual(REGISTERED);
    }
  );

  it("a registered caller with a child document still gets the registered reason (provider checked first)", () => {
    expect(gate({ signInProvider: "password", userData: { isChildAccount: true } })).toEqual(REGISTERED);
  });
});

describe("guestDeletionGate — 3. custom is a transferred child", () => {
  it("custom → shared child refusal, even with an adult document", () => {
    expect(gate({ signInProvider: "custom", userData: {} })).toEqual(CHILD);
  });

  it("custom → shared child refusal with no document", () => {
    expect(gate({ signInProvider: "custom", userData: undefined })).toEqual(CHILD);
  });
});

describe("guestDeletionGate — 4. a linked provider on the Auth record", () => {
  it("anonymous token with one linked provider → registered reason", () => {
    expect(gate({ authProviderCount: 1 })).toEqual(REGISTERED);
  });

  it("is checked before the child flag", () => {
    expect(gate({ authProviderCount: 1, userData: { isChildAccount: true } })).toEqual(REGISTERED);
  });
});

describe("guestDeletionGate — 5. the child flag on users/{uid}", () => {
  it("consented child (flag + active family) → shared child refusal", () => {
    expect(gate({ userData: { isChildAccount: true, activeFamilyId: "fam1" } })).toEqual(CHILD);
  });

  it("provisional child (flag, no family) → shared child refusal", () => {
    expect(gate({ userData: { isChildAccount: true } })).toEqual(CHILD);
  });
});

describe("guestDeletionGate — 6. allow", () => {
  it("anonymous with no user document → allow", () => {
    expect(gate({ userData: undefined })).toEqual(ALLOW);
    expect(gate({ userData: null })).toEqual(ALLOW);
  });

  it("anonymous adult guest document → allow", () => {
    expect(gate({ userData: { userName: "Guest", isChildAccount: false } })).toEqual(ALLOW);
    expect(gate({ userData: { userName: "Guest" } })).toEqual(ALLOW);
  });

  it("a truthy non-boolean child flag is not a child (only `true` counts, as everywhere)", () => {
    expect(gate({ userData: { isChildAccount: "true" } })).toEqual(ALLOW);
  });
});

describe("reason constants", () => {
  it("are exactly the two reasons, distinct, with the contract's strings", () => {
    expect([...GUEST_DELETION_REASONS]).toEqual([
      "guest_deletion_confirmation_required",
      "guest_deletion_registered_account",
    ]);
    expect(new Set(GUEST_DELETION_REASONS).size).toBe(2);
  });

  it("each has its English server message", () => {
    expect(GUEST_DELETION_REASON_MESSAGES[GUEST_DELETION_CONFIRMATION_REQUIRED_REASON]).toBe(
      "Confirm the deletion first."
    );
    expect(GUEST_DELETION_REASON_MESSAGES[GUEST_DELETION_REGISTERED_ACCOUNT_REASON]).toBe(
      "This account has a sign-in. Use Delete Account for a registered account."
    );
  });
});
