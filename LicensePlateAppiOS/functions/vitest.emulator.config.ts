import { defineConfig } from "vitest/config";

// Suites that need a real Firestore (transactions at the same moment, queries, a delete inside a
// merge write): the in-memory fake cannot show those failing. Requires the Firestore emulator:
//   npm run test:emulator     (wraps `firebase emulators:exec --only firestore`)
// or, with an emulator already running on FIRESTORE_EMULATOR_HOST:
//   npx vitest run --config vitest.emulator.config.ts
export default defineConfig({
  test: {
    include: ["emulatorTests/**/*.test.ts"],
    setupFiles: ["emulatorTests/setup.ts"],
    testTimeout: 120000,
    hookTimeout: 120000,
    // One worker: every file shares the same emulator instance and project id.
    fileParallelism: false,
  },
});
