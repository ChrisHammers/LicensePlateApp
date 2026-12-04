/**
 * Family-only trips for children — COPPA F-5b (FR-38, with FR-13 / FR-24 falling out of it).
 *
 * ONE invariant, evaluated over the *prospective* roster (current participants + whoever is
 * about to join):
 *
 *   for every child C in the roster, every other member of the roster is a member of C's
 *   active family.
 *
 * Both directions of FR-38 and both actor cases are corollaries, which is why this is a
 * single rule rather than four:
 *  - invite aimed at a child          ⇒ C is the joiner; sender + every existing
 *                                        participant must be in C's family (FR-13);
 *  - invite aimed at anyone else into a trip that already holds a child
 *                                      ⇒ C is an existing participant; the new user must be
 *                                        in C's family;
 *  - a child SENDING an invite         ⇒ C is the sender; the target must be in C's family
 *                                        (FR-24);
 *  - accept/response re-verification   ⇒ same call with the roster as it stands now, so a
 *                                        roster that changed between send and accept cannot
 *                                        launder a mixed trip.
 *
 * An UNCONSENTED child (flag true, no active family) has no family, so every multi-party
 * roster containing them fails — which is the FR-28 posture expressed in trip terms.
 *
 * Db-parameterized for `fakeFirestore.ts`. Cost is bounded by roster size: one members
 * listing, one `users/{uid}` read per participant, and one family-members listing per
 * distinct child family (cached). Adults-only trips pay the roster reads and nothing else.
 */

import type * as admin from "firebase-admin";
import { isChildAccountUserData } from "./childAccountCore";
import { isDeletedUserTombstoneId } from "./accountDeletionDeidentifyCore";

type Firestore = admin.firestore.Firestore;

export type TripChildParticipationRejection =
  /**
   * The user about to join is the child whose family the roster violates. Returned only when
   * no child ALREADY on the roster is violated first (COPPA — see the evaluation order below).
   */
  | { kind: "child_joiner"; childUserId: string }
  /** Someone already on the roster (possibly the sender) is that child. */
  | { kind: "child_participant"; childUserId: string };

function activeFamilyIdOf(data: Record<string, unknown> | undefined): string | null {
  const familyId = data?.activeFamilyId;
  return typeof familyId === "string" && familyId.length > 0 ? familyId : null;
}

/**
 * Returns `null` when the prospective roster is allowed, or the reason it is not.
 *
 * `additionalParticipantIds` covers participants that are guaranteed to be on the roster
 * but may not have a `members` doc yet — specifically the sender of a brand-new trip,
 * whose owner row `sendTripInvite` creates in the same batch as the invite.
 */
export async function evaluateTripChildParticipation(
  db: Firestore,
  input: {
    tripSessionId: string;
    joiningUserId: string;
    additionalParticipantIds?: readonly string[];
  }
): Promise<TripChildParticipationRejection | null> {
  const membersSnapshot = await db
    .collection(`trip_sessions/${input.tripSessionId}/members`)
    .get();

  const rosterIds = new Set<string>(membersSnapshot.docs.map((doc) => doc.id));
  for (const id of input.additionalParticipantIds ?? []) {
    rosterIds.add(id);
  }
  rosterIds.add(input.joiningUserId);

  const candidateIds = [...rosterIds];
  const userSnapshots = await Promise.all(
    candidateIds.map((id) => db.collection("users").doc(id).get())
  );

  // FR-50 tombstone rows (`deleted-user-<hash>`, no `users/` document) are memorial roster
  // entries that keep a recap's participant count honest after an account is deleted. They
  // are nobody: they match no auth uid, so `isTripSessionMember` grants them nothing and
  // there is no person for a child to be exposed to. Counting one as a "non-family
  // participant" would make the FR-69 standing invariant unsatisfiable by construction —
  // any deletion inside a family trip would permanently mark that roster illegal — so they
  // drop out of the roster before it is evaluated. BOTH conditions are required: the id
  // shape alone is not proof, absence of the account is.
  const orderedIds: string[] = [];
  const childFamilyByUserId = new Map<string, string | null>();
  candidateIds.forEach((id, index) => {
    const snapshot = userSnapshots[index];
    if (!snapshot.exists && isDeletedUserTombstoneId(id)) {
      return;
    }
    orderedIds.push(id);
    const data = snapshot.data() as Record<string, unknown> | undefined;
    if (isChildAccountUserData(data)) {
      childFamilyByUserId.set(id, activeFamilyIdOf(data));
    }
  });

  if (childFamilyByUserId.size === 0) {
    return null;
  }

  // COPPA (FR-24 / FR-38) — DO NOT CHANGE THIS ORDER.
  // The children already on the roster are judged BEFORE the joiner. On a trip that holds a
  // child, every outsider — an outside adult and an outside child alike — must get the same
  // `child_participant` answer. Until 2026-12-03 the joiner was judged first: an outside
  // CHILD then got `child_joiner` and an outside ADULT `child_participant`, `sendTripInvite`
  // turns those into two different sentences, and so the reply told the sender that the
  // invited account is a child's. `child_joiner` is now returned only when no child already
  // on the roster is violated first — the case where the sender gets the same sentence an
  // adult stranger gets. Owner, 2026-12-03: "make them 1 sentence". Pinned in
  // `tripChildParticipation.test.ts` and `tripInvitesChildGates.test.ts`.
  const evaluationOrder = [
    ...orderedIds.filter((id) => id !== input.joiningUserId),
    ...(childFamilyByUserId.has(input.joiningUserId) ? [input.joiningUserId] : []),
  ];

  const familyMemberIdsByFamilyId = new Map<string, Set<string>>();

  for (const childUserId of evaluationOrder) {
    if (!childFamilyByUserId.has(childUserId)) continue;

    const otherIds = orderedIds.filter((id) => id !== childUserId);
    if (otherIds.length === 0) continue; // solo trip — nobody to be exposed to

    const rejection: TripChildParticipationRejection =
      childUserId === input.joiningUserId
        ? { kind: "child_joiner", childUserId }
        : { kind: "child_participant", childUserId };

    const familyId = childFamilyByUserId.get(childUserId) ?? null;
    if (familyId === null) {
      return rejection; // unconsented child: no family, so no shared trip
    }

    let familyMemberIds = familyMemberIdsByFamilyId.get(familyId);
    if (!familyMemberIds) {
      const familyMembersSnapshot = await db
        .collection(`families/${familyId}/members`)
        .get();
      familyMemberIds = new Set(familyMembersSnapshot.docs.map((doc) => doc.id));
      familyMemberIdsByFamilyId.set(familyId, familyMemberIds);
    }

    if (otherIds.some((id) => !familyMemberIds!.has(id))) {
      return rejection;
    }
  }

  return null;
}
