import { createHash } from "crypto";
import { describe, expect, it } from "vitest";
import {
  CONSENT_NOTICE_TEXT_HASH,
  CONSENT_NOTICE_TEXT_VERSION,
  CONSENT_TEXT_HASH,
  CONSENT_TEXT_VERSION,
} from "./childAccountCore";
import { consentNoticeTextHashInput } from "./consentNoticeStrings";

/**
 * Consent-notice-text lock (F-21 versionBump, counter 2).
 *
 * CONSENT_NOTICE_TEXT_VERSION is stamped on every consent request at creation and copied
 * into the GRANTED row as the evidence of which server notice wording the guardian was
 * sent. It covers every string in `consentNoticeStrings.ts` (en, es and fr): the whole
 * request email, the pre-button page, the endpoint's result pages, the plus notice and
 * the two rejection messages. This
 * test hashes that table and compares the hash with CONSENT_NOTICE_TEXT_HASH, so editing
 * any of it without bumping the version fails the suite.
 *
 * Unlike CONSENT_TEXT_VERSION, the client never sends or compares this version, so a bump
 * needs no app release and no force-update.
 */

describe("consent-notice-text lock (F-21)", () => {
  it("CONSENT_NOTICE_TEXT_HASH matches the live consentNoticeStrings table", () => {
    const hash = createHash("sha256").update(consentNoticeTextHashInput()).digest("hex");
    if (hash !== CONSENT_NOTICE_TEXT_HASH) {
      throw new Error(
        "The server consent notice text (consentNoticeStrings.ts) no longer matches " +
          "CONSENT_NOTICE_TEXT_HASH in childAccountCore.ts. This text is consent evidence: " +
          "if you changed it on purpose, bump CONSENT_NOTICE_TEXT_VERSION and set " +
          "CONSENT_NOTICE_TEXT_HASH to the hash below, in the SAME commit.\n" +
          `  newly computed hash: ${hash}\n` +
          `  recorded CONSENT_NOTICE_TEXT_HASH: ${CONSENT_NOTICE_TEXT_HASH}\n` +
          `  CONSENT_NOTICE_TEXT_VERSION: ${CONSENT_NOTICE_TEXT_VERSION}`
      );
    }
    expect(hash).toBe(CONSENT_NOTICE_TEXT_HASH);
  });

  it("pins the notice label and the consent text label (plain dates) with the consent text hash", () => {
    // Records made before 2026-12-20 carry the earlier names: notice-v1 (slice 2, before
    // the restatements), v2 (English restatements), v3 (es-419 and fr-CA).
    // 2026-12-20 (the owner's rule): plain dates, the day the text last changed.
    expect(CONSENT_NOTICE_TEXT_VERSION).toBe("2026-12-20");
    expect(CONSENT_TEXT_VERSION).toBe("2026-12-20");
    expect(CONSENT_TEXT_HASH).toBe(
      "02c52c828de7a83e9134b4d8a81b4f41517bf7d7b0a8045ec3452ebe2224ca70"
    );
  });
});
