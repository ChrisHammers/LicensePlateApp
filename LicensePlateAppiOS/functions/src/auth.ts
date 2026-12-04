import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { writeAuditLog } from "./audit";
import { auditValueHash } from "./auditRedaction";
import { familyMembershipLeaveUserUpdate } from "./wasEverInFamilyUserUpdates";
import { writeChildMembershipRevocation } from "./childConsent";

const db = admin.firestore();

/**
 * Handle user deletion - inactivate family if creator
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

    const batch = db.batch();

    // COPPA FR-6: flagged children whose membership this sweep ends, per family.
    const childExits: Array<{ familyId: string; childUserId: string }> = [];

    for (const familyDoc of familiesSnapshot.docs) {
      const familyId = familyDoc.id;
      const familyData = familyDoc.data();

      // Mark family as inactive; a closed family keeps no name and no creator id
      // (owner 2026-12-04, FR-50). The audit row below hashes the name from the snapshot.
      batch.update(familyDoc.ref, {
        status: "inactive",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        name: admin.firestore.FieldValue.delete(),
        creatorId: admin.firestore.FieldValue.delete(),
      });

      // Get all members
      const membersSnapshot = await db
        .collection(`families/${familyId}/members`)
        .get();

      // Remove all members and clear activeFamilyId
      for (const memberDoc of membersSnapshot.docs) {
        const memberId = memberDoc.id;

        if (memberDoc.data()?.isChild === true) {
          childExits.push({ familyId, childUserId: memberId });
        }

        // Remove member
        batch.delete(memberDoc.ref);

        // Clear activeFamilyId if not retired general; sticky-flag for legacy members
        const userDoc = await db.collection("users").doc(memberId).get();
        const userData = userDoc.data();
        if (userData) {
          batch.update(
            db.collection("users").doc(memberId),
            familyMembershipLeaveUserUpdate({
              isRetiredGeneral: !!userData.isRetiredGeneral,
              isChild:
                memberDoc.data()?.isChild === true || userData.isChildAccount === true,
            })
          );
        }
      }

      await writeAuditLog({
        eventType: "AUDIT_FAMILY_INACTIVATED",
        actorId: userId,
        subjectType: "family",
        subjectId: familyId,
        metadata: {
          reason: "creator_deleted",
          familyNameHash: auditValueHash(familyData.name),
        },
      });
    }

    await batch.commit();

    // COPPA FR-6: background trigger, so no clientMetadata (permitted for this path).
    for (const exit of childExits) {
      await writeChildMembershipRevocation(db, {
        familyId: exit.familyId,
        childUserId: exit.childUserId,
        actorId: userId,
        actorRole: "system",
        method: "auth_user_deleted",
        reason: "auth_user_deleted",
        clientMetadata: null,
      });
    }

    console.log(
      `Inactivated ${familiesSnapshot.size} families due to creator deletion`
    );

    return null;
  });

