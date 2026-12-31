/**
 * Runs before every emulator suite. Refuses to run without the emulator, so no suite here can
 * ever write to a real project; `admin.initializeApp` comes first because the function modules
 * call `admin.firestore()` when they load.
 */
import * as admin from "firebase-admin";

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error(
    "These suites write to Firestore. Run them with `npm run test:emulator` (FIRESTORE_EMULATOR_HOST is not set)."
  );
}
if (admin.apps.length === 0) {
  admin.initializeApp({ projectId: process.env.GCLOUD_PROJECT || "demo-rtr-emulator" });
}
