import { readFileSync } from "fs";
import { dirname, join } from "path";
import { fileURLToPath } from "url";
import { describe, expect, it } from "vitest";
import { CONSENT_POLICY_VERSIONS, resolveConsentPolicyVersions } from "./childAccountCore";

/**
 * SRS L133: the Privacy Policy and the Terms of Service can be replaced by a newer text
 * published in Remote Config. The app sends the dates of the texts its device shows with a
 * parent's consent; `resolveConsentPolicyVersions` decides what the record stores.
 *
 * Also held here: the app's dates of its COMPILED texts (`LegalDocumentKind.compiledVersion`)
 * equal the server's labels. The app shows a published text only when it is newer than
 * that date, and the server takes a shown date only when it is not older than its label,
 * so the two must be the same day.
 *
 * Not covered: the published documents themselves (they live in Remote Config, not in
 * this repository), and the Safe Driving text, which is no part of the consent record.
 */

const here = dirname(fileURLToPath(import.meta.url));
const PROVIDER = join(here, "../../LicensePlateApp/Services/LegalDocumentProvider.swift");

const NOW = Date.parse("2027-01-15T12:00:00Z");

describe("resolveConsentPolicyVersions", () => {
  it("keeps the server's labels when the app sends nothing usable", () => {
    for (const shown of [undefined, null, "2027-01-10", 7, [], {}, ["2027-01-10"]]) {
      expect(resolveConsentPolicyVersions(shown, NOW)).toEqual({ ...CONSENT_POLICY_VERSIONS });
    }
  });

  it("takes the date of a newer published text, one policy at a time", () => {
    expect(resolveConsentPolicyVersions({ privacyPolicy: "2027-01-10" }, NOW)).toEqual({
      ...CONSENT_POLICY_VERSIONS,
      privacyPolicy: "2027-01-10",
    });
    expect(
      resolveConsentPolicyVersions(
        { privacyPolicy: "2027-01-10", termsOfService: "2027-01-12" },
        NOW
      )
    ).toEqual({ privacyPolicy: "2027-01-10", termsOfService: "2027-01-12" });
  });

  it("takes the compiled text's own date unchanged", () => {
    expect(resolveConsentPolicyVersions({ ...CONSENT_POLICY_VERSIONS }, NOW)).toEqual({
      ...CONSENT_POLICY_VERSIONS,
    });
  });

  it("refuses a date older than the label, later than tomorrow, or not a real day", () => {
    const refused = [
      "2026-01-01", // older than the compiled text
      "2027-01-17", // the day after tomorrow
      "2027-02-30", // no such day
      "2027-1-10",
      "2027-01-10T00:00:00Z",
      "",
      20270110,
      null,
    ];
    for (const value of refused) {
      expect(
        resolveConsentPolicyVersions({ privacyPolicy: value, termsOfService: value }, NOW)
      ).toEqual({ ...CONSENT_POLICY_VERSIONS });
    }
  });

  it("allows tomorrow (the phone's day can be ahead of the server's)", () => {
    expect(resolveConsentPolicyVersions({ termsOfService: "2027-01-16" }, NOW).termsOfService).toBe(
      "2027-01-16"
    );
  });

  it("never adds a name the server does not know and never changes the constant", () => {
    const before = JSON.stringify(CONSENT_POLICY_VERSIONS);
    const resolved = resolveConsentPolicyVersions(
      { safeDriving: "2027-01-10", privacyPolicy: "2027-01-10" },
      NOW
    );
    expect(Object.keys(resolved).sort()).toEqual(["privacyPolicy", "termsOfService"]);
    expect(JSON.stringify(CONSENT_POLICY_VERSIONS)).toBe(before);
  });
});

describe("the app's compiled policy dates", () => {
  const source = readFileSync(PROVIDER, "utf8");
  const block = source.slice(
    source.indexOf("var compiledVersion: String {"),
    source.indexOf("var consentRecordKey: String? {")
  );

  it.each(Object.keys(CONSENT_POLICY_VERSIONS))("%s equals the server's label", (key) => {
    const match = block.match(new RegExp(`case \\.${key}: return "(\\d{4}-\\d{2}-\\d{2})"`));
    expect(match, `LegalDocumentKind.compiledVersion has no case .${key}`).not.toBeNull();
    expect(match![1]).toBe(CONSENT_POLICY_VERSIONS[key]);
  });
});
