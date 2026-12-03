/**
 * FR-77 acceptance: constants ↔ NP-3 policy-text parity, pinned (the FR-83
 * consent-version test pattern). If a retention window changes in code without the
 * written policy changing — or vice versa — this fails the suite.
 *
 * Reads `RETENTION_POLICY.md` at the repo root and asserts each ENFORCED class's row
 * states the window the shipped constant enforces. Rows 11–12 were adopted-but-unbuilt
 * at first drafting and joined this test on 2026-08-30 when their jobs landed.
 */

import { describe, it, expect } from "vitest";
import { readFileSync, readdirSync } from "node:fs";
import { resolve, dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { PROVISIONAL_CHILD_REDEMPTION_WINDOW_DAYS } from "./provisionalChildAccounts";
import { REVOKED_CHILD_RETENTION_DAYS_DEFAULT } from "./revokedChildRetention";
import { INACTIVE_ACCOUNT_RETENTION_DAYS_DEFAULT } from "./inactiveAccountRetention";
import { LOCATION_PAYLOAD_RETENTION_DAYS_DEFAULT } from "./locationPayloadAging";
import * as consentRequestsCore from "./consentRequestsCore";
import {
  CONSENT_PLUS_NOTICE_DELAY_MS,
  CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS,
  CONSENT_REQUEST_TTL_MS,
} from "./consentRequestsCore";
import { PENDING_JOIN_REQUEST_TTL_DAYS } from "./pendingJoinRequestExpiry";
import { PENDING_REQUEST_IDENTITY_FIELDS } from "./familyJoinRequestIntegrity";
import {
  AUDIT_LOG_RETENTION_MONTHS,
  EXPIRED_RECORD_DELETION_GRACE_DAYS,
  PURGEABLE_EXPIRY_COLLECTIONS,
} from "./retentionCore";
import { DEVICE_TRANSFER_CODE_COLLECTION, DEVICE_TRANSFER_CODE_TTL_MS } from "./deviceTransferCore";
import { expiryFlipSpecs, expiryPasses } from "./expirationCore";

const here = dirname(fileURLToPath(import.meta.url));
const policyPath = resolve(here, "../../../RETENTION_POLICY.md");
const policy = readFileSync(policyPath, "utf8");

/** The iOS app source (rows 13–17 are enforced on the device, so their pins read Swift). */
const appRoot = resolve(here, "../../LicensePlateApp");
function appSource(relativePath: string): string {
  return readFileSync(resolve(appRoot, relativePath), "utf8");
}

/** Every Swift file under the app target, recursively. */
function allSwiftSources(): { path: string; text: string }[] {
  const out: { path: string; text: string }[] = [];
  const walk = (dir: string) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const full = join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.name.endsWith(".swift")) out.push({ path: full, text: readFileSync(full, "utf8") });
    }
  };
  walk(appRoot);
  return out;
}

/**
 * Rows 2, 4, 14 and 16 (amended / added 2026-11-18) describe code that exists only once the
 * pending R5 + E2b server slice, the R6 client slice and the F-62 S1 sanitizer have landed.
 * A build without them must FAIL here, loudly, rather than publish a policy it does not keep.
 */
const NOT_IN_THIS_BUILD =
  "the 2026-11-18 retention rows describe a pending change that is not in this build — land it before publishing the policy";

/** The schedule-table row whose data-class label contains `label`. */
function scheduleRow(label: string): string {
  const row = policy
    .split("\n")
    .find((line) => line.startsWith("|") && line.includes(label));
  expect(row, `RETENTION_POLICY.md must have a schedule row for "${label}"`).toBeDefined();
  return row as string;
}

describe("NP-3 ↔ code parity (FR-77 acceptance)", () => {
  it("redemption-window backstop states the shipped 7-day window", () => {
    expect(PROVISIONAL_CHILD_REDEMPTION_WINDOW_DAYS).toBe(7);
    expect(scheduleRow("Redemption-window child accounts")).toContain(
      `**${PROVISIONAL_CHILD_REDEMPTION_WINDOW_DAYS}-day**`
    );
  });

  it("consent requests state the shipped 72-hour TTL", () => {
    const ttlHours = CONSENT_REQUEST_TTL_MS / (60 * 60 * 1000);
    expect(ttlHours).toBe(72);
    expect(scheduleRow("Consent requests")).toContain(`**${ttlHours} hours**`);
  });

  it("revoked-child retention states the OD-3 twelve months, enforced as 365 days", () => {
    // The policy speaks months; the sweep counts days. 12 months ⇔ 365 days is the
    // recorded equivalence — a change to either side must touch both.
    expect(REVOKED_CHILD_RETENTION_DAYS_DEFAULT).toBe(365);
    expect(scheduleRow("Revoked-but-retained child accounts")).toContain("**12 months**");
  });

  it("inactive-account retention states the OD-3 thirty-six months, enforced as 1095 days", () => {
    // The policy speaks months; the sweep counts days. 36 months ⇔ 1095 days is the
    // recorded equivalence — a change to either side must touch both.
    expect(INACTIVE_ACCOUNT_RETENTION_DAYS_DEFAULT).toBe(1095);
    const row = scheduleRow("Inactive accounts");
    expect(row).toContain("**36 months**");
    // ALL AGES is the load-bearing half of the OD-3 ruling; a child-only carve-out added to
    // the code without amending this sentence is exactly the drift this test exists to catch.
    expect(row).toContain("all ages");
    // The row must keep naming the job that actually enforces it.
    expect(row).toContain("purgeInactiveAccounts");
    expect(row).toContain("ENFORCED");
  });

  it("location-payload aging states the OD-3 thirty-six months, enforced as 1095 days", () => {
    expect(LOCATION_PAYLOAD_RETENTION_DAYS_DEFAULT).toBe(1095);
    const row = scheduleRow("Location payloads on ended-trip events");
    expect(row).toContain("**36 months**");
    // The FR-77 constraint, stated in the policy as well as pinned in the job's own tests.
    expect(row).toContain("gameplay bookkeeping untouched");
    expect(row).toContain("ageEndedTripLocationPayloads");
    expect(row).toContain("ENFORCED");
  });

  it("on-device route points state the v4 OD-12 thirty-six months, enforced by the app as 1095 days", () => {
    // Row 13 (FR-105, added 2026-11-17) is enforced on the device, not by a job here, so the
    // constant lives in Swift. Read it from the app source and hold it to the server's
    // ended-trip location window it mirrors ("like server") and to the policy text. The iOS
    // suite pins the same row from its side (LocalRouteRetentionServiceTests).
    const swiftSource = readFileSync(
      resolve(
        dirname(fileURLToPath(import.meta.url)),
        "../../LicensePlateApp/Services/LocalRouteRetentionService.swift"
      ),
      "utf8"
    );
    const match = swiftSource.match(/static let routePointRetentionDaysDefault = (\d+)/);
    expect(match, "LocalRouteRetentionService.swift must declare routePointRetentionDaysDefault").not.toBeNull();
    const clientDays = Number((match as RegExpMatchArray)[1]);
    expect(clientDays).toBe(1095);
    expect(clientDays).toBe(LOCATION_PAYLOAD_RETENTION_DAYS_DEFAULT);
    const row = scheduleRow("On-device trip route points");
    expect(row).toContain("**36 months**");
    expect(row).toContain("never sent to our servers");
    expect(row).toContain("LocalRouteRetentionService");
    expect(row).toContain("LocalUserDataPurgeService");
    expect(row).toContain("ENFORCED");
  });

  it("invite/share-code grace states the shipped 30 days", () => {
    expect(EXPIRED_RECORD_DELETION_GRACE_DAYS).toBe(30);
    expect(scheduleRow("Invites and share codes")).toContain(
      `**${EXPIRED_RECORD_DELETION_GRACE_DAYS} days**`
    );
  });

  it("device transfer codes are deleted when used, when replaced, and by the 5-minute job once expired (row 4, owner 2026-12-03)", () => {
    // The nightly 30-day purge stays as a safety net.
    expect(PURGEABLE_EXPIRY_COLLECTIONS).toContain(DEVICE_TRANSFER_CODE_COLLECTION);
    // The 5-minute job deletes them instead of flipping them.
    expect(expiryFlipSpecs(0).map((spec) => spec.name)).not.toContain(DEVICE_TRANSFER_CODE_COLLECTION);
    const passes = expiryPasses({} as never, { cutoff: 0, nowMillis: 0 }).map((pass) => pass.name);
    expect(passes).toContain(DEVICE_TRANSFER_CODE_COLLECTION);
    // The claim and a new code delete rows (source pinned: the callable tests mock Firestore).
    const source = readFileSync(resolve(here, "deviceTransfer.ts"), "utf8");
    expect(source).toContain("tx.delete(codeRef);");
    expect(source).toContain("await doc.ref.delete();");

    const row = scheduleRow("Invites and share codes");
    expect(row).toContain("**device transfer codes**");
    expect(row).toContain("a used code is deleted, so the row never holds the account that used it");
    expect(row).not.toContain("once used, the account id of the device that used it");
    expect(row).toContain(
      "Device transfer codes: deleted when the code is used, when a new code for the same child replaces it, and by the 5-minute job once it has expired"
    );
    expect(row).toContain(
      `the nightly job that deletes expired invites and codes **${EXPIRED_RECORD_DELETION_GRACE_DAYS} days** after expiry stays as a safety net`
    );
    expect(row).not.toContain("Device transfer codes: status-flipped at expiry");
    expect(row).toContain("`expireInvitesAndCodes` (every 5 minutes; deletes expired codes)");
    expect(row).toContain("`purgeExpiredInvitesAndCodes` (nightly; safety net)");
    const ttlMinutes = DEVICE_TRANSFER_CODE_TTL_MS / (60 * 1000);
    expect(ttlMinutes).toBe(15);
    expect(row).toContain(`a code expires **${ttlMinutes} minutes** after it is made`);
    expect(policy).toContain(
      'Row 4 amended 2026-12-03 (owner: "Delete when used or expired."): a device transfer code is deleted when it is used, when a new code replaces it, and by the 5-minute job once it expires.'
    );
  });

  it("device transfer codes that name a deleted account are deleted with it (row 4, owner 2026-12-03)", async () => {
    const row = scheduleRow("Invites and share codes");
    expect(row).toContain(
      "When an account is deleted, every device transfer code that names it (as the child or as the parent who made it) is deleted at once"
    );
    // A used code is always deleted, also when the account that used it is kept.
    expect(row).toContain("The code it used is deleted all the same, like every used code");
    expect(row).not.toContain("follows the 30-day deletion above");
    expect(row).not.toContain("they are not deleted when an account is deleted");
    // The shared reason ("so the UI can show the outcome") is untrue for transfer codes.
    expect(row).toContain("so the row has no use once the code is used or expires");
    expect(row).toContain("`deleteDeviceTransferCodesForDeletedUser`");
    const retention = (await import("./deviceTransferRetention")) as Record<string, unknown>;
    expect(typeof retention.deleteDeviceTransferCodesForDeletedUser).toBe("function");
  });

  it("general audit-log retention states the shipped 12 months", () => {
    expect(AUDIT_LOG_RETENTION_MONTHS).toBe(12);
    expect(scheduleRow("Audit logs (general)")).toContain(
      `**${AUDIT_LOG_RETENTION_MONTHS} months**`
    );
  });

  it("the consent-evidence exemption is stated with its rationale", () => {
    const row = scheduleRow("Consent and lifecycle audit records");
    expect(row).toContain("Exempt from purging");
    expect(row).toContain("proof of compliance");
  });

  // ---- 2026-11-18 rows (owner decisions R1a–R8). Vendor windows (rows 14, 15, 18, 19, 21,
  // 22) and the 12 months of the waitlist (row 20) and support correspondence (row 23, added
  // 2026-11-19) have no constant here and are not pinned, exactly like row 10's GA4 window.

  it("consent requests state the follow-up notice delay and its send-attempt bound (row 2)", () => {
    const delayHours = CONSENT_PLUS_NOTICE_DELAY_MS / (60 * 60 * 1000);
    expect(delayHours).toBe(24);
    expect(CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS).toBe(24);
    const row = scheduleRow("Consent requests");
    expect(row).toContain(`at least **${delayHours} hours** after the confirmation`);
    expect(row).toContain(`after ${CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS} failed sending attempts`);
  });

  it("R5: a finished consent request keeps no name, address or account id and is deleted at link expiry (row 2)", () => {
    const core = consentRequestsCore as unknown as Record<string, unknown>;
    const tombstoneKeys = core.CONSENT_REQUEST_TOMBSTONE_KEYS as readonly string[] | undefined;
    const action = core.consentRequestRetentionAction as
      | ((data: Record<string, unknown>, nowMillis: number) => string)
      | undefined;
    expect(tombstoneKeys, `CONSENT_REQUEST_TOMBSTONE_KEYS missing: ${NOT_IN_THIS_BUILD} (R5)`).toBeDefined();
    expect(action, `consentRequestRetentionAction missing: ${NOT_IN_THIS_BUILD} (R5)`).toBeTypeOf("function");

    for (const identifying of [
      "guardianEmail",
      "guardianUid",
      "childUserId",
      "childUserName",
      "noticeFamilyName",
      "familyId",
      "joinRequestId",
    ]) {
      expect(tombstoneKeys).not.toContain(identifying);
    }
    const now = 1_000_000_000_000;
    const decide = action as (data: Record<string, unknown>, nowMillis: number) => string;
    // Replaced (superseded) and lapsed requests are deleted outright.
    expect(decide({ status: "superseded" }, now)).toBe("delete");
    expect(decide({ status: "expired" }, now)).toBe("delete");
    // A confirmed request stays whole until its follow-up notice is done…
    expect(decide({ status: "confirmed", expiresAtMillis: now + 1 }, now)).toBe("keep");
    // …is then stripped while its link could still be opened…
    expect(
      decide({ status: "confirmed", plusNoticeSentAtMillis: now, expiresAtMillis: now + 1, guardianEmail: "x" }, now)
    ).toBe("strip");
    // …and deleted once the link would have expired.
    expect(decide({ status: "confirmed", plusNoticeSentAtMillis: now, expiresAtMillis: now }, now)).toBe("delete");

    const row = scheduleRow("Consent requests");
    expect(row).toContain("no name, email address or account id");
    expect(row).toContain("purgeFinishedConsentRequests");
    expect(row).toContain("retireConsentRequestsForDeletedUser");
    expect(row).toContain("ENFORCED");
  });

  it("join requests state the 7-day unanswered window, the identity removal and deletion with the requester's account (row 4)", async () => {
    expect(PENDING_JOIN_REQUEST_TTL_DAYS).toBe(7);
    expect([...PENDING_REQUEST_IDENTITY_FIELDS]).toEqual(["userName", "avatarId"]);
    const row = scheduleRow("Invites and share codes");
    expect(row).toContain(`expired after **${PENDING_JOIN_REQUEST_TTL_DAYS} days** unanswered`);
    expect(row).toContain("username and avatar");
    // Account deletion deletes every row the account made, whatever its status (R9 / FR-50).
    expect(row).toContain(
      "Every join request a person made, decided or still waiting, is deleted outright when their account is deleted"
    );
    expect(row).toContain("admissionRequestRetention.ts");
    // R9 (2026-11-19, "fix later"): the open item stays visible until a time-based deletion is
    // decided and built, and Principle 1 names the same exception.
    expect(row).toContain("no deletion schedule yet");
    expect(policy).toContain("with no deletion schedule yet, until the requester's account is\n   deleted");
    expect(policy).not.toContain("still waiting for an answer");

    // The account-deletion half lives in a module the pending server slice adds. Imported
    // by a computed path so this file still compiles in a tree without it. The exported name
    // of the account-deletion step is pinned below.
    const modulePath = "./admissionRequestRetention";
    let retention: Record<string, unknown> | null = null;
    try {
      retention = (await import(/* @vite-ignore */ modulePath)) as Record<string, unknown>;
    } catch {
      retention = null;
    }
    expect(retention, `admissionRequestRetention.ts missing: ${NOT_IN_THIS_BUILD} (E2b / R5 / R9)`).not.toBeNull();
    expect(typeof retention?.retireJoinRequestRowsForDeletedUser).toBe("function");
  });

  it("rows 22 and 23 state the owner's 2026-11-19 facts; no deletion-retry limit is stated (E3a)", () => {
    const hostRow = scheduleRow("Website host request logs");
    expect(hostRow).toContain("Hobby plan");
    expect(hostRow).toContain("**1 hour**");
    expect(hostRow).not.toContain("[Plan to be confirmed");
    const supportRow = scheduleRow("Support correspondence");
    expect(supportRow).toContain("**12 months** after the request is closed");
    expect(supportRow).toContain("deleted by hand");
    expect(supportRow).toContain("Manual (owner's duty; no job)");
    // E3a: the delete-retry right keeps today's behaviour, so the policy states no bound on it.
    expect(policy).not.toMatch(/retry/i);
  });

  it("crash reports state the 2026-11-18 posture and the error-text scrub the app applies (row 14)", () => {
    const row = scheduleRow("Crash reports (Firebase Crashlytics)");
    expect(row).toContain("**90 days**");
    expect(row).toContain("**starts** removing");
    expect(row).toContain("before a parent consents");
    expect(row).toContain("We attach no account id");
    const source = appSource("Services/CrashReportingService.swift");
    expect(
      source.includes("EgressTextSanitizer.sanitizedError"),
      `CrashReportingService does not scrub error text: ${NOT_IN_THIS_BUILD} (F-62 S1)`
    ).toBe(true);
    // No account id, custom values or free-form log lines reach Crashlytics.
    for (const call of ["setUserID", "setCustomValue", "setCustomKeysAndValues"]) {
      const offenders = allSwiftSources().filter((file) => file.text.includes(`.${call}(`));
      expect(offenders.map((file) => file.path), `Crashlytics ${call} would falsify row 14`).toEqual([]);
    }
    // Only the wrapper talks to Crashlytics, and its one call is the scrubbed `record(error:)`:
    // a Crashlytics `.log(` line (unscrubbed free text) or a stored reference would falsify row 14.
    const crashlyticsCallers = allSwiftSources().filter((file) => file.text.includes("Crashlytics.crashlytics()"));
    expect(crashlyticsCallers.map((file) => file.path.split("/").pop())).toEqual(["CrashReportingService.swift"]);
    const crashlyticsUses = source.match(/Crashlytics\.crashlytics\(\)[^\n]*/g) ?? [];
    expect(crashlyticsUses.length).toBe(1);
    expect(crashlyticsUses[0]).toMatch(/^Crashlytics\.crashlytics\(\)\.record\(error: outgoing\.error/);
  });

  it("the installation identifier is a stated exception, true only while the app never deletes it (row 15)", () => {
    // Bold label: row 14 also mentions the identifier in passing.
    const row = scheduleRow("| **Firebase installation identifier**");
    expect(row).toContain("Exception to Principle 1");
    expect(row).toContain("**The app does not make that call**");
    expect(policy).toContain("the Firebase installation identifier (row 15) is\n   kept by Google until the app deletes it");
    // If the app starts deleting the installation, the row (and Principle 1) must change.
    // Any direct use of the Installations API (a stored reference included) fails here, not
    // only an inline `.delete` chain: today the app never touches it at all.
    const offenders = allSwiftSources().filter((file) =>
      /Installations\.installations\(|import\s+FirebaseInstallations/.test(file.text)
    );
    expect(offenders.map((file) => file.path), "the app now deletes its Firebase installation; rewrite row 15").toEqual([]);
  });

  it("push tokens: the player's sign-outs and account changes release the stored token; the app's own detach cancels only the phone's token (row 16)", () => {
    const row = scheduleRow("Push notification tokens");
    expect(row).toContain("At every sign-out the player makes");
    expect(row).toContain("When the app itself drops a guest identity");
    expect(row).toContain("only after a parent has consented");
    expect(row).toContain("**36 months**");
    expect(row).toContain("PushTokenSessionEndPolicy");
    expect(row).toContain("writeChildMembershipRevocation");
    expect(row).toContain("ENFORCED");
    const source = appSource("Services/FirebaseMessagingService.swift");
    expect(source).toContain("enum PushTokenEligibilityPolicy");
    expect(
      source.includes("enum PushTokenSessionEndPolicy") && source.includes("func releaseTokenForEndingSession("),
      `the push-token release on every sign-out is missing: ${NOT_IN_THIS_BUILD} (R6)`
    ).toBe(true);

    // The call sites, not just the symbols: both player sign-outs and the session swap every
    // sign-in runs through release the stored token; the local detach cancels only the
    // phone's token, which is what the row says.
    const auth = appSource("Services/FirebaseAuthService.swift");
    const body = (signature: string): string => {
      const start = auth.indexOf(signature);
      expect(start, `FirebaseAuthService must declare ${signature}`).toBeGreaterThanOrEqual(0);
      const rest = auth.slice(start + signature.length);
      const next = rest.search(/\n    (?:private |fileprivate )?func /);
      return next < 0 ? rest : rest.slice(0, next);
    };
    for (const signature of [
      "func signOut() async throws",
      "func hardSignOutAndResetToGuest() async throws",
      "private func replacingSession<T>(",
    ]) {
      expect(
        body(signature).includes("releasePushTokenBeforeSessionChange("),
        `${signature} does not release the push token: ${NOT_IN_THIS_BUILD} (R6)`
      ).toBe(true);
    }
    const detach = body("private func detachAnonymousIdentityLocally(");
    expect(
      detach.includes("releaseDeviceTokenForDetachedIdentity()"),
      `the local detach does not cancel the phone's token: ${NOT_IN_THIS_BUILD} (R6)`
    ).toBe(true);
    // If the detach starts deleting the stored copy too, the row's carve-out can be dropped.
    expect(detach).not.toContain("releasePushTokenBeforeSessionChange(");
    // Every Auth sign-in is wrapped by `replacingSession` (a new bare call would skip R6).
    const lines = auth.split("\n");
    const signIns = lines
      .map((line, index) => ({ line, index }))
      .filter(({ line }) => /auth\.signIn(?:Anonymously)?\(/.test(line));
    expect(signIns.length).toBeGreaterThan(0);
    for (const { line, index } of signIns) {
      const opener = lines.slice(Math.max(0, index - 3), index).join("\n");
      expect(opener.includes("replacingSession"), `sign-in outside replacingSession: ${line.trim()}`).toBe(true);
    }
  });

  it("voice input is on-device only (row 17)", () => {
    const row = scheduleRow("Voice input (on-device speech recognition)");
    expect(row).toContain("**on the device only**");
    expect(row).toContain("requiresOnDeviceRecognition = true");
    const source = appSource("Services/SpeechRecognizer.swift");
    expect(source).toContain("requiresOnDeviceRecognition = true");
    expect(source).toContain("guard supportsOnDeviceRecognition else { return .onDeviceUnavailable }");
  });

  it("never-consented children: 'no data on our servers', with Google's copies named", () => {
    expect(policy).not.toContain("no server-side data at\nall");
    expect(policy).toContain("**no data on our servers**");
    expect(policy).toContain("crash reports (row 14) and the Firebase installation\nidentifier (row 15)");
  });
});
