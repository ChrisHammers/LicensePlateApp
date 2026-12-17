import * as admin from "firebase-admin";
import { FOUNDER_TAG } from "./founderEntitlementCore";

/**
 * Sticky family-unlock flag on users/{uid}.
 * Grant: set true when membership is established.
 * Leave: set true as a legacy safety net when clearing activeFamilyId.
 */

/**
 * COPPA FR-85 (F-42) — the entitlement half of "a consented child is a full member".
 *
 * FR-60 made consented children ANONYMOUS Firebase accounts, and the client resolves the
 * `.signedUp` tier from the auth provider (`AccountState.isGuestLike`). A consented child
 * therefore fell to `.guest` and silently lost the six `.signedUp` avatars they are
 * entitled to. This tag is the grant: it rides the consent transaction, lands in the
 * server-controlled `users/{uid}.entitlementTags` array (FR-7 diff-guard: a client may
 * carry it through a merge but can never add, change or remove it), and the client's
 * `EntitlementState.effectiveTier` floors at `.signedUp` when it is present.
 *
 * Deliberately NOT `isRegistered: true` (FR-85 names that implementation prohibited):
 * that field drives `isRegisteredForSearch` / `isSearchIndexEligible`, so writing it would
 * both lie in the data model and risk re-indexing the child into user search — the FR-70
 * failure. This tag is inert to every search and discoverability predicate.
 *
 * Sticky by design, exactly like `wasEverInFamily` alongside it: a child who leaves or has
 * consent revoked keeps the cosmetic tier the same way they keep the `.family` avatars.
 * Nothing gated on `.signedUp` is a data-collection or spend surface (ad eligibility is
 * `< .gold`, the active-trip limit is 1 for both `.guest` and `.signedUp`, and the
 * saved-trip cap reads `AccountState.isGuestLike` directly, not the tier).
 *
 * SRS L96 (owner 2026-12-16, "Build Founders and test it."): the same consent grant may also
 * carry `FOUNDER_TAG`. A child never reaches `ensureFounderEntitlementIfEligible` (it refuses
 * callers with no sign-in method), so before this a consented child could never be a Founder.
 * The owner's rule: a child gets Founder when a parent confirms consent, if the Founder
 * programme is running at the consent's time ("It should be based on joining and the date
 * still exists."), whether or not the parent is a Founder. The caller decides that and passes
 * `founder: true`; the tag list is still built here only, in one arrayUnion. Sticky like
 * the tag above: nothing removes it ("once a founder it should never be removed").
 */
export const SIGNED_UP_EQUIVALENT_TAG = "signedUpEquivalent";

export function familyMembershipGrantUserUpdate(args: {
  familyId: string;
  isRetiredGeneral: boolean;
  /**
   * COPPA FR-25 stamp extension: when the approving manager explicitly declares the
   * member's child status, the authoritative `users/{uid}.isChildAccount` flag rides the
   * same membership-grant update (true = consent capture; false = new-guardian
   * correction). Omitted ⇒ the flag is untouched.
   */
  isChild?: boolean;
  /**
   * SRS L96 (owner 2026-12-16): true when the Founder programme was running at the consent's
   * time, so the child's grant also carries `FOUNDER_TAG`. Used only with `isChild: true`
   * (the consent capture); ignored otherwise. Omitted = no founder tag, so every other caller
   * is unchanged.
   */
  founder?: boolean;
}): Record<string, unknown> {
  const update: Record<string, unknown> = {
    wasEverInFamily: true,
  };
  if (!args.isRetiredGeneral) {
    update.activeFamilyId = args.familyId;
  }
  if (args.isChild !== undefined) {
    update.isChildAccount = args.isChild;
  }
  // FR-85: `isChild === true` here IS the consent capture (FR-31 acknowledgments were
  // required to reach it), so the capability grant commits in the same batch as membership
  // — there is no window where a child is consented but second-class. arrayUnion keeps
  // re-admission of a sticky post-revocation child idempotent.
  // L96: the founder tag rides the SAME arrayUnion, so the consent stays one write.
  if (args.isChild === true) {
    const tags =
      args.founder === true
        ? [SIGNED_UP_EQUIVALENT_TAG, FOUNDER_TAG]
        : [SIGNED_UP_EQUIVALENT_TAG];
    update.entitlementTags = admin.firestore.FieldValue.arrayUnion(...tags);
  }
  return update;
}

export function familyMembershipLeaveUserUpdate(args: {
  isRetiredGeneral: boolean;
  /**
   * SRS v3 item 40: true when the leaving member is a child (member doc `isChild` or the
   * server-controlled `users/{uid}.isChildAccount`). `isRetiredGeneral` is client-written,
   * so a child's claim to it must never keep `activeFamilyId` — the FR-28 consent proxy —
   * alive past a membership exit. A child always has the field cleared.
   */
  isChild?: boolean;
}): Record<string, unknown> {
  const update: Record<string, unknown> = {
    wasEverInFamily: true,
  };
  if (args.isChild === true || !args.isRetiredGeneral) {
    update.activeFamilyId = admin.firestore.FieldValue.delete();
  }
  return update;
}
