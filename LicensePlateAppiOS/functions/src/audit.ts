import * as admin from "firebase-admin";
import type { ClientMetadata } from "./clientMetadata";

export interface AuditLogData {
  eventType: string;
  actorId: string;
  subjectType: "user" | "family" | "invite" | "friendship" | "trip_session";
  subjectId: string;
  metadata?: Record<string, any>;
  clientMetadata?: ClientMetadata | null;
  ipHash?: string;
  deviceIdHash?: string;
}

/**
 * Write immutable audit log entry
 *
 * Rows are retained for AUDIT_LOG_RETENTION_MONTHS and then deleted by the daily job in
 * `retention.ts`, EXCEPT the consent / lifecycle event types listed in
 * AUDIT_RETENTION_EXEMPT_EVENT_TYPES (`retentionCore.ts`), which are kept forever as
 * parental-consent evidence. Add any new durable-evidence event type to that list.
 */
export async function writeAuditLog(data: AuditLogData): Promise<void> {
  await writeAuditLogTo(admin.firestore(), data);
}

/**
 * The stored shape of one audit row. Shared by `writeAuditLogTo` (its own write) and
 * `stageAuditLog` (a row that lands inside the caller's batch or transaction), so a staged
 * row and an added row carry exactly the same fields.
 */
export function auditLogRow(data: AuditLogData): Record<string, unknown> {
  const auditData: Record<string, unknown> = {
    eventType: data.eventType,
    actorId: data.actorId,
    subjectType: data.subjectType,
    subjectId: data.subjectId,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  };

  if (data.metadata && Object.keys(data.metadata).length > 0) {
    auditData.metadata = data.metadata;
  }
  if (data.clientMetadata) {
    auditData.clientMetadata = data.clientMetadata;
  }
  if (data.ipHash) {
    auditData.ipHash = data.ipHash;
  }
  if (data.deviceIdHash) {
    auditData.deviceIdHash = data.deviceIdHash;
  }
  return auditData;
}

/**
 * Same as `writeAuditLog`, but against an explicit Firestore handle so callers that are
 * unit-tested with `testSupport/fakeFirestore.ts` (child-consent lifecycle, account deletion)
 * can write audit rows without touching the real Admin SDK.
 */
export async function writeAuditLogTo(
  db: admin.firestore.Firestore,
  data: AuditLogData
): Promise<void> {
  await db.collection("audit_logs").add(auditLogRow(data));
}

/**
 * Stages one audit row (new id) into the caller's write, so the row lands only when the
 * state it describes lands (owner 2026-12-05: no row says "done" before it is true).
 */
export function stageAuditLog(
  db: admin.firestore.Firestore,
  writer: {
    set(ref: admin.firestore.DocumentReference, data: Record<string, unknown>): unknown;
  },
  data: AuditLogData
): void {
  writer.set(db.collection("audit_logs").doc(), auditLogRow(data));
}
