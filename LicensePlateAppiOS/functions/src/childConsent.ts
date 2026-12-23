/**
 * Child-consent record writers — COPPA F-5a (§11.1 / §11.2).
 *
 * Thin, db-parameterized wrappers over `writeAuditLogTo` (or `stageAuditLog`, inside the
 * caller's transaction, for the REVOKED row) that (a) build the uid-only
 * metadata via `childAccountCore` and (b) enforce the no-PII invariant at runtime:
 * a consent row is retained forever (retention carve-out, G-7) and survives account
 * deletion, so a name or email here would be permanent PII. Writing one is a bug worth
 * failing loudly on, not logging around.
 *
 * All writers take the Firestore handle explicitly so `fakeFirestore.ts` tests can pin
 * the exact rows every lifecycle path produces.
 */

import type * as admin from "firebase-admin";
import { stageAuditLog, writeAuditLogTo } from "./audit";
import type { ClientMetadata } from "./clientMetadata";
import {
  AUDIT_AGE_GROUP_CHANGED,
  AUDIT_CHILD_REGISTRATION_DECLARED,
  AUDIT_PARENTAL_CONSENT_CORRECTED,
  AUDIT_PARENTAL_CONSENT_REVOKED,
  buildAgeGroupChangedMetadata,
  buildChildRegistrationDeclaredMetadata,
  buildConsentCorrectedMetadata,
  buildConsentRevokedMetadata,
  consentMetadataPiiViolations,
  type AgeGroupChangedMetadataInput,
  type ChildConsentRevocationReason,
  type ConsentCorrectedMetadataInput,
} from "./childAccountCore";

type Firestore = admin.firestore.Firestore;

function assertUidOnly(metadata: Record<string, unknown>): Record<string, unknown> {
  const violations = consentMetadataPiiViolations(metadata);
  if (violations.length > 0) {
    throw new Error(
      `consent metadata must be uid-only; refused to write: ${violations.join("; ")}`
    );
  }
  return metadata;
}

export async function writeChildConsentCorrected(
  db: Firestore,
  input: ConsentCorrectedMetadataInput & {
    actorId: string;
    clientMetadata: ClientMetadata | null;
  }
): Promise<void> {
  await writeAuditLogTo(db, {
    eventType: AUDIT_PARENTAL_CONSENT_CORRECTED,
    actorId: input.actorId,
    subjectType: "user",
    subjectId: input.childUserId,
    metadata: assertUidOnly(buildConsentCorrectedMetadata(input)),
    clientMetadata: input.clientMetadata,
  });
}

/** The fields of one REVOKED record (one child, one family, one exit path). */
export interface ChildMembershipRevocationInput {
  familyId: string;
  childUserId: string;
  actorId: string;
  actorRole: string;
  method: string;
  reason: ChildConsentRevocationReason;
  clientMetadata: ClientMetadata | null;
}

/**
 * The read half of `writeChildMembershipRevocation`, for a caller that ends SEVERAL children
 * in one transaction (the family close in `familyClosing.ts`): a transaction must do every
 * read before its first write, so the reads run here and the returned function stages the
 * writes later. Single-child callers use `writeChildMembershipRevocation`.
 */
export async function prepareChildMembershipRevocation(
  db: Firestore,
  transaction: admin.firestore.Transaction,
  input: ChildMembershipRevocationInput
): Promise<() => void> {
  // Built before any write is staged: a PII violation stops the whole exit.
  const metadata = assertUidOnly(
    buildConsentRevokedMetadata({
      familyId: input.familyId,
      childUserId: input.childUserId,
      actorRole: input.actorRole,
      method: input.method,
      reason: input.reason,
    })
  );

  const privateRef = db.collection("users").doc(input.childUserId).collection("private");
  const guardianshipRef = privateRef.doc("guardianship");
  // FR-62 (C4, owner order 2026-12-05): NOT caught. A bookkeeping failure now stops the whole
  // exit and the retry finishes it; no exit lands without its record end. The member row (or
  // the family's `closing` mark, or the pending request) is still there, so the retry finds
  // this child again.
  const guardianship = await transaction.get(guardianshipRef);
  const guardianshipData = guardianship.data();
  const endsRecord =
    guardianship.exists &&
    guardianshipData?.familyId === input.familyId &&
    guardianshipData?.endedAtMillis === undefined;

  return () => {
    // FR-62: the guardianship record is ENDED here — never deleted — because this writer
    // is the one chokepoint every membership-end path already calls (FR-6). An ended
    // record still authorizes the recorded guardian's §312.6 review/deletion rights; a
    // later re-grant supersedes it wholesale (the grant transaction overwrites the doc).
    // First end wins: the record was read in this transaction, so a second exit path
    // racing this one sees the end and does not restamp the timestamp.
    if (endsRecord) {
      transaction.update(guardianshipRef, {
        endedAtMillis: Date.now(),
        endedReason: input.reason,
      });
    }

    // FR-73 / v2.1 FR-53(b): the push token dies with the consent that covered it. An FCM
    // token is a persistent identifier, so it is personal information. A revoked child is an
    // UNCONSENTED child again (the `isChildAccount` flag stays true; the family goes), and no
    // parental consent covers holding an identifier for them — so the routing doc is deleted
    // here, the server-side twin of the client's `clearFCMToken`. The client-side eligibility
    // guard (`PushTokenEligibilityPolicy`) stops the device re-registering, and
    // `firestore.rules` refuses an unconsented child's write if it tries; this is what
    // removes what already exists, on a device that may never come back online. In the same
    // write as the record end, so it is no longer best-effort: it lands with the exit or not
    // at all (a delete of a missing document succeeds).
    transaction.delete(privateRef.doc("fcm"));

    stageAuditLog(db, transaction, {
      eventType: AUDIT_PARENTAL_CONSENT_REVOKED,
      actorId: input.actorId,
      subjectType: "user",
      subjectId: input.childUserId,
      metadata,
      clientMetadata: input.clientMetadata,
    });
  };
}

/**
 * FR-6: written on every membership-exit path for a flagged child. The caller detects
 * `member.isChild` BEFORE deleting the member doc and reports the path-specific reason
 * (§8.3). The child flag itself is never touched here — it is sticky by design.
 * `clientMetadata` is null on background paths (`onAuthUserDeleted`), which is permitted.
 *
 * Owner order 2026-12-05 (L27 (b)): this no longer writes on its own. It reads the
 * guardianship record inside the caller's TRANSACTION and STAGES the record end, the push
 * token delete and the REVOKED row there. The caller stages the member-row delete and the
 * child's leave update in the same transaction, so the membership end, the record end, the
 * token delete and the REVOKED row land together or not at all. Call it after the caller's
 * own reads and before the caller's own writes (a transaction reads first).
 */
export async function writeChildMembershipRevocation(
  db: Firestore,
  transaction: admin.firestore.Transaction,
  input: ChildMembershipRevocationInput
): Promise<void> {
  const stage = await prepareChildMembershipRevocation(db, transaction, input);
  stage();
}

export async function writeChildRegistrationDeclared(
  db: Firestore,
  input: {
    childUserId: string;
    ageOutYearMonth?: number;
    clientMetadata: ClientMetadata | null;
  }
): Promise<void> {
  await writeAuditLogTo(db, {
    eventType: AUDIT_CHILD_REGISTRATION_DECLARED,
    actorId: input.childUserId,
    subjectType: "user",
    subjectId: input.childUserId,
    metadata: assertUidOnly(
      buildChildRegistrationDeclaredMetadata({
        childUserId: input.childUserId,
        ageOutYearMonth: input.ageOutYearMonth,
      })
    ),
    clientMetadata: input.clientMetadata,
  });
}

/**
 * SRS L125: stages the change-log row of a change to or from the teen group into the caller's
 * batch, so it lands only with the change it describes (owner 2026-12-05). Uid-only, checked
 * here like the consent rows; never the month. `actorId` is the deciding manager, or the
 * player for their own answer.
 */
export function stageAgeGroupChanged(
  db: Firestore,
  writer: {
    set(ref: admin.firestore.DocumentReference, data: Record<string, unknown>): unknown;
  },
  input: AgeGroupChangedMetadataInput & {
    actorId: string;
    clientMetadata: ClientMetadata | null;
  }
): void {
  stageAuditLog(db, writer, {
    eventType: AUDIT_AGE_GROUP_CHANGED,
    actorId: input.actorId,
    subjectType: "user",
    subjectId: input.memberUserId,
    metadata: assertUidOnly(buildAgeGroupChangedMetadata(input)),
    clientMetadata: input.clientMetadata,
  });
}
