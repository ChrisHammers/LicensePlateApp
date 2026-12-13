import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { enforcedCallable } from "./callableOptions";
import { REGISTERED_ACCOUNT_REQUIRED_MESSAGE, assertAuthenticated } from "./callableAuth";
import { normalizeClientMetadata } from "./clientMetadata";
import {
  currentRevenueCatApiKey,
  executeAccountDeletionForUser,
  type AccountDeletionDeps,
} from "./accountDeletion";
import { hasPendingDeletionMarker } from "./inactiveAccountRetention";
import {
  GUEST_DELETION_REASON_MESSAGES,
  guestDeletionGate,
  type GuestDeletionGateResult,
} from "./guestAccountDeletionCore";

type Firestore = admin.firestore.Firestore;

/** The two Firebase Auth calls this flow needs; `admin.auth()` satisfies it, tests stub it. */
export interface GuestDeletionAuthApi {
  getUser(uid: string): Promise<{ providerData?: unknown[] }>;
  deleteUser(uid: string): Promise<void>;
}

export interface GuestAccountDeletionInput {
  userId: string;
  /** `context.auth.token.firebase.sign_in_provider`, as the token says. */
  signInProvider: unknown;
  /** The callable's raw request data: `{ confirmed, clientMetadata }`. */
  data: unknown;
}

/** Engine deps (tests inject failures) plus a clock for the mark's start time. */
export type GuestAccountDeletionDeps = AccountDeletionDeps & { nowMillis?: () => number };

function refusalError(result: Exclude<GuestDeletionGateResult, { kind: "allow" }>) {
  if (result.kind === "refuse_child") {
    // SRS L28 / FR-24: the shared refusal, byte-identical to assertRegisteredAccount's —
    // same code, same message, NO details.
    return new functions.https.HttpsError("failed-precondition", REGISTERED_ACCOUNT_REQUIRED_MESSAGE);
  }
  return new functions.https.HttpsError(
    "failed-precondition",
    GUEST_DELETION_REASON_MESSAGES[result.reason],
    { reason: result.reason }
  );
}

function isAuthUserNotFound(error: unknown): boolean {
  const code = (error as { code?: unknown } | null)?.code;
  return code === "auth/user-not-found";
}

/**
 * A guest (anonymous, never linked, not a child) deletes its own account in the app
 * (round 27, owner 2026-12-05: "Use the new code only on the backend. Frontend would call
 * different delete account if = guest."). The registered path stays `deleteAccount`.
 *
 * Order (owner: "IT must be marked before we start any work. So a nightly job can catch it."):
 *  1. Refusals that need no read: confirmation, credentialed provider, custom token.
 *  2. Read the Auth record and `users/{uid}`. No Auth user and no user document means an
 *     earlier call already finished (the phone lost the answer): success, no work, no second
 *     audit row.
 *  3. Refusals that need the reads: a linked provider on the Auth record; the child flag.
 *     Nothing has been written before any refusal.
 *     KNOWN GAP (review G1, accepted for now): the child flag lives only on `users/{uid}`. If a
 *     parent's `requestChildDataDeletion` stopped after the engine deleted `users/{child}` but
 *     before `admin.auth().deleteUser`, the child's anonymous token passes this gate (no
 *     document reads as a guest that never had one). The call then finishes the deletion the
 *     parent asked for, and writes a second AUDIT_ACCOUNT_DELETED row with actor = the child.
 *     Pinned in `guestAccountDeletion.test.ts` ("KNOWN GAP (review G1)").
 *  4. The "deletion started" mark (`pendingDeletionRequestedBy` = own uid,
 *     `pendingDeletionRequestedAtMillis`), only when no mark exists yet, so a repeat keeps the
 *     first start time. Until today only a parent's deletion of a child wrote this mark
 *     (`requestChildDataDeletionFlow`); a guest's own deletion now writes it too. The
 *     36-month sweep skips only a PARENT-directed mark (C6, 2026-12-05): a guest's own mark
 *     does not stop it, so a stuck guest deletion is finished there at the latest, and the
 *     nightly `finishInterruptedClosings` reports it after a day. The engine deletes
 *     `users/{uid}`, and the mark with it.
 *  5. `executeAccountDeletionForUser`, unchanged, with actor = subject = the guest uid.
 *  6. The Firebase Auth user LAST, so a stop anywhere above stays repeatable by tapping again.
 *
 * RevenueCat: this function passes `currentRevenueCatApiKey()` like every other caller of the
 * engine. It needs the RevenueCat secret (`secrets: [...]` on the callable) when RevenueCat
 * deletion is turned on — see "TO ENABLE" in `accountDeletion.ts`, which does not list it.
 */
export async function runGuestAccountDeletion(
  db: Firestore,
  authApi: GuestDeletionAuthApi,
  input: GuestAccountDeletionInput,
  deps?: GuestAccountDeletionDeps
): Promise<{ success: true }> {
  const { userId, signInProvider } = input;
  const data = (input.data ?? {}) as Record<string, unknown>;
  const confirmed = data.confirmed;
  // Sibling field of the request, never read from inside a payload.
  const clientMetadata = normalizeClientMetadata(data.clientMetadata);

  // 1. No-read refusals (confirmation runs first, before any read).
  const early = guestDeletionGate({
    confirmed,
    signInProvider,
    authProviderCount: 0,
    userData: undefined,
  });
  if (early.kind !== "allow") {
    throw refusalError(early);
  }

  // 2. Reads.
  let authUser: { providerData?: unknown[] } | null;
  try {
    authUser = await authApi.getUser(userId);
  } catch (error) {
    if (!isAuthUserNotFound(error)) throw error;
    authUser = null;
  }

  const userRef = db.collection("users").doc(userId);
  const userSnapshot = await userRef.get();
  const userData = userSnapshot.exists ? userSnapshot.data() : undefined;

  if (authUser === null && !userSnapshot.exists) {
    return { success: true };
  }

  // 3. Refusals that need the reads.
  const gate = guestDeletionGate({
    confirmed,
    signInProvider,
    authProviderCount: authUser?.providerData?.length ?? 0,
    userData,
  });
  if (gate.kind !== "allow") {
    throw refusalError(gate);
  }

  // 4. Mark before any other write.
  if (!hasPendingDeletionMarker(userData)) {
    const now = deps?.nowMillis ? deps.nowMillis() : Date.now();
    await userRef.set(
      { pendingDeletionRequestedBy: userId, pendingDeletionRequestedAtMillis: now },
      { merge: true }
    );
  }

  // 5. The shared engine, unchanged.
  await executeAccountDeletionForUser(
    db,
    { userId, actorId: userId, clientMetadata, revenueCatApiKey: currentRevenueCatApiKey() },
    deps
      ? { clearSearchIndexes: deps.clearSearchIndexes, deleteRevenueCatCustomer: deps.deleteRevenueCatCustomer }
      : undefined
  );

  // 6. Firebase Auth user last. onAuthUserDeleted then finds no family for a guest.
  if (authUser !== null) {
    try {
      await authApi.deleteUser(userId);
    } catch (error) {
      if (!isAuthUserNotFound(error)) throw error;
    }
  }

  return { success: true };
}

export const deleteGuestAccount = enforcedCallable(async (data, context) => {
  const userId = assertAuthenticated(context);
  return runGuestAccountDeletion(admin.firestore(), admin.auth(), {
    userId,
    signInProvider: context.auth?.token?.firebase?.sign_in_provider,
    data,
  });
});
