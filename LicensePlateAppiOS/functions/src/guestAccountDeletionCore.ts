/**
 * Pure gate for the `deleteGuestAccount` callable (round 27, owner 2026-12-05: "Could we make
 * a NEW function for a guest, so it's all new code?"). Firestore-free and firebase-free so
 * vitest covers every branch directly; `guestAccountDeletion.ts` turns a refusal into the
 * HttpsError.
 *
 * Each refusal keeps its own reason code (owner's rule: never merge distinct server refusals),
 * EXCEPT the child refusal: it is the SHARED FR-24 refusal (`REGISTERED_ACCOUNT_REQUIRED_MESSAGE`,
 * no `details`), byte-identical to `assertRegisteredAccount`'s, as SRS L28 asks ("with the
 * shared refusal sentence"). See `callableAuth.ts` for why that reply must not differ.
 *
 * The app's reason-parity test reads every string literal in this file that starts with
 * the guest-deletion prefix, so keep no other such literal here than the two reasons below.
 */

import { isChildAccountUserData } from "./childAccountCore";

export const GUEST_DELETION_CONFIRMATION_REQUIRED_REASON = "guest_deletion_confirmation_required";
export const GUEST_DELETION_REGISTERED_ACCOUNT_REASON = "guest_deletion_registered_account";
export const GUEST_DELETION_REASONS = [GUEST_DELETION_CONFIRMATION_REQUIRED_REASON, GUEST_DELETION_REGISTERED_ACCOUNT_REASON] as const;

export type GuestDeletionReason = (typeof GUEST_DELETION_REASONS)[number];

/** English server messages. The app shows its own translated sentence for each reason. */
export const GUEST_DELETION_REASON_MESSAGES: Readonly<Record<GuestDeletionReason, string>> = {
  [GUEST_DELETION_CONFIRMATION_REQUIRED_REASON]: "Confirm the deletion first.",
  [GUEST_DELETION_REGISTERED_ACCOUNT_REASON]:
    "This account has a sign-in. Use Delete Account for a registered account.",
};

/** Sign-in providers of a guest session: anonymous; custom is a transferred child (FR-84). */
const ANONYMOUS_PROVIDER = "anonymous";
const CUSTOM_PROVIDER = "custom";

export interface GuestDeletionGateInput {
  /** `data.confirmed` exactly as sent; only the boolean `true` passes. */
  confirmed: unknown;
  /** `context.auth.token.firebase.sign_in_provider`. */
  signInProvider: unknown;
  /** `providerData.length` of the Firebase Auth record (0 for a pure anonymous user). */
  authProviderCount: number;
  /** `users/{uid}` data, or undefined/null when the document does not exist. */
  userData: Record<string, unknown> | undefined | null;
}

export type GuestDeletionGateResult =
  | { kind: "allow" }
  | { kind: "refuse"; reason: GuestDeletionReason }
  /** The shared FR-24 registered-account refusal; no reason code on purpose. */
  | { kind: "refuse_child" };

/**
 * Order is part of the contract:
 *  1. confirmation, before anything about the caller;
 *  2. a credentialed provider on the token;
 *  3. a custom token (only a transferred child holds one);
 *  4. a linked provider on the Auth record (a token minted before the link still says anonymous);
 *  5. the server-written child flag on `users/{uid}`;
 *  6. otherwise allow, a missing user document included.
 */
export function guestDeletionGate(input: GuestDeletionGateInput): GuestDeletionGateResult {
  if (input.confirmed !== true) {
    return { kind: "refuse", reason: GUEST_DELETION_CONFIRMATION_REQUIRED_REASON };
  }
  if (input.signInProvider !== ANONYMOUS_PROVIDER && input.signInProvider !== CUSTOM_PROVIDER) {
    return { kind: "refuse", reason: GUEST_DELETION_REGISTERED_ACCOUNT_REASON };
  }
  if (input.signInProvider === CUSTOM_PROVIDER) {
    return { kind: "refuse_child" };
  }
  if (input.authProviderCount > 0) {
    return { kind: "refuse", reason: GUEST_DELETION_REGISTERED_ACCOUNT_REASON };
  }
  if (isChildAccountUserData(input.userData)) {
    return { kind: "refuse_child" };
  }
  return { kind: "allow" };
}
