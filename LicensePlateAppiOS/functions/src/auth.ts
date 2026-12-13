import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { closeFamilyInOwnerOrder, closeShapeForMethod } from "./familyClosing";

const db = admin.firestore();

/**
 * Handle user deletion - inactivate family if creator.
 *
 * Owner order 2026-12-05 (L27 (b)), one family at a time (familyClosing.ts): mark the family,
 * end each child's consent in its own single write (REVOKED `auth_user_deleted`), then one
 * write closes the family, removes every other member, clears the mark and writes
 * AUDIT_FAMILY_INACTIVATED. That row no longer lands before the close it describes. A closed
 * family keeps no name and no creator id (owner 2026-12-04, FR-50); the row hashes the name.
 *
 * A background trigger: no person is present and nothing retries it. A family that fails
 * keeps its mark (status still "active") for the next finisher; the other families still
 * close, and the trigger then reports the failure.
 */
export const onAuthUserDeleted = functions.auth
  .user()
  .onDelete(async (user) => {
    const userId = user.uid;

    // Check if user is a family creator
    const familiesSnapshot = await db
      .collection("families")
      .where("creatorId", "==", userId)
      .where("status", "==", "active")
      .get();

    const failedFamilyIds: string[] = [];
    let closedCount = 0;
    for (const familyDoc of familiesSnapshot.docs) {
      try {
        // COPPA FR-6: background trigger, so no clientMetadata (permitted for this path).
        const result = await closeFamilyInOwnerOrder(
          db,
          familyDoc.id,
          {
            reason: "creator_deleted",
            method: "auth_user_deleted",
            actorId: userId,
            actorRole: "system",
            creatorId: userId,
          },
          {
            shape: closeShapeForMethod("auth_user_deleted"),
            clientMetadata: null,
            sweepLiveTrips: false,
          }
        );
        if (result.closed) closedCount += 1;
      } catch (error) {
        failedFamilyIds.push(familyDoc.id);
        functions.logger.error("onAuthUserDeleted: family close stopped; the mark stays", {
          familyId: familyDoc.id,
          error,
        });
      }
    }

    console.log(`Inactivated ${closedCount} families due to creator deletion`);

    if (failedFamilyIds.length > 0) {
      throw new Error(
        `onAuthUserDeleted: ${failedFamilyIds.length} family close(s) stopped; marks kept`
      );
    }
    return null;
  });
