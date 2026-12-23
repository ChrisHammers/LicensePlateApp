/**
 * FR-59/FR-59.1 email_plus — the consent-request lifecycle, end to end against the real
 * callables and the real confirmation transaction (§3.1.2 steps 1–3 + the expiry sweep).
 *
 * The properties a reviewer has to trust:
 *  1. APPROVE DOES NOT ADMIT. The captain's tap opens a guardian confirmation; no
 *     membership, no activeFamilyId, no consent record exists until the link is clicked.
 *  2. THE LINK IS SINGLE-USE AND HASHED. The stored document never holds a usable
 *     credential once the email is claimed; a wrong nonce is refused uniformly.
 *  3. FR-64 ATOMICITY. Consent record + guardianship + membership + activeFamilyId
 *     commit together — and REFUSE together when FR-110's marker is missing.
 *  4. THE DELETION TRAP IS CLOSED. An awaiting-guardian child is invisible to the FR-77
 *     sweep, and a second redemption dedupes against the awaiting row.
 *  5. EXPIRY IS REFUSAL BY SILENCE. The sweep retires the row, purges the guardian's
 *     email, and deletes the never-consented account inline.
 *  6. THE PLUS NOTICE COMPLETES THE METHOD. ≥24h after confirmation a second notice
 *     with the revocation path goes to the SAME address that confirmed — and only
 *     that send (or abandonment, or expiry) purges the address.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({
  db: undefined as any,
  deletedAuthUsers: [] as string[],
  sentPushes: [] as Array<Record<string, any>>,
  sentEmails: [] as Array<Record<string, any>>,
  // L96 (owner 2026-12-16): every call of the failure log step, with its arguments.
  founderLogCalls: [] as unknown[][],
}));

// L96: the real log step, watched (functions.logger cannot be spied).
vi.mock("./founderAtConsentFailures", async (importOriginal) => {
  const original = await importOriginal<typeof import("./founderAtConsentFailures")>();
  return {
    ...original,
    logFounderDecisionFailedAtConsent: (
      ...args: Parameters<typeof original.logFounderDecisionFailedAtConsent>
    ) => {
      holder.founderLogCalls.push(args);
      return original.logFounderDecisionFailedAtConsent(...args);
    },
  };
});

// The onCreate trigger's provider call: captured, never sent.
vi.mock("./utils/email", () => ({
  sendTransactionalEmail: async (params: Record<string, any>) => {
    holder.sentEmails.push(params);
    return { providerMessageId: "msg_test" };
  },
}));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
    arrayUnion: (...values: unknown[]) => ({ __arrayUnion__: values }),
    increment: (n: number) => ({ __increment__: n }),
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  const auth: any = () => ({
    deleteUser: async (uid: string) => {
      holder.deletedAuthUsers.push(uid);
    },
  });
  const messaging: any = () => ({
    send: async (message: Record<string, any>) => {
      holder.sentPushes.push(message);
      return "sent";
    },
  });
  return { default: { firestore, auth, messaging }, firestore, auth, messaging };
});

import { FakeDocumentRef, type FakeFirestore } from "./testSupport/fakeFirestore";
import { FOUNDER_CONSENT_FAILURES_COLLECTION } from "./founderAtConsentFailures";
import {
  approveFamilyJoinRequest_CaptainStep,
  createFamily,
  respondToFamilyInvite_UserStep,
} from "./family";
import { createShareCode, redeemShareCode } from "./shareCodes";
import {
  claimConsentRequestEmail,
  commitGuardianConfirmation,
  consentRequestEvidenceMatches,
  createConsentRequestForApproval,
  createMemberFlagConsentRequest,
  confirmationFailurePage,
  confirmParentalConsent,
  deliverConsentPlusNotices,
  consentConfirmedPage,
  consentEndpointPage,
  onConsentRequestCreatedSendEmail,
  reconcileConsentRecords,
  sendDueConsentPlusNotices,
  sweepExpiredConsentRequests,
  type ConfirmableRequest,
} from "./consentRequests";
import {
  CONSENT_PLUS_NOTICE_DELAY_MS,
  CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS,
  CONSENT_PLUS_NOTICE_OVERDUE_MS,
  CONSENT_REQUESTS_COLLECTION,
  CONSENT_REQUEST_TTL_MS,
  JOIN_REQUEST_AWAITING_GUARDIAN_STATUS,
  buildConsentInterstitialPage,
  buildConsentPlusNoticeEmailContent,
  buildConsentRequestEmailContent,
  consentEndpointAction,
  decideConsentConfirmation,
  escapeHtml,
  escapeHtmlText,
  formatConsentToken,
  hashConsentNonce,
  buildConsentRequestTombstone,
  consentRequestRetentionAction,
  isPlusNoticeDue,
  isValidAgeOutYearMonth,
  parseConsentToken,
  resolvePlusNoticeDelayMillis,
} from "./consentRequestsCore";
import {
  finishConsentRequest,
  purgeFinishedConsentRequests,
  retireConsentRequestsForDeletedUser,
} from "./admissionRequestRetention";
import { executeAccountDeletionForUser } from "./accountDeletion";
import { NOTICE_DECK } from "./testSupport/consentNoticeDeck";
import { CONSENT_NOTICE_STRINGS } from "./consentNoticeStrings";
import { readFileSync } from "fs";
import { join } from "path";
import {
  confirmGuardianConsent,
  findLiveConsentRequest,
  LAUNCH_CONSENT_PAYLOAD,
} from "./testSupport/consentTestHelpers";
import {
  AFFIRMATION_VERSION,
  CONSENT_NOTICE_TEXT_VERSION,
  CONSENT_POLICY_VERSIONS,
  CONSENT_TEXT_VERSION,
  buildScopeVector,
} from "./childAccountCore";

/** The evidence a slice-2 request carries (F-21), as stored at creation. */
function launchEvidence(): Record<string, unknown> {
  return {
    scopeVector: buildScopeVector(["core"]),
    consentTextVersion: CONSENT_TEXT_VERSION,
    noticeTextVersion: CONSENT_NOTICE_TEXT_VERSION,
    policyVersions: { ...CONSENT_POLICY_VERSIONS },
  };
}

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

/** R5: the exact key set of a confirmed request stripped after its plus notice sent. */
const CONFIRMED_SENT_TOMBSTONE_KEYS = [
  "attempts",
  "confirmedAtMillis",
  "expiresAtMillis",
  "kind",
  "nonceHash",
  "noticeLanguage",
  "plusNoticeSentAtMillis",
  "requestedAtMillis",
  "status",
  "strippedAtMillis",
].sort();

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function context(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "password" } } } };
}

const run = {
  createFamily: (uid: string, name: string) =>
    (createFamily as unknown as Runnable).run({ name }, context(uid)) as Promise<{
      familyId: string;
    }>,
  createShareCode: (uid: string, familyId: string) =>
    (createShareCode as unknown as Runnable).run(
      { type: "family", familyId },
      context(uid)
    ) as Promise<{ codeId: string; code: string }>,
  redeemShareCode: (uid: string, code: string) =>
    (redeemShareCode as unknown as Runnable).run(
      { code, expectedType: "family" },
      context(uid)
    ) as Promise<{ inviteId: string }>,
  acceptInvite: (uid: string, inviteId: string) =>
    (respondToFamilyInvite_UserStep as unknown as Runnable).run(
      { inviteId, response: "accept" },
      context(uid)
    ),
  approve: (uid: string, payload: Record<string, unknown>) =>
    (approveFamilyJoinRequest_CaptainStep as unknown as Runnable).run(
      { response: "approve", ...payload },
      context(uid)
    ),
  decline: (uid: string, payload: Record<string, unknown>) =>
    (approveFamilyJoinRequest_CaptainStep as unknown as Runnable).run(
      { response: "decline", ...payload },
      context(uid)
    ),
};

const CHILD_APPROVAL = {
  isChild: true,
  consentAcknowledged: true,
  guardianAffirmed: true,
  ...LAUNCH_CONSENT_PAYLOAD,
};

async function childAwaiting(): Promise<{ familyId: string; requestId: string }> {
  const { familyId } = await run.createFamily("captain", "Hammers");
  const { code } = await run.createShareCode("captain", familyId);
  const { inviteId } = await run.redeemShareCode("kid", code);
  await run.acceptInvite("kid", inviteId);
  const rows = [...db().store.entries()].filter(
    ([path, data]) =>
      path.startsWith(`families/${familyId}/pending/`) && data.status === "pending"
  );
  expect(rows).toHaveLength(1);
  const requestId = rows[0][0].split("/").pop()!;
  await run.approve("captain", { familyId, requestId, ...CHILD_APPROVAL });
  return { familyId, requestId };
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  holder.deletedAuthUsers.length = 0;
  holder.sentPushes.length = 0;
  holder.sentEmails.length = 0;
  holder.founderLogCalls.length = 0;

  db().seed("users/captain", { userName: "Captain" });
  db().seed("users/captain/private/contact", { email: "captain@example.com" });
  db().seed("users/kid", {
    userName: "Speedy",
    avatarId: "scout_otter",
    isChildAccount: true,
    childDeclaredAt: Date.now(),
    ageOutYearMonth: 203703,
  });
});

// ---------------------------------------------------------------------------
// 1. Approve opens a confirmation; it does not admit
// ---------------------------------------------------------------------------

describe("FR-59.1: approve creates the consent request and admits nobody", () => {
  it("row → awaiting_guardian; no membership, no activeFamilyId, no consent audit row", async () => {
    const { familyId, requestId } = await childAwaiting();

    expect(
      db().store.get(`families/${familyId}/pending/${requestId}`)?.status
    ).toBe(JOIN_REQUEST_AWAITING_GUARDIAN_STATUS);
    expect(db().store.get(`families/${familyId}/members/kid`)).toBeUndefined();
    expect(db().store.get("users/kid")?.activeFamilyId).toBeUndefined();
    const consentRows = [...db().store.entries()].filter(
      ([path, data]) =>
        path.startsWith("audit_logs/") &&
        data.eventType === "AUDIT_PARENTAL_CONSENT_GRANTED"
    );
    expect(consentRows).toHaveLength(0);
  });

  it("stores the nonce HASHED, with the raw copy only in the transient email field", async () => {
    const { familyId } = await childAwaiting();
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;

    const raw = found.data.pendingLinkNonce as string;
    const stored = found.data.nonceHash as string;
    expect(raw).toMatch(/^[a-f0-9]{32}$/);
    expect(stored).not.toBe(raw);
    expect(stored).toBe(hashConsentNonce(raw));
    // The guardian's email lives on the server-only doc, §312.5(c)(1).
    expect(found.data.guardianEmail).toBe("captain@example.com");
  });

  it("re-approve reuses the live request — one request, no second email nonce", async () => {
    const { familyId, requestId } = await childAwaiting();
    const first = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;

    await expect(
      run.approve("captain", { familyId, requestId, ...CHILD_APPROVAL })
    ).resolves.toMatchObject({ success: true, awaitingGuardianConfirmation: true });

    const requests = [...db().store.entries()].filter(([path]) =>
      path.startsWith(`${CONSENT_REQUESTS_COLLECTION}/`)
    );
    expect(requests).toHaveLength(1);
    expect(findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!.requestId).toBe(
      first.requestId
    );
  });

  it("a captain with no resolvable email is refused before any state changes", async () => {
    db().seed("users/captain2", { userName: "NoMail" });
    const { familyId } = await run.createFamily("captain2", "Mailless");
    const { code } = await run.createShareCode("captain2", familyId);
    const { inviteId } = await run.redeemShareCode("kid", code);
    await run.acceptInvite("kid", inviteId);
    const rows = [...db().store.entries()].filter(
      ([path, data]) =>
        path.startsWith(`families/${familyId}/pending/`) && data.status === "pending"
    );
    const requestId = rows[0][0].split("/").pop()!;

    await expect(
      run.approve("captain2", { familyId, requestId, ...CHILD_APPROVAL })
    ).rejects.toMatchObject({ code: "failed-precondition" });
    expect(
      db().store.get(`families/${familyId}/pending/${requestId}`)?.status
    ).toBe("pending");
  });
});

// ---------------------------------------------------------------------------
// 2. The confirmation transaction (FR-64) and its refusals
// ---------------------------------------------------------------------------

describe("FR-64: the guardian's click commits everything together", () => {
  it("membership + activeFamilyId + guardianship + level-1 consent record, one commit", async () => {
    const { familyId, requestId } = await childAwaiting();

    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
    expect(outcome.committed).toBe(true);

    expect(db().store.get(`families/${familyId}/members/kid`)?.isChild).toBe(true);
    expect(db().store.get("users/kid")?.activeFamilyId).toBe(familyId);
    expect(db().store.get("users/kid")?.wasEverInFamily).toBe(true);
    expect(
      db().store.get(`families/${familyId}/pending/${requestId}`)?.status
    ).toBe("approved");

    // FR-62 groundwork: the durable guardianship record.
    expect(db().store.get("users/kid/private/guardianship")).toMatchObject({
      guardianUid: "captain",
      familyId,
      method: "email_plus",
      assuranceLevel: 1,
    });

    // The consent audit row, written INSIDE the transaction, carrying FR-108's level
    // and FR-110's marker.
    const consentRows = [...db().store.entries()].filter(
      ([path, data]) =>
        path.startsWith("audit_logs/") &&
        data.eventType === "AUDIT_PARENTAL_CONSENT_GRANTED"
    );
    expect(consentRows).toHaveLength(1);
    expect(consentRows[0][1].metadata).toMatchObject({
      childUserId: "kid",
      method: "email_plus",
      assuranceLevel: 1,
      ageOutYearMonth: 203703,
      guardianAffirmed: true,
    });

    // §312.5(c)(1): the guardian's email SURVIVES confirmation — the method's ≥24h
    // plus notice must reach the same address that confirmed, so the purpose is not
    // served until that notice sends. The plus-notice suite pins the purge.
    const request = [...db().store.entries()].find(([path]) =>
      path.startsWith(`${CONSENT_REQUESTS_COLLECTION}/`)
    )!;
    expect(request[1].status).toBe("confirmed");
    expect(request[1].guardianEmail).toBe("captain@example.com");
  });

  it("confirmation notifies the GUARDIAN's device — the admission happened out-of-band", async () => {
    // Owner device pass 2026-08-27: the click happens in a mail client, so no callable
    // return refreshes the captain UI. The push is the refresh trigger.
    db().seed("users/captain/private/fcm", { token: "captain-device-token" });
    const { familyId } = await childAwaiting();

    expect(
      (await confirmGuardianConsent(db(), { familyId, childUserId: "kid" })).committed
    ).toBe(true);

    const guardianPushes = holder.sentPushes.filter(
      (m) => m.data?.type === "family_consent_confirmed"
    );
    expect(guardianPushes).toHaveLength(1);
    expect(guardianPushes[0].token).toBe("captain-device-token");
    expect(guardianPushes[0].data.familyId).toBe(familyId);
    expect(guardianPushes[0].data.deepLink).toBe(`roadtrip-royale://family/${familyId}`);
    // Name-free by design: the child's username stays off the push channel.
    expect(JSON.stringify(guardianPushes[0])).not.toContain("Speedy");
  });

  it("AGEOUT FR-110(b): a child doc without the marker refuses to commit — nothing admits", async () => {
    db().seed("users/kid", {
      userName: "Speedy",
      avatarId: "scout_otter",
      isChildAccount: true,
      childDeclaredAt: Date.now(),
      // no ageOutYearMonth — the pre-F-14b install shape
    });
    const { familyId } = await childAwaiting();

    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
    expect(outcome).toMatchObject({ committed: false, reason: "missing_age_out_marker" });
    expect(db().store.get(`families/${familyId}/members/kid`)).toBeUndefined();
    expect(db().store.get("users/kid")?.activeFamilyId).toBeUndefined();
  });

  // The remaining `committed: false` reasons (2026-09-07 audit, alongside the confirmation
  // page copy fix): each is reached only once the request itself is still `pending` (the
  // endpoint's own gate already required that), so every one of these describes a state that
  // changed OUT from under an otherwise-live link — never something a retry can fix.

  it("child_gone: the child's account was deleted between approval and the guardian's click", async () => {
    const { familyId } = await childAwaiting();
    db().store.delete("users/kid");

    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
    expect(outcome).toMatchObject({ committed: false, reason: "child_gone" });
  });

  it("other_family: the child joined a different family before this guardian confirmed", async () => {
    const { familyId } = await childAwaiting();
    db().store.set("users/kid", {
      ...db().store.get("users/kid")!,
      activeFamilyId: "some-other-family",
    });

    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
    expect(outcome).toMatchObject({ committed: false, reason: "other_family" });
  });

  it("row_gone: the underlying join request was cancelled while confirmation was outstanding", async () => {
    const { familyId, requestId } = await childAwaiting();
    const rowPath = `families/${familyId}/pending/${requestId}`;
    db().store.set(rowPath, { ...db().store.get(rowPath)!, status: "declined" });

    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
    expect(outcome).toMatchObject({ committed: false, reason: "row_gone" });
  });

  it("a second click cannot double-admit: the request is no longer pending", async () => {
    const { familyId } = await childAwaiting();
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    expect((await confirmGuardianConsent(db(), { familyId, childUserId: "kid" })).committed).toBe(
      true
    );

    // Drive the raw commit again against the now-confirmed request.
    const data = found.data;
    const request: ConfirmableRequest = {
      familyId,
      childUserId: "kid",
      joinRequestId: data.joinRequestId as string,
      guardianUid: "captain",
      guardianRole: "creator",
      newRole: "scout",
      expectedAgeOutYearMonth: null,
      assuranceLevel: 1,
    };
    const again = await commitGuardianConfirmation(
      db() as never,
      db().collection(CONSENT_REQUESTS_COLLECTION).doc(found.requestId) as never,
      request,
      Date.now()
    );
    // This reason is the one race commitGuardianConfirmation can still hit after the
    // endpoint's own pending-status gate: a concurrent commit on the SAME link already won.
    expect(again).toMatchObject({ committed: false, reason: "request_not_pending" });
  });

  it("a decline after approve cancels the request — the stale link refuses", async () => {
    const { familyId, requestId } = await childAwaiting();

    await run.decline("captain", { familyId, requestId });

    // The decline cancelled the consent request — R5: deleted, not left superseded…
    expect(findLiveConsentRequest(db(), { familyId, childUserId: "kid" })).toBeNull();
    expect(consentRequestDocs()).toEqual([]);
    // …so the guardian's link has nothing to confirm.
    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
    expect(outcome.committed).toBe(false);
  });
});

// ---------------------------------------------------------------------------
// 2b. The endpoint renders the reason-specific copy for a real refusal
// ---------------------------------------------------------------------------

describe("confirmParentalConsent renders truthful, reason-specific copy on refusal", () => {
  function fakeResponse(): {
    res: { status: (code: number) => unknown; send: (body: string) => unknown; set: (key: string, value: string) => unknown };
    calls: { statusCode?: number; body?: string };
  } {
    const calls: { statusCode?: number; body?: string } = {};
    const res = {
      set: () => res,
      status(code: number) {
        calls.statusCode = code;
        return res;
      },
      send(body: string) {
        calls.body = body;
        return res;
      },
    };
    return { res, calls };
  }

  it("missing_age_out_marker: 409 with the reinstall-and-rejoin copy, never the generic 'try again' line", async () => {
    db().seed("users/kid", {
      userName: "Speedy",
      avatarId: "scout_otter",
      isChildAccount: true,
      childDeclaredAt: Date.now(),
      // no ageOutYearMonth — the pre-F-14b install shape
    });
    const { familyId } = await childAwaiting();
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const rawNonce = found.data.pendingLinkNonce as string;
    // FakeFirestore's auto-ids look like "auto_0007" — the underscore fails
    // `parseConsentToken`'s requestId shape, which is deliberately as strict as a REAL
    // Firestore auto-id (alphanumeric only, never underscored). Move the seeded request to
    // a clean id so the token this test builds is shape-valid, exactly like a real one.
    const requestId = "req1";
    db().store.set(
      `${CONSENT_REQUESTS_COLLECTION}/${requestId}`,
      db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`)!
    );
    db().store.delete(`${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`);
    const token = formatConsentToken(requestId, rawNonce);

    const { res, calls } = fakeResponse();
    await confirmParentalConsent(
      { method: "POST", body: { t: token }, query: {} } as never,
      res as never
    );

    expect(calls.statusCode).toBe(409);
    expect(calls.body).toBe(confirmationFailurePage("missing_age_out_marker"));
    expect(calls.body).not.toMatch(/try again/i);
    expect(calls.body).toContain("delete and reinstall");
    expect(calls.body).toContain("share code");

    // Nothing admitted — the refusal must not have side effects.
    expect(db().store.get(`families/${familyId}/members/kid`)).toBeUndefined();
    expect(db().store.get("users/kid")?.activeFamilyId).toBeUndefined();
  });
});

// ---------------------------------------------------------------------------
// 3. The endpoint's pure gate
// ---------------------------------------------------------------------------

describe("the confirmation gate is uniform and single-use", () => {
  const base = {
    status: "pending",
    expiresAtMillis: 10_000,
    attempts: 0,
    nowMillis: 5_000,
    presentedNonce: "aa".repeat(16),
    storedNonceHash: hashConsentNonce("aa".repeat(16)),
  };

  it("confirms a live request with the right nonce, refuses a wrong one uniformly", () => {
    expect(decideConsentConfirmation(base)).toEqual({ kind: "confirm" });
    expect(
      decideConsentConfirmation({ ...base, presentedNonce: "bb".repeat(16) })
    ).toEqual({ kind: "refused" });
    // Superseded reads as plain refusal — the link is a bearer credential and state
    // oracles are FR-24's disease on a new surface.
    expect(decideConsentConfirmation({ ...base, status: "superseded" })).toEqual({
      kind: "refused",
    });
  });

  it("tells a CORRECT link the truth: already confirmed, or expired", () => {
    expect(decideConsentConfirmation({ ...base, status: "confirmed" })).toEqual({
      kind: "already_confirmed",
    });
    expect(decideConsentConfirmation({ ...base, nowMillis: 20_000 })).toEqual({
      kind: "expired",
    });
  });

  it("attempt exhaustion closes the request to brute force", () => {
    expect(decideConsentConfirmation({ ...base, attempts: 20 })).toEqual({
      kind: "refused",
    });
  });

  // Finding 2026-08-28: mail scanners follow GET links (observed live — three
  // valid-link hits in four seconds, no human). The commit therefore lives on POST
  // only; GET serves a form and may touch NOTHING a robot could consume or observe.
  it("the endpoint commits only on POST; GET serves the form; other methods are refused", () => {
    expect(consentEndpointAction("GET")).toBe("serve_form");
    expect(consentEndpointAction("HEAD")).toBe("serve_form"); // scanners often probe HEAD
    expect(consentEndpointAction("get")).toBe("serve_form");
    expect(consentEndpointAction("POST")).toBe("process");
    expect(consentEndpointAction("PUT")).toBe("method_not_allowed");
    expect(consentEndpointAction("DELETE")).toBe("method_not_allowed");
    expect(consentEndpointAction(undefined)).toBe("method_not_allowed");
  });

  it("the interstitial posts the token back and stays generic — no names, no oracle", () => {
    const token = `abc123.${"ab".repeat(16)}`;
    const page = buildConsentInterstitialPage({ token, envLabel: "DEV" });
    expect(page).toContain(`method="post"`);
    expect(page).toContain(`name="t" value="${token}"`);
    expect(page).toContain("I consent");
    // Generic by construction: the builder takes no child or family input, and the
    // page must never embed anything beyond the token the caller already holds.
    expect(page).not.toContain("Speedy");
    expect(page).not.toContain("Hammers");
  });

  it("token parsing rejects malformed shapes outright", () => {
    expect(parseConsentToken("abc.def")).toBeNull(); // nonce not 32 hex
    expect(parseConsentToken(`abc.${"aa".repeat(16)}`)).toMatchObject({
      requestId: "abc",
    });
    expect(parseConsentToken(`.${"aa".repeat(16)}`)).toBeNull();
    expect(parseConsentToken("noseparator")).toBeNull();
    expect(parseConsentToken(42)).toBeNull();
    expect(parseConsentToken("x".repeat(300))).toBeNull();
  });

  it("marker validation bounds the plausible", () => {
    expect(isValidAgeOutYearMonth(203703)).toBe(true);
    expect(isValidAgeOutYearMonth(203700)).toBe(false); // month 0
    expect(isValidAgeOutYearMonth(203713)).toBe(false); // month 13
    expect(isValidAgeOutYearMonth(190001)).toBe(false); // year 1900 < floor
    expect(isValidAgeOutYearMonth("203703")).toBe(false);
  });
});

// ---------------------------------------------------------------------------
// 3b. Reason-specific parent-facing copy (2026-09-07 audit)
// ---------------------------------------------------------------------------

describe("confirmationFailurePage: truthful copy per commitGuardianConfirmation reason", () => {
  it("missing_age_out_marker tells the parent the truth in plain language — never 'try again'", () => {
    const page = confirmationFailurePage("missing_age_out_marker");
    expect(page).not.toMatch(/try again/i);
    expect(page).toContain("delete and reinstall");
    expect(page).toContain("share code");
    expect(page).toContain("new confirmation email");
    // Plain language: no internal field/flag names or program codenames leak into copy a
    // parent reads.
    expect(page).not.toContain("ageOutYearMonth");
    expect(page).not.toContain("F-14b");
    expect(page).not.toContain("marker");
  });

  it("child_gone, other_family, row_gone, member_gone, and scope_selection_invalid each get distinct, non-generic copy", () => {
    const reasons = [
      "child_gone",
      "other_family",
      "row_gone",
      "member_gone",
      "scope_selection_invalid",
    ] as const;
    const pages = reasons.map((reason) => confirmationFailurePage(reason));

    for (const page of pages) {
      expect(page).not.toContain("Please try the link again in a moment.");
      expect(page).not.toMatch(/try again/i);
    }
    // Textually distinct from each other and from missing_age_out_marker — no accidental
    // aliasing of one reason's copy onto another.
    const allPages = [...pages, confirmationFailurePage("missing_age_out_marker")];
    expect(new Set(allPages).size).toBe(allPages.length);
  });

  it("request_not_pending and an unrecognized reason fall back to the generic copy — deliberately: a retry IS the right move for a same-link confirmation race", () => {
    const generic = confirmationFailurePage(undefined);
    expect(generic).toContain("Please try the link again in a moment.");
    expect(confirmationFailurePage("request_not_pending")).toBe(generic);
    expect(confirmationFailurePage("some_future_reason_nobody_wrote_copy_for_yet")).toBe(
      generic
    );
  });

  it("already_member is intentionally absent from this map — the endpoint special-cases it to the 200 already-confirmed page before any failure copy is chosen", () => {
    expect(confirmationFailurePage("already_member")).toBe(confirmationFailurePage(undefined));
  });
});

// ---------------------------------------------------------------------------
// 4. The deletion trap and dedupe honor the awaiting state
// ---------------------------------------------------------------------------

describe("an awaiting-guardian child is live to every predicate", () => {
  it("the FR-77 sweep veto sees the awaiting row and leaves the account alone", async () => {
    const { familyId } = await childAwaiting();
    const { deleteProvisionalChildAccountIfNeverConsented } = await import(
      "./provisionalChildAccounts"
    );

    const result = await deleteProvisionalChildAccountIfNeverConsented(db() as never, {
      userId: "kid",
      actorId: "system_retention",
      clientMetadata: null,
      revenueCatApiKey: null,
    });
    expect(result).toMatchObject({ deleted: false, reason: "live_join_request" });
    expect(db().store.get("users/kid")).toBeDefined();
    expect(findLiveConsentRequest(db(), { familyId, childUserId: "kid" })).not.toBeNull();
  });

  it("a re-redemption while awaiting does not reset the row or mint a rival", async () => {
    const { familyId, requestId } = await childAwaiting();
    const { code } = await run.createShareCode("captain", familyId);
    const { inviteId } = await run.redeemShareCode("kid", code);

    await expect(run.acceptInvite("kid", inviteId)).resolves.toMatchObject({
      success: true,
    });

    expect(
      db().store.get(`families/${familyId}/pending/${requestId}`)?.status
    ).toBe(JOIN_REQUEST_AWAITING_GUARDIAN_STATUS);
    const rows = [...db().store.entries()].filter(
      ([path, data]) =>
        path.startsWith(`families/${familyId}/pending/`) &&
        (data.status === "pending" ||
          data.status === JOIN_REQUEST_AWAITING_GUARDIAN_STATUS)
    );
    expect(rows).toHaveLength(1);
  });
});

// ---------------------------------------------------------------------------
// 5. Expiry — refusal by silence
// ---------------------------------------------------------------------------

describe("the expiry sweep closes a lapsed request per FR-60(c)", () => {
  it("request DELETED (R5), row retired, account deleted inline", async () => {
    const { familyId, requestId } = await childAwaiting();
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;

    const afterTtl =
      (found.data.requestedAtMillis as number) + CONSENT_REQUEST_TTL_MS + 1;
    const result = await sweepExpiredConsentRequests(db() as never, afterTtl);
    expect(result.expired).toBe(1);

    // R5: past its expiry, the request is owed to no reader — deleted, not marked.
    expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`)).toBe(false);
    expect(consentRequestDocs()).toEqual([]);
    // FR-60(c): consent not obtained within a reasonable time — deleted, Auth included;
    // the retired row goes with the account (R9 / FR-50: decided rows are deleted).
    expect(db().store.has(`families/${familyId}/pending/${requestId}`)).toBe(false);
    expect(db().store.get("users/kid")).toBeUndefined();
    expect(holder.deletedAuthUsers).toContain("kid");
  });

  it("leaves unexpired requests untouched", async () => {
    const { familyId, requestId } = await childAwaiting();

    const result = await sweepExpiredConsentRequests(db() as never, Date.now());
    expect(result.expired).toBe(0);
    expect(
      db().store.get(`families/${familyId}/pending/${requestId}`)?.status
    ).toBe(JOIN_REQUEST_AWAITING_GUARDIAN_STATUS);
    expect(db().store.get("users/kid")).toBeDefined();
  });

  it("a superseded request is deleted outright (R5)", async () => {
    const { familyId, requestId } = await childAwaiting();
    const first = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const firstPath = `${CONSENT_REQUESTS_COLLECTION}/${first.requestId}`;

    // Lapse the request without sweeping it, then re-approve: the stale doc is retired by
    // deletion (it will never send another notice, and its link is refused either way).
    db().store.set(firstPath, {
      ...db().store.get(firstPath)!,
      expiresAtMillis: Date.now() - 1,
    });
    await run.approve("captain", { familyId, requestId, ...CHILD_APPROVAL });

    expect(db().store.has(firstPath)).toBe(false);
    const fresh = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    expect(fresh.requestId).not.toBe(first.requestId);
  });
});

// ---------------------------------------------------------------------------
// 5b. member_flag lifecycle edges (owner ruling 2026-08-28): expiry removes the
//     member (account survives, sticky protections); the reconcile spares the window.
// ---------------------------------------------------------------------------

describe("member_flag: refusal-by-silence removes the member, never the account", () => {
  function seedFlaggedMember(expiresAtMillis: number): void {
    db().seed("users/flagged", {
      userName: "Flagged",
      isChildAccount: true,
      activeFamilyId: "famM",
      ageOutYearMonth: 203801,
    });
    db().seed("families/famM/members/flagged", {
      role: "scout",
      isChild: true,
      consentPending: true,
    });
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/mf1`, {
      kind: "member_flag",
      familyId: "famM",
      childUserId: "flagged",
      guardianUid: "captain",
      guardianEmail: "captain@example.com",
      childUserName: "Flagged",
      noticeFamilyName: "The Ms",
      expectedAgeOutYearMonth: 203801,
      status: "pending",
      attempts: 0,
      requestedAtMillis: 1_000,
      expiresAtMillis,
      method: "email_plus",
      assuranceLevel: 1,
      nonceHash: hashConsentNonce("cc".repeat(16)),
      ...launchEvidence(),
    });
  }

  it("expiry: member removed, request deleted, REVOKED written — the account SURVIVES", async () => {
    seedFlaggedMember(5_000);

    const result = await sweepExpiredConsentRequests(db() as never, 10_000);
    expect(result.expired).toBe(1);

    expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/mf1`)).toBe(false);

    // The membership ends; the person does not.
    expect(db().store.get("families/famM/members/flagged")).toBeUndefined();
    const user = db().store.get("users/flagged")!;
    expect(user.activeFamilyId).toBe("__delete__");
    expect(user.wasEverInFamily).toBe(true);
    expect(user.isChildAccount).toBe(true); // sticky — protections never lift here
    expect(holder.deletedAuthUsers).toEqual([]);

    const revoked = [...db().store.entries()].filter(
      ([path, data]) =>
        path.startsWith("audit_logs/") &&
        data.eventType === "AUDIT_PARENTAL_CONSENT_REVOKED"
    );
    expect(revoked).toHaveLength(1);
    expect((revoked[0][1].metadata as Record<string, unknown>).reason).toBe(
      "consent_not_obtained"
    );
  });

  it("FR-69(b): expiry also takes the child off any live trip they were sharing", async () => {
    seedFlaggedMember(5_000);
    // Mid-trip when the guardian never answered: the family that made this roster lawful
    // is no longer theirs the moment the membership goes.
    db().seed("trip_sessions/tm", {
      name: "Road trip",
      createdBy: "captain",
      canonicalStatus: "active",
      canonicalParticipants: [
        { userId: "captain", role: "owner", joinedAt: 1, leftAt: null, teamId: null },
        { userId: "flagged", role: "member", joinedAt: 1, leftAt: null, teamId: null },
      ],
    });
    db().seed("trip_sessions/tm/members/captain", { role: "owner", joinedAt: 1 });
    db().seed("trip_sessions/tm/members/flagged", { role: "member", joinedAt: 1 });
    db().seed("trip_sessions/tm/activity_events/join-flagged", {
      sessionId: "tm",
      kind: "participant_joined",
      actorId: "flagged",
      payload: {},
    });

    await sweepExpiredConsentRequests(db() as never, 10_000);

    expect(db().store.get("trip_sessions/tm/members/flagged")).toBeUndefined();
    expect(db().store.get("trip_sessions/tm/members/captain")).toBeTruthy();
    expect(
      db().store.get(
        "trip_sessions/tm/activity_events/coppa-left-family_membership_ended-flagged"
      )
    ).toMatchObject({
      kind: "participant_left",
      payload: { participantId: "flagged", leaveReason: "family_membership_ended" },
    });
  });

  it("the FR-64 reconcile spares the pending window and counts nobody twice", async () => {
    seedFlaggedMember(Date.now() + 60_000); // live request

    const pending = await reconcileConsentRecords(db() as never, { nowMillis: Date.now() });
    expect(pending.missingRecord).toEqual([]); // the window is designed, not a defect
    expect(pending.consentedChildren).toBe(0); // excluded, not silently passed

    // Once the request dies without confirmation, the removal (above) clears
    // activeFamilyId, so the child leaves the reconcile's population entirely.
    db().store.set(`${CONSENT_REQUESTS_COLLECTION}/mf1`, {
      ...db().store.get(`${CONSENT_REQUESTS_COLLECTION}/mf1`)!,
      status: "expired",
    });
    db().store.set("users/flagged", {
      ...db().store.get("users/flagged")!,
      activeFamilyId: undefined,
    });
    const after = await reconcileConsentRecords(db() as never, { nowMillis: Date.now() });
    expect(after.missingRecord).toEqual([]);
  });

  it("R5: the nightly purge leaves a live pending request alone, so the window still holds", async () => {
    seedFlaggedMember(Date.now() + 60_000);
    const before = structuredClone(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/mf1`));

    expect(await purgeFinishedConsentRequests(db() as never, Date.now())).toEqual({
      stripped: 0,
      deleted: 0,
    });

    expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/mf1`)).toEqual(before);
    const result = await reconcileConsentRecords(db() as never, { nowMillis: Date.now() });
    expect(result.missingCoreScope).toEqual([]);
    expect(result.missingRecord).toEqual([]);
    expect(result.consentedChildren).toBe(0);
  });

  it("the consent email speaks the member_flag lifecycle: continue, and removal on silence", () => {
    const content = buildConsentRequestEmailContent({
      familyDisplayName: "The Ms",
      childUserName: "Flagged",
      confirmUrl: "https://example.test/confirm?t=x.y",
      envLabel: "",
      ttlHours: 72,
      kind: "member_flag",
      scopeVector: buildScopeVector(["core"]),
    });
    expect(content.subject).toContain("to continue in");
    expect(content.text).toContain("marked the family member");
    expect(content.text).toContain("removes this player from the family");
    expect(content.text).not.toContain("pending account information is deleted");
  });

  it("member_gone: the child already left the family before the guardian confirmed — refuses, writes nothing", async () => {
    seedFlaggedMember(Date.now() + 60_000); // live request
    db().store.delete("families/famM/members/flagged");

    const outcome = await confirmGuardianConsent(db(), {
      familyId: "famM",
      childUserId: "flagged",
    });
    expect(outcome).toMatchObject({ committed: false, reason: "member_gone" });
    // Nothing admitted: no guardianship record, no consent audit row.
    expect(db().store.get("users/flagged/private/guardianship")).toBeUndefined();
    const consentRows = [...db().store.entries()].filter(
      ([path, data]) =>
        path.startsWith("audit_logs/") &&
        data.eventType === "AUDIT_PARENTAL_CONSENT_GRANTED"
    );
    expect(consentRows).toHaveLength(0);
  });
});

// ---------------------------------------------------------------------------
// 6. The ≥24h plus notice (§3.1.2 step 4)
// ---------------------------------------------------------------------------

describe("the plus notice completes the email_plus method", () => {
  async function confirmedRequest(): Promise<{
    path: string;
    confirmedAtMillis: number;
  }> {
    const { familyId } = await childAwaiting();
    expect(
      (await confirmGuardianConsent(db(), { familyId, childUserId: "kid" })).committed
    ).toBe(true);
    const entry = [...db().store.entries()].find(
      ([path, data]) =>
        path.startsWith(`${CONSENT_REQUESTS_COLLECTION}/`) && data.status === "confirmed"
    )!;
    return { path: entry[0], confirmedAtMillis: entry[1].confirmedAtMillis as number };
  }

  function passInput(nowMillis: number, sendEmail: ReturnType<typeof vi.fn>) {
    return {
      nowMillis,
      delayMillis: CONSENT_PLUS_NOTICE_DELAY_MS,
      envLabel: "",
      sendEmail: sendEmail as never,
    };
  }

  it("sends nothing before the delay elapses", async () => {
    const { confirmedAtMillis } = await confirmedRequest();
    const sendEmail = vi.fn(async () => ({ providerMessageId: "msg_1" }));

    const result = await sendDueConsentPlusNotices(
      db() as never,
      passInput(confirmedAtMillis + CONSENT_PLUS_NOTICE_DELAY_MS - 1, sendEmail)
    );

    expect(result).toEqual({ sent: 0, failed: 0, abandoned: 0 });
    expect(sendEmail).not.toHaveBeenCalled();
  });

  it("after the delay: notice to the CONFIRMING address, then stripped to the tombstone, never re-sent", async () => {
    const { path, confirmedAtMillis } = await confirmedRequest();
    const sendEmail = vi.fn(async () => ({ providerMessageId: "msg_1" }));
    const due = confirmedAtMillis + CONSENT_PLUS_NOTICE_DELAY_MS;

    const result = await sendDueConsentPlusNotices(db() as never, passInput(due, sendEmail));

    expect(result).toEqual({ sent: 1, failed: 0, abandoned: 0 });
    expect(sendEmail).toHaveBeenCalledTimes(1);
    const message = sendEmail.mock.calls[0][0] as Record<string, string>;
    // The retained address — NOT a re-resolution that could land in a different inbox.
    expect(message.to).toBe("captain@example.com");
    expect(message.subject).toContain("Speedy");
    expect(message.text).toContain("Family settings");

    // R5: the send was the request's last duty — exactly the tombstone keys remain.
    const request = db().store.get(path)!;
    expect(Object.keys(request).sort()).toEqual(CONFIRMED_SENT_TOMBSTONE_KEYS);
    expect(request.status).toBe("confirmed"); // still "already confirmed" to a re-clicked link
    expect(request.plusNoticeSentAtMillis).toBe(due);
    expect(request.strippedAtMillis).toBe(due);

    const again = await sendDueConsentPlusNotices(
      db() as never,
      passInput(due + 60_000, sendEmail)
    );
    expect(again).toEqual({ sent: 0, failed: 0, abandoned: 0 });
    expect(sendEmail).toHaveBeenCalledTimes(1);
  });

  it("a pending (unconfirmed) request never gets a plus notice", async () => {
    await childAwaiting();
    const sendEmail = vi.fn(async () => ({ providerMessageId: "msg_1" }));

    const result = await sendDueConsentPlusNotices(
      db() as never,
      passInput(Date.now() + CONSENT_PLUS_NOTICE_DELAY_MS * 2, sendEmail)
    );

    expect(result).toEqual({ sent: 0, failed: 0, abandoned: 0 });
    expect(sendEmail).not.toHaveBeenCalled();
  });

  it("a request confirmed before the retained-email change falls back to the guardian's contact doc", async () => {
    // The pre-change shape: confirmed, address already purged at confirm time.
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/legacy1`, {
      familyId: "famX",
      childUserId: "kid",
      joinRequestId: "row1",
      guardianUid: "captain",
      status: "confirmed",
      confirmedAtMillis: 1_000,
      childUserName: "Speedy",
      noticeFamilyName: "Hammers",
      ...launchEvidence(),
    });
    const sendEmail = vi.fn(async () => ({ providerMessageId: "msg_legacy" }));

    const result = await sendDueConsentPlusNotices(
      db() as never,
      passInput(1_000 + CONSENT_PLUS_NOTICE_DELAY_MS, sendEmail)
    );

    expect(result).toEqual({ sent: 1, failed: 0, abandoned: 0 });
    // The harness auth mock has no getUser, so resolution fell through to
    // users/captain/private/contact — the production fallback order's second stop.
    expect((sendEmail.mock.calls[0][0] as Record<string, string>).to).toBe(
      "captain@example.com"
    );
    // No expiry stored, so no link is owed an answer: deleted with the send (R5).
    expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/legacy1`)).toBe(false);
  });

  it("a transient send failure keeps the address and retries on the next pass", async () => {
    const { path, confirmedAtMillis } = await confirmedRequest();
    const due = confirmedAtMillis + CONSENT_PLUS_NOTICE_DELAY_MS;
    const sendEmail = vi
      .fn()
      .mockRejectedValueOnce(new Error("resend 503"))
      .mockResolvedValue({ providerMessageId: "msg_2" });

    const first = await sendDueConsentPlusNotices(db() as never, passInput(due, sendEmail));
    expect(first).toEqual({ sent: 0, failed: 1, abandoned: 0 });
    const afterFailure = db().store.get(path)!;
    expect(afterFailure.plusNoticeAttempts).toBe(1);
    expect(afterFailure.plusNoticeLastFailedAtMillis).toBe(due);
    expect(afterFailure.guardianEmail).toBe("captain@example.com"); // kept, for the retry
    expect(afterFailure.plusNoticeSentAtMillis).toBeUndefined();

    const second = await sendDueConsentPlusNotices(
      db() as never,
      passInput(due + 900_000, sendEmail)
    );
    expect(second).toEqual({ sent: 1, failed: 0, abandoned: 0 });
    expect(Object.keys(db().store.get(path)!).sort()).toEqual(CONFIRMED_SENT_TOMBSTONE_KEYS);
  });

  it("the attempt cap abandons loudly and purges the address anyway", async () => {
    const { path, confirmedAtMillis } = await confirmedRequest();
    const due = confirmedAtMillis + CONSENT_PLUS_NOTICE_DELAY_MS;
    db().store.set(path, {
      ...db().store.get(path)!,
      plusNoticeAttempts: CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS - 1,
    });
    const sendEmail = vi.fn().mockRejectedValue(new Error("hard bounce"));

    const result = await sendDueConsentPlusNotices(db() as never, passInput(due, sendEmail));

    expect(result).toEqual({ sent: 0, failed: 0, abandoned: 1 });
    // Retention is bounded even in failure: stripped like a sent one, and the abandoned
    // stamp stays so the reconcile keeps listing it until the tombstone is deleted.
    const abandoned = db().store.get(path)!;
    expect(Object.keys(abandoned).sort()).toEqual(
      CONFIRMED_SENT_TOMBSTONE_KEYS.map((key) =>
        key === "plusNoticeSentAtMillis" ? "plusNoticeAbandonedAtMillis" : key
      ).sort()
    );
    expect(abandoned.plusNoticeAbandonedAtMillis).toBe(due);
    const reconcile = await reconcileConsentRecords(db() as never, { nowMillis: due });
    expect(reconcile.plusNoticeAbandoned).toEqual([path.split("/").pop()]);

    // Terminal: later passes skip it.
    const again = await sendDueConsentPlusNotices(
      db() as never,
      passInput(due + 900_000, sendEmail)
    );
    expect(again).toEqual({ sent: 0, failed: 0, abandoned: 0 });
    expect(sendEmail).toHaveBeenCalledTimes(1);
  });

  it("due-ness is pinned pure: status, stamp, and boundary semantics", () => {
    const base = { status: "confirmed", confirmedAtMillis: 1_000 };
    expect(isPlusNoticeDue(base, 1_000 + 100, 100)).toBe(true); // exactly at delay
    expect(isPlusNoticeDue(base, 1_000 + 99, 100)).toBe(false);
    expect(isPlusNoticeDue({ ...base, status: "pending" }, 999_999, 100)).toBe(false);
    expect(isPlusNoticeDue({ ...base, status: "expired" }, 999_999, 100)).toBe(false);
    expect(isPlusNoticeDue({ status: "confirmed" }, 999_999, 100)).toBe(false); // no timestamp
    expect(
      isPlusNoticeDue({ ...base, plusNoticeSentAtMillis: 2_000 }, 999_999, 100)
    ).toBe(false);
    expect(
      isPlusNoticeDue({ ...base, plusNoticeAbandonedAtMillis: 2_000 }, 999_999, 100)
    ).toBe(false);
  });

  it("the dev knob shortens the delay; anything invalid keeps the 24h floor", () => {
    expect(resolvePlusNoticeDelayMillis("")).toBe(CONSENT_PLUS_NOTICE_DELAY_MS);
    expect(resolvePlusNoticeDelayMillis("1")).toBe(60_000);
    expect(resolvePlusNoticeDelayMillis("90")).toBe(90 * 60_000);
    expect(resolvePlusNoticeDelayMillis("0")).toBe(CONSENT_PLUS_NOTICE_DELAY_MS);
    expect(resolvePlusNoticeDelayMillis("-30")).toBe(CONSENT_PLUS_NOTICE_DELAY_MS);
    expect(resolvePlusNoticeDelayMillis("abc")).toBe(CONSENT_PLUS_NOTICE_DELAY_MS);
  });

  it("the notice copy carries the revocation path and escapes what it interpolates", () => {
    const content = buildConsentPlusNoticeEmailContent({
      familyDisplayName: `<Fam&ly>`,
      childUserName: "Speedy",
      envLabel: "DEV",
      scopeVector: buildScopeVector(["core"]),
    });
    expect(content.subject).toBe(
      "[DEV] Your consent for Speedy on RoadTrip Royale — and how to withdraw it"
    );
    expect(content.text).toContain("Family settings");
    expect(content.text).toContain("withdraw");
    expect(content.html).toContain("&lt;Fam&amp;ly&gt;");
    expect(content.html).not.toContain("<Fam&ly>");
  });
});

// ---------------------------------------------------------------------------
// 7. The nightly FR-64 reconcile (§3.1.2 step 8)
// ---------------------------------------------------------------------------

describe("the FR-64 reconcile re-derives the grant-time guarantee from stored state", () => {
  async function consentedKid(): Promise<{ familyId: string; requestPath: string }> {
    const { familyId } = await childAwaiting();
    expect(
      (await confirmGuardianConsent(db(), { familyId, childUserId: "kid" })).committed
    ).toBe(true);
    const entry = [...db().store.entries()].find(
      ([path, data]) =>
        path.startsWith(`${CONSENT_REQUESTS_COLLECTION}/`) && data.status === "confirmed"
    )!;
    return { familyId, requestPath: entry[0] };
  }

  it("a child consented through the real flow, plus notice sent, reconciles CLEAN", async () => {
    const { requestPath } = await consentedKid();
    db().store.set(requestPath, {
      ...db().store.get(requestPath)!,
      plusNoticeSentAtMillis: Date.now(),
    });

    const result = await reconcileConsentRecords(db() as never, { nowMillis: Date.now() });

    expect(result.consentedChildren).toBe(1);
    expect(result.missingRecord).toEqual([]);
    expect(result.belowRequiredLevel).toEqual([]);
    expect(result.plusNoticeAbandoned).toEqual([]);
    expect(result.plusNoticeOverdue).toEqual([]);
    // F-21: the real commit wrote a live, core-granted guardianship with frozen scopes unavailable.
    expect(result.missingCoreScope).toEqual([]);
    expect(result.frozenScopeGranted).toEqual([]);
  });

  it("a consented child with NO grant row anywhere is a missing-record finding", async () => {
    db().seed("users/orphan", { isChildAccount: true, activeFamilyId: "famZ" });

    const result = await reconcileConsentRecords(db() as never, { nowMillis: Date.now() });

    expect(result.missingRecord).toEqual(["orphan"]);
    expect(result.belowRequiredLevel).toEqual([]);
  });

  it("a level-less legacy grant flags below-level; an email_plus row alongside it clears (max wins)", async () => {
    db().seed("users/legacyKid", { isChildAccount: true, activeFamilyId: "famZ" });
    db().seed("audit_logs/legacyGrant", {
      eventType: "AUDIT_PARENTAL_CONSENT_GRANTED",
      subjectId: "legacyKid",
      metadata: { method: "manager_set" }, // no assuranceLevel — the pre-email_plus shape
    });

    const flagged = await reconcileConsentRecords(db() as never, { nowMillis: Date.now() });
    expect(flagged.belowRequiredLevel).toEqual(["legacyKid"]);
    expect(flagged.missingRecord).toEqual([]);

    // The FR-28 sticky-readmission shape: original email_plus row + level-less
    // readmission row. The best row carries the child.
    db().seed("audit_logs/originalGrant", {
      eventType: "AUDIT_PARENTAL_CONSENT_GRANTED",
      subjectId: "legacyKid",
      metadata: { method: "email_plus", assuranceLevel: 1 },
    });
    const cleared = await reconcileConsentRecords(db() as never, { nowMillis: Date.now() });
    expect(cleared.belowRequiredLevel).toEqual([]);
  });

  it("adults and non-active children are out of scope", async () => {
    db().seed("users/adult", { activeFamilyId: "famZ" }); // no isChildAccount
    db().seed("users/stickyKid", { isChildAccount: true }); // no activeFamilyId (FR-28 post-revocation)

    const result = await reconcileConsentRecords(db() as never, { nowMillis: Date.now() });

    expect(result.consentedChildren).toBe(0);
    expect(result.missingRecord).toEqual([]);
  });

  it("an abandoned plus notice is a finding forever; an unsent one flags only once OVERDUE", async () => {
    const { requestPath } = await consentedKid();
    const requestId = requestPath.split("/").pop()!;
    const confirmedAtMillis = db().store.get(requestPath)!.confirmedAtMillis as number;

    // Fresh confirm, notice pending, well inside the window: not a finding.
    const early = await reconcileConsentRecords(db() as never, {
      nowMillis: confirmedAtMillis + CONSENT_PLUS_NOTICE_OVERDUE_MS - 1,
    });
    expect(early.plusNoticeOverdue).toEqual([]);
    expect(early.plusNoticeAbandoned).toEqual([]);

    // Same doc at the overdue boundary: the delivery job is broken — flag it.
    const late = await reconcileConsentRecords(db() as never, {
      nowMillis: confirmedAtMillis + CONSENT_PLUS_NOTICE_OVERDUE_MS,
    });
    expect(late.plusNoticeOverdue).toEqual([requestId]);

    // Abandonment is terminal and always a finding (and not double-counted as overdue).
    db().store.set(requestPath, {
      ...db().store.get(requestPath)!,
      plusNoticeAbandonedAtMillis: confirmedAtMillis + 1000,
    });
    const abandoned = await reconcileConsentRecords(db() as never, {
      nowMillis: confirmedAtMillis + CONSENT_PLUS_NOTICE_OVERDUE_MS * 2,
    });
    expect(abandoned.plusNoticeAbandoned).toEqual([requestId]);
    expect(abandoned.plusNoticeOverdue).toEqual([]);
  });
});

// ---------------------------------------------------------------------------
// 7b. F-21 slice 5 — the reconcile reads the scope record (missingCoreScope with the
//     member_flag pending-window skip; frozenScopeGranted). Detection only.
// ---------------------------------------------------------------------------

describe("F-21: the reconcile understands the guardianship scope record", () => {
  const NOW = 1_800_000_000_000;

  function seedActiveChild(uid: string, familyId = "famR"): void {
    db().seed(`users/${uid}`, { isChildAccount: true, activeFamilyId: familyId });
  }

  function seedGuardianship(uid: string, overrides: Record<string, unknown> = {}): void {
    db().seed(`users/${uid}/private/guardianship`, {
      guardianUid: "captain",
      familyId: "famR",
      method: "email_plus",
      assuranceLevel: 1,
      grantedAtMillis: NOW - 1_000,
      consentScopes: buildScopeVector(["core"]),
      consentTextVersion: CONSENT_TEXT_VERSION,
      noticeTextVersion: CONSENT_NOTICE_TEXT_VERSION,
      policyVersions: { ...CONSENT_POLICY_VERSIONS },
      consentScopesUpdatedAtMillis: NOW - 1_000,
      consentRequestId: "req0",
      ...overrides,
    });
  }

  function seedPendingMember(uid: string, consentPending = true, familyId = "famR"): void {
    db().seed(`families/${familyId}/members/${uid}`, {
      role: "scout",
      isChild: true,
      ...(consentPending ? { consentPending: true } : {}),
    });
  }

  function seedMemberFlagRequest(
    id: string,
    uid: string,
    overrides: Record<string, unknown> = {}
  ): void {
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/${id}`, {
      kind: "member_flag",
      familyId: "famR",
      childUserId: uid,
      guardianUid: "captain",
      status: "pending",
      requestedAtMillis: NOW - 1_000,
      expiresAtMillis: NOW + 60_000,
      method: "email_plus",
      assuranceLevel: 1,
      ...launchEvidence(),
      ...overrides,
    });
  }

  async function reconcile() {
    return reconcileConsentRecords(db() as never, { nowMillis: NOW });
  }

  it("a healthy child (live guardianship, this family, core granted) produces nothing", async () => {
    seedActiveChild("healthy");
    seedGuardianship("healthy");

    const result = await reconcile();

    expect(result.missingCoreScope).toEqual([]);
    expect(result.frozenScopeGranted).toEqual([]);
  });

  it("a member_flag child in the pending window is skipped", async () => {
    seedActiveChild("pendingKid");
    seedPendingMember("pendingKid");
    seedMemberFlagRequest("mfLive", "pendingKid");

    const result = await reconcile();

    expect(result.missingCoreScope).toEqual([]);
  });

  it("a consentPending child with NO live vector-carrying request is flagged", async () => {
    // No request at all.
    seedActiveChild("noRequest");
    seedPendingMember("noRequest");
    // Request lapsed by time (the expiry sweep has not run yet).
    seedActiveChild("lapsed");
    seedPendingMember("lapsed");
    seedMemberFlagRequest("mfLapsed", "lapsed", { expiresAtMillis: NOW });
    // Request carries no vector (a dev request from before slice 2).
    seedActiveChild("noVector");
    seedPendingMember("noVector");
    seedMemberFlagRequest("mfNoVector", "noVector", { scopeVector: undefined });
    // Request carries a valid vector but no text versions: the FR-64 commit would refuse it.
    seedActiveChild("noTextVersions");
    seedPendingMember("noTextVersions");
    seedMemberFlagRequest("mfNoText", "noTextVersions", {
      consentTextVersion: undefined,
      noticeTextVersion: undefined,
    });
    // Request carries a vector the FR-64 commit would refuse (frozen scope granted).
    const badVector = buildScopeVector(["core"]);
    badVector.analytics_internal = { state: "granted", practiceVersion: 1 };
    seedActiveChild("badVector");
    seedPendingMember("badVector");
    seedMemberFlagRequest("mfBadVector", "badVector", { scopeVector: badVector });
    // Live request, but for another family than the child's active one.
    seedActiveChild("otherFamilyRequest");
    seedPendingMember("otherFamilyRequest");
    seedMemberFlagRequest("mfOther", "otherFamilyRequest", { familyId: "famElse" });
    // Request no longer pending (confirmed requests clear consentPending; this one did not).
    seedActiveChild("notPending");
    seedPendingMember("notPending");
    seedMemberFlagRequest("mfConfirmed", "notPending", { status: "confirmed" });

    const result = await reconcile();

    expect([...result.missingCoreScope].sort()).toEqual(
      [
        "badVector",
        "lapsed",
        "noRequest",
        "noTextVersions",
        "noVector",
        "notPending",
        "otherFamilyRequest",
      ].sort()
    );
  });

  it("a live request alone does not open the window: the member doc must be consentPending", async () => {
    seedActiveChild("clearedKid");
    seedPendingMember("clearedKid", false);
    seedMemberFlagRequest("mfStray", "clearedKid");

    const result = await reconcile();

    expect(result.missingCoreScope).toEqual(["clearedKid"]);
  });

  it("a consented child with no, ended, or other-family guardianship is flagged", async () => {
    seedActiveChild("noGuardianship");
    seedActiveChild("ended");
    seedGuardianship("ended", { endedAtMillis: NOW - 500, endedReason: "removed" });
    seedActiveChild("otherFamily");
    seedGuardianship("otherFamily", { familyId: "famOld" });

    const result = await reconcile();

    expect([...result.missingCoreScope].sort()).toEqual(
      ["ended", "noGuardianship", "otherFamily"].sort()
    );
    expect(result.frozenScopeGranted).toEqual([]);
  });

  it("a guardianship without consentScopes (a dev record from before slice 2) is missingCoreScope", async () => {
    seedActiveChild("preSlice2");
    seedGuardianship("preSlice2", {
      consentScopes: undefined,
      consentTextVersion: undefined,
      noticeTextVersion: undefined,
      policyVersions: undefined,
      consentScopesUpdatedAtMillis: undefined,
      consentRequestId: undefined,
    });
    seedActiveChild("coreDeclined");
    const declined = buildScopeVector(["core"]);
    declined.core = { state: "declined", practiceVersion: 1 };
    seedGuardianship("coreDeclined", { consentScopes: declined });

    const result = await reconcile();

    expect([...result.missingCoreScope].sort()).toEqual(["coreDeclined", "preSlice2"]);
    expect(result.frozenScopeGranted).toEqual([]);
  });

  it("a frozen scope granted on a guardianship or a GRANTED row is flagged", async () => {
    const frozenGranted = buildScopeVector(["core"]);
    frozenGranted.location_family_shared = { state: "granted", practiceVersion: 1 };
    seedActiveChild("frozenOnGuardianship");
    seedGuardianship("frozenOnGuardianship", { consentScopes: frozenGranted });
    // The row alone is enough — even for a child no longer in a family.
    db().seed("users/frozenOnRow", { isChildAccount: true });
    db().seed("audit_logs/frozenRow", {
      eventType: "AUDIT_PARENTAL_CONSENT_GRANTED",
      subjectId: "frozenOnRow",
      metadata: { method: "email_plus", assuranceLevel: 1, consentScopes: frozenGranted },
    });

    // Any state but `unavailable` is a finding — a declined frozen scope too.
    const frozenDeclined = buildScopeVector(["core"]);
    frozenDeclined.location_family_shared = { state: "declined", practiceVersion: 1 };
    seedActiveChild("frozenDeclined");
    seedGuardianship("frozenDeclined", { consentScopes: frozenDeclined });

    const result = await reconcile();

    expect([...result.frozenScopeGranted].sort()).toEqual(
      ["frozenDeclined", "frozenOnGuardianship", "frozenOnRow"].sort()
    );
    // Core is still granted and live on the guardianship: not a missing-core finding.
    expect(result.missingCoreScope).toEqual([]);
  });

  it("reads guardianships with getAll in batches of 100, and changes no data", async () => {
    for (let i = 0; i < 150; i += 1) {
      const uid = `kid${String(i).padStart(3, "0")}`;
      seedActiveChild(uid);
      seedGuardianship(uid);
    }
    db().getAllCallSizes = [];
    const before = JSON.stringify([...db().store.entries()]);
    const writesBefore = db().writeCount;

    const result = await reconcile();

    expect(db().getAllCallSizes).toEqual([100, 50]); // no member reads: nobody is a candidate
    expect(result.missingCoreScope).toEqual([]);
    expect(db().writeCount).toBe(writesBefore);
    expect(JSON.stringify([...db().store.entries()])).toBe(before);
  });
});

// ---------------------------------------------------------------------------
// 8. F-21 slice 2 — the scope vector and version evidence (FR-65 / FR-103 / FR-64)
// ---------------------------------------------------------------------------

function grantedRows(): Array<Record<string, unknown>> {
  return [...db().store.entries()]
    .filter(
      ([path, data]) =>
        path.startsWith("audit_logs/") && data.eventType === "AUDIT_PARENTAL_CONSENT_GRANTED"
    )
    .map(([, data]) => data);
}

function consentRequestDocs(): Array<[string, Record<string, unknown>]> {
  return [...db().store.entries()].filter(([path]) =>
    path.startsWith(`${CONSENT_REQUESTS_COLLECTION}/`)
  );
}

/** A join child whose row is still `pending` (no approve yet). */
async function childPendingRow(): Promise<{ familyId: string; requestId: string }> {
  const { familyId } = await run.createFamily("captain", "Hammers");
  const { code } = await run.createShareCode("captain", familyId);
  const { inviteId } = await run.redeemShareCode("kid", code);
  await run.acceptInvite("kid", inviteId);
  const rows = [...db().store.entries()].filter(
    ([path, data]) =>
      path.startsWith(`families/${familyId}/pending/`) && data.status === "pending"
  );
  return { familyId, requestId: rows[0][0].split("/").pop()! };
}

const UPDATE_MESSAGE =
  "This version of RoadTrip Royale can't approve a child. Update the app to the latest version and try again.";

describe("F-21: the join entry point validates the consent text and scopes before any write", () => {
  it.each([
    ["an older consent text version", { consentTextVersion: "1.0.0-2026-08-10" }, "consent_text_outdated"],
    ["a pre-F-21 payload (neither field)", { consentTextVersion: undefined, consentScopes: undefined }, "consent_text_outdated"],
    ["an empty selection", { consentScopes: [] }, "consent_scopes_invalid"],
    ["a frozen scope selected", { consentScopes: ["core", "analytics_internal"] }, "consent_scopes_invalid"],
  ])("%s → failed-precondition with details.reason; row untouched, no request", async (_l, patch, reason) => {
    const { familyId, requestId } = await childPendingRow();

    const error = await run
      .approve("captain", { familyId, requestId, ...CHILD_APPROVAL, ...patch })
      .catch((e) => e);
    expect(error).toMatchObject({
      code: "failed-precondition",
      message: UPDATE_MESSAGE,
      details: { reason },
    });
    expect(db().store.get(`families/${familyId}/pending/${requestId}`)?.status).toBe("pending");
    expect(consentRequestDocs()).toHaveLength(0);
    expect(db().store.get(`families/${familyId}/members/kid`)).toBeUndefined();
  });
});

describe("F-21: consent requests store the evidence at creation, for both kinds", () => {
  it("join_admission: vector, the client's text version, the notice version and policy versions", async () => {
    const { familyId } = await childAwaiting();
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    expect(found.data).toMatchObject({ kind: "join_admission", ...launchEvidence() });
    expect(found.data.scopeVector).toEqual({
      core: { state: "granted", practiceVersion: 1 },
      analytics_internal: { state: "unavailable", practiceVersion: 1 },
      ads_child_directed: { state: "unavailable", practiceVersion: 1 },
      location_family_shared: { state: "unavailable", practiceVersion: 1 },
      cross_family_visibility: { state: "unavailable", practiceVersion: 1 },
    });
  });

  it("member_flag: the same evidence", async () => {
    db().seed("families/famM", { name: "The Ms" });
    const { requestId } = await createMemberFlagConsentRequest(db() as never, {
      familyId: "famM",
      childUserId: "flagged",
      guardianUid: "captain",
      guardianRole: "creator",
      guardianEmail: "captain@example.com",
      childUserName: "Flagged",
      expectedAgeOutYearMonth: 203801,
      scopeVector: buildScopeVector(["core"]),
      consentTextVersion: CONSENT_TEXT_VERSION,
    });
    expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${requestId}`)).toMatchObject({
      kind: "member_flag",
      ...launchEvidence(),
    });
  });
});

describe("F-21: a live request is reused only for identical evidence", () => {
  function seedLive(id: string, extra: Record<string, unknown>): void {
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/${id}`, {
      kind: "join_admission",
      familyId: "famR",
      childUserId: "kid",
      guardianUid: "captain",
      guardianEmail: "captain@example.com",
      status: "pending",
      expiresAtMillis: Date.now() + 60_000,
      ...extra,
    });
  }
  const create = () =>
    createConsentRequestForApproval(db() as never, {
      familyId: "famR",
      childUserId: "kid",
      joinRequestId: "row1",
      guardianUid: "captain",
      guardianRole: "creator",
      guardianEmail: "captain@example.com",
      newRole: "scout",
      childUserName: "Speedy",
      scopeVector: buildScopeVector(["core"]),
      consentTextVersion: CONSENT_TEXT_VERSION,
    });

  it("an identical live request is reused — no new request, no new email", async () => {
    seedLive("same", launchEvidence());
    await expect(create()).resolves.toEqual({ requestId: "same", reusedExisting: true });
    expect(consentRequestDocs()).toHaveLength(1);
  });

  it.each([
    ["no vector (a pre-F-21 request)", { ...launchEvidence(), scopeVector: undefined }],
    [
      "a different vector",
      {
        ...launchEvidence(),
        scopeVector: {
          ...buildScopeVector(["core"]),
          core: { state: "granted", practiceVersion: 2 },
        },
      },
    ],
    ["a different consent text version", { ...launchEvidence(), consentTextVersion: "2026-01-01.old" }],
    ["a different notice text version", { ...launchEvidence(), noticeTextVersion: "2026-01-01.notice" }],
    [
      "different policy versions",
      { ...launchEvidence(), policyVersions: { ...CONSENT_POLICY_VERSIONS, privacyPolicy: "old" } },
    ],
  ])("%s is superseded (deleted, with its address and link nonce) and a fresh request is made", async (_l, evidence) => {
    // Still queued: superseded before its email trigger ran, so no claim strips the nonce.
    seedLive("old", { ...(evidence as Record<string, unknown>), pendingLinkNonce: "ab".repeat(16) });
    const result = await create();
    expect(result.reusedExisting).toBe(false);
    expect(result.requestId).not.toBe("old");
    // R5: deleted — address, names and the raw link nonce go with the document.
    expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/old`)).toBe(false);
    expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${result.requestId}`)).toMatchObject({
      status: "pending",
      ...launchEvidence(),
    });
  });

  it("SRS L133: a new request stores the policy date the captain's device showed", async () => {
    // Today (UTC): never older than a label, never later than tomorrow.
    const shownDay = new Date().toISOString().slice(0, 10);
    const result = await createConsentRequestForApproval(db() as never, {
      familyId: "famR",
      childUserId: "kid",
      joinRequestId: "row1",
      guardianUid: "captain",
      guardianRole: "creator",
      guardianEmail: "captain@example.com",
      newRole: "scout",
      childUserName: "Speedy",
      scopeVector: buildScopeVector(["core"]),
      consentTextVersion: CONSENT_TEXT_VERSION,
      shownPolicyVersions: { privacyPolicy: shownDay, termsOfService: "1999-01-01" },
    });
    expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${result.requestId}`)).toMatchObject({
      policyVersions: {
        privacyPolicy: shownDay,
        // Older than the label: the server's own label is kept.
        termsOfService: CONSENT_POLICY_VERSIONS.termsOfService,
      },
    });
  });

  it("SRS L133: a device showing the compiled texts still reuses the live request", async () => {
    seedLive("same", launchEvidence());
    await expect(
      createConsentRequestForApproval(db() as never, {
        familyId: "famR",
        childUserId: "kid",
        joinRequestId: "row1",
        guardianUid: "captain",
        guardianRole: "creator",
        guardianEmail: "captain@example.com",
        newRole: "scout",
        childUserName: "Speedy",
        scopeVector: buildScopeVector(["core"]),
        consentTextVersion: CONSENT_TEXT_VERSION,
        shownPolicyVersions: { ...CONSENT_POLICY_VERSIONS },
      })
    ).resolves.toEqual({ requestId: "same", reusedExisting: true });
  });

  it("the predicate ignores key order (Firestore maps are unordered)", () => {
    const reordered = {
      ...launchEvidence(),
      policyVersions: {
        privacyPolicy: CONSENT_POLICY_VERSIONS.privacyPolicy,
        termsOfService: CONSENT_POLICY_VERSIONS.termsOfService,
      },
    };
    expect(
      consentRequestEvidenceMatches(reordered, {
        scopeVector: buildScopeVector(["core"]),
        consentTextVersion: CONSENT_TEXT_VERSION,
        noticeTextVersion: CONSENT_NOTICE_TEXT_VERSION,
        policyVersions: CONSENT_POLICY_VERSIONS,
      })
    ).toBe(true);
  });
});

describe("F-21: the email trigger claims only a pending request with a valid vector", () => {
  function seedQueued(id: string, extra: Record<string, unknown>): void {
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/${id}`, {
      status: "pending",
      emailDelivery: { state: "queued" },
      pendingLinkNonce: "ab".repeat(16),
      ...launchEvidence(),
      ...extra,
    });
  }
  const claim = (id: string) =>
    claimConsentRequestEmail(
      db() as never,
      db().collection(CONSENT_REQUESTS_COLLECTION).doc(id) as never
    );

  it("claims a pending request with a valid vector and strips the raw nonce", async () => {
    seedQueued("ok", {});
    // The claim hands the trigger the vector it validated; the email restates exactly that.
    await expect(claim("ok")).resolves.toEqual({
      kind: "send",
      nonce: "ab".repeat(16),
      scopeVector: buildScopeVector(["core"]),
    });
    const doc = db().store.get(`${CONSENT_REQUESTS_COLLECTION}/ok`)!;
    expect(doc.emailDelivery).toEqual({ state: "sending" });
    expect(doc.pendingLinkNonce).toBe("__delete__");
  });

  it("skips a request superseded before the trigger ran, and leaves it alone", async () => {
    seedQueued("gone", { status: "superseded" });
    await expect(claim("gone")).resolves.toEqual({ kind: "skipped" });
    expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/gone`)!.emailDelivery).toEqual({
      state: "queued",
    });
  });

  it("refuses a request with no vector: delivery failed, nonce dropped, nothing to send", async () => {
    seedQueued("novector", { scopeVector: undefined });
    await expect(claim("novector")).resolves.toEqual({ kind: "refused" });
    const doc = db().store.get(`${CONSENT_REQUESTS_COLLECTION}/novector`)!;
    expect((doc.emailDelivery as Record<string, unknown>).state).toBe("failed");
    expect(typeof (doc.emailDelivery as Record<string, unknown>).failedAtMillis).toBe("number");
    expect(doc.pendingLinkNonce).toBe("__delete__");
  });

  it("a second claim of the same request is skipped (trigger retries never double-send)", async () => {
    seedQueued("twice", {});
    await claim("twice");
    db().store.set(`${CONSENT_REQUESTS_COLLECTION}/twice`, {
      ...db().store.get(`${CONSENT_REQUESTS_COLLECTION}/twice`)!,
      pendingLinkNonce: undefined,
    });
    await expect(claim("twice")).resolves.toEqual({ kind: "skipped" });
  });
});

describe("F-21: both FR-64 commits record the evidence from the transaction's fresh read", () => {
  // A valid but non-current policy map, written onto the stored request AFTER creation:
  // if the commit recorded current constants (or anything but the fresh read), it would
  // not carry this value.
  const STORED_POLICY = { termsOfService: "tos-at-request", privacyPolicy: "pp-at-request" };

  function setStoredPolicy(requestId: string): void {
    const path = `${CONSENT_REQUESTS_COLLECTION}/${requestId}`;
    db().store.set(path, { ...db().store.get(path)!, policyVersions: STORED_POLICY });
  }

  function expectedEvidence(requestId: string): Record<string, unknown> {
    return {
      consentScopes: buildScopeVector(["core"]),
      consentTextVersion: CONSENT_TEXT_VERSION,
      noticeTextVersion: CONSENT_NOTICE_TEXT_VERSION,
      policyVersions: STORED_POLICY,
      consentRequestId: requestId,
    };
  }

  function seedMemberFlag(): void {
    db().seed("families/famM", { name: "The Ms", creatorId: "captain", status: "active" });
    db().seed("families/famM/members/captain", { role: "creator" });
    db().seed("users/flagged", {
      userName: "Flagged",
      isChildAccount: true,
      activeFamilyId: "famM",
    });
    db().seed("families/famM/members/flagged", {
      role: "scout",
      isChild: true,
      consentPending: true,
    });
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/mf2`, {
      kind: "member_flag",
      familyId: "famM",
      childUserId: "flagged",
      guardianUid: "captain",
      guardianRole: "creator",
      guardianEmail: "captain@example.com",
      expectedAgeOutYearMonth: 203801,
      status: "pending",
      expiresAtMillis: Date.now() + 60_000,
      method: "email_plus",
      assuranceLevel: 1,
      ...launchEvidence(),
    });
  }

  // 2026-12-20: the labels became plain dates that day. A request made before a label
  // change and confirmed after it must still commit, and the record must name the wording
  // the parent was sent (the request's own labels), not the labels in force at the click.
  const EARLIER_LABELS = {
    consentTextVersion: "2026-11-19.consent-scopes",
    noticeTextVersion: "2026-11-17.notice-v3",
    policyVersions: {
      termsOfService: "2026-08-09.c54758ed",
      privacyPolicy: "2026-11-19.consent-scopes",
    },
  };

  function setEarlierLabels(requestId: string): void {
    const path = `${CONSENT_REQUESTS_COLLECTION}/${requestId}`;
    db().store.set(path, { ...db().store.get(path)!, ...EARLIER_LABELS });
  }

  it("a request made under earlier labels still confirms, and the record keeps those labels", async () => {
    expect(EARLIER_LABELS.consentTextVersion).not.toBe(CONSENT_TEXT_VERSION);
    expect(EARLIER_LABELS.noticeTextVersion).not.toBe(CONSENT_NOTICE_TEXT_VERSION);
    expect(EARLIER_LABELS.policyVersions).not.toEqual({ ...CONSENT_POLICY_VERSIONS });

    const { familyId } = await childAwaiting();
    const joinRequestId = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!.requestId;
    setEarlierLabels(joinRequestId);
    expect((await confirmGuardianConsent(db(), { familyId, childUserId: "kid" })).committed).toBe(
      true
    );

    seedMemberFlag();
    setEarlierLabels("mf2");
    expect(
      (await confirmGuardianConsent(db(), { familyId: "famM", childUserId: "flagged" })).committed
    ).toBe(true);

    const rows = grantedRows();
    expect(rows).toHaveLength(2);
    for (const [child, requestId] of [
      ["kid", joinRequestId],
      ["flagged", "mf2"],
    ] as const) {
      const row = rows.find((candidate) => candidate.subjectId === child)!;
      expect(row.metadata).toMatchObject({ ...EARLIER_LABELS, consentRequestId: requestId });
      // The guardian sentence's label is not kept on the request: the row takes the one in
      // force at the click.
      expect(row.metadata).toMatchObject({ affirmationVersion: AFFIRMATION_VERSION });
      expect(db().store.get(`users/${child}/private/guardianship`)!).toMatchObject({
        ...EARLIER_LABELS,
        consentRequestId: requestId,
      });
    }
  });

  it("join and member_flag write identical evidence into the GRANTED row and guardianship", async () => {
    const { familyId } = await childAwaiting();
    const joinRequestId = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!.requestId;
    setStoredPolicy(joinRequestId);
    expect((await confirmGuardianConsent(db(), { familyId, childUserId: "kid" })).committed).toBe(
      true
    );

    seedMemberFlag();
    setStoredPolicy("mf2");
    expect(
      (await confirmGuardianConsent(db(), { familyId: "famM", childUserId: "flagged" })).committed
    ).toBe(true);

    const rows = grantedRows();
    expect(rows).toHaveLength(2);
    const joinRow = rows.find((row) => row.subjectId === "kid")!;
    const flagRow = rows.find((row) => row.subjectId === "flagged")!;
    expect(joinRow.metadata).toMatchObject(expectedEvidence(joinRequestId));
    expect(flagRow.metadata).toMatchObject(expectedEvidence("mf2"));
    for (const row of [joinRow, flagRow]) {
      expect(row.metadata).not.toHaveProperty("consentScope");
    }

    for (const [child, requestId] of [
      ["kid", joinRequestId],
      ["flagged", "mf2"],
    ] as const) {
      const guardianship = db().store.get(`users/${child}/private/guardianship`)!;
      expect(guardianship).toMatchObject(expectedEvidence(requestId));
      expect(guardianship.consentScopesUpdatedAtMillis).toBe(guardianship.grantedAtMillis);
      expect((guardianship.consentScopes as Record<string, any>).core.state).toBe("granted");
    }
  });

  type Mutation = (vector: Record<string, any>) => void;
  const tamper: Array<[string, Mutation]> = [
    ["a frozen scope granted", (v) => (v.analytics_internal.state = "granted")],
    ["core missing", (v) => delete v.core],
    ["a practice-version drift", (v) => (v.cross_family_visibility.practiceVersion = 2)],
  ];

  it.each(tamper)(
    "join: a stored vector with %s refuses with scope_selection_invalid and writes nothing",
    async (_l, mutate) => {
      const { familyId, requestId: rowId } = await childAwaiting();
      const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
      const path = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
      const vector = JSON.parse(JSON.stringify(found.data.scopeVector));
      mutate(vector);
      db().store.set(path, { ...db().store.get(path)!, scopeVector: vector });
      const before = new Map(db().store);

      const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
      expect(outcome).toEqual({ committed: false, reason: "scope_selection_invalid" });
      expect(db().store).toEqual(before);
      expect(db().store.get(`families/${familyId}/members/kid`)).toBeUndefined();
      expect(db().store.get("users/kid")?.activeFamilyId).toBeUndefined();
      expect(db().store.get("users/kid/private/guardianship")).toBeUndefined();
      expect(db().store.get(`families/${familyId}/pending/${rowId}`)?.status).toBe(
        JOIN_REQUEST_AWAITING_GUARDIAN_STATUS
      );
      expect(db().store.get(path)?.status).toBe("pending");
      expect(grantedRows()).toHaveLength(0);
    }
  );

  it.each(tamper)(
    "member_flag: a stored vector with %s refuses with scope_selection_invalid and writes nothing",
    async (_l, mutate) => {
      seedMemberFlag();
      const path = `${CONSENT_REQUESTS_COLLECTION}/mf2`;
      const vector = JSON.parse(JSON.stringify(db().store.get(path)!.scopeVector));
      mutate(vector);
      db().store.set(path, { ...db().store.get(path)!, scopeVector: vector });
      const before = new Map(db().store);

      const outcome = await confirmGuardianConsent(db(), {
        familyId: "famM",
        childUserId: "flagged",
      });
      expect(outcome).toEqual({ committed: false, reason: "scope_selection_invalid" });
      expect(db().store).toEqual(before);
      expect(db().store.get("families/famM/members/flagged")?.consentPending).toBe(true);
      expect(db().store.get("users/flagged/private/guardianship")).toBeUndefined();
      expect(grantedRows()).toHaveLength(0);
    }
  );

  it("a request with no vector at all (pre-F-21) refuses the same way", async () => {
    const { familyId } = await childAwaiting();
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const path = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
    db().store.set(path, { ...db().store.get(path)!, scopeVector: undefined });
    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
    expect(outcome).toEqual({ committed: false, reason: "scope_selection_invalid" });
    expect(grantedRows()).toHaveLength(0);
  });

  it("an injected failure inside the transaction leaves member, activeFamilyId, audit row and guardianship ALL absent", async () => {
    const { familyId } = await childAwaiting();
    const { FakeTransaction } = await import("./testSupport/fakeFirestore");
    const originalSet = FakeTransaction.prototype.set;
    // Throw on the LAST write the join commit queues (the audit row), after the member
    // doc, the user update, the row, the request and guardianship are already queued.
    const spy = vi
      .spyOn(FakeTransaction.prototype, "set")
      .mockImplementation(function (this: unknown, ref: any, data: any, options?: any) {
        if (String(ref.path).startsWith("audit_logs/")) {
          throw new Error("injected commit failure");
        }
        return originalSet.call(this as never, ref, data, options);
      });
    try {
      await expect(
        confirmGuardianConsent(db(), { familyId, childUserId: "kid" })
      ).rejects.toThrow("injected commit failure");
    } finally {
      spy.mockRestore();
    }
    expect(db().store.get(`families/${familyId}/members/kid`)).toBeUndefined();
    expect(db().store.get("users/kid")?.activeFamilyId).toBeUndefined();
    expect(db().store.get("users/kid/private/guardianship")).toBeUndefined();
    expect(grantedRows()).toHaveLength(0);
    expect(findLiveConsentRequest(db(), { familyId, childUserId: "kid" })).not.toBeNull();
  });
});

// ---------------------------------------------------------------------------
// F-21 slice 3: the endpoint, the trigger and the restatements they serve
// ---------------------------------------------------------------------------

describe("F-21 slice 3: the notices restate the selection on every surface", () => {
  function fakeResponse() {
    const calls: { statusCode?: number; body?: string } = {};
    const res = {
      set: () => res,
      status(code: number) {
        calls.statusCode = code;
        return res;
      },
      send(body: string) {
        calls.body = body;
        return res;
      },
    };
    return { res, calls };
  }

  /** Moves a request to a shape-valid id (fake auto-ids carry an underscore) and returns its token. */
  function cleanToken(fromId: string, toId: string, nonce: string): string {
    const from = `${CONSENT_REQUESTS_COLLECTION}/${fromId}`;
    db().store.set(`${CONSENT_REQUESTS_COLLECTION}/${toId}`, db().store.get(from)!);
    db().store.delete(from);
    return formatConsentToken(toId, nonce);
  }

  async function post(token: string) {
    const { res, calls } = fakeResponse();
    await confirmParentalConsent({ method: "POST", body: { t: token }, query: {} } as never, res as never);
    return calls;
  }

  it("GET serves the restatement before the button and performs NO Firestore read or write", async () => {
    const { FakeDocumentRef, FakeTransaction, FakeQuery, FakeCollectionRef } = await import(
      "./testSupport/fakeFirestore"
    );
    const spies = [
      vi.spyOn(db(), "collection"),
      vi.spyOn(db(), "collectionGroup"),
      vi.spyOn(db(), "runTransaction"),
      vi.spyOn(db(), "batch"),
      vi.spyOn(FakeDocumentRef.prototype, "get"),
      vi.spyOn(FakeTransaction.prototype, "get"),
      vi.spyOn(FakeQuery.prototype, "get"),
      vi.spyOn(FakeCollectionRef.prototype, "get"),
    ];
    const before = new Map(db().store);
    try {
      const { res, calls } = fakeResponse();
      await confirmParentalConsent(
        { method: "GET", query: { t: `abc123.${"ab".repeat(16)}` } } as never,
        res as never
      );
      expect(calls.statusCode).toBe(200);
      for (const key of [
        "notice.interstitial.scopes_heading",
        "notice.interstitial.scope_core",
        "notice.scopes_unavailable",
      ] as const) {
        expect(calls.body).toContain(NOTICE_DECK[key].replace(/'/g, "&#39;"));
      }
      for (const spy of spies) expect(spy).not.toHaveBeenCalled();
      expect(db().store).toEqual(before);
    } finally {
      for (const spy of spies) spy.mockRestore();
    }
  });

  it("POST success (join) restates the agreement with the join body", async () => {
    const { familyId } = await childAwaiting();
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const token = cleanToken(found.requestId, "reqjoin", found.data.pendingLinkNonce as string);

    const calls = await post(token);

    expect(calls.statusCode).toBe(200);
    expect(calls.body).toBe(consentConfirmedPage("join_admission"));
    expect(calls.body).toContain(escapeHtml(NOTICE_DECK["notice.confirmed.title"]));
    expect(calls.body).toContain(escapeHtml(NOTICE_DECK["notice.confirmed.body.join"]));
    expect(db().store.get("users/kid")?.activeFamilyId).toBe(familyId);
  });

  it("POST success (member_flag) restates the agreement with the stays-active body", async () => {
    db().seed("families/famM", { name: "The Ms", creatorId: "captain", status: "active" });
    db().seed("families/famM/members/captain", { role: "creator" });
    db().seed("users/flagged", {
      userName: "Flagged",
      isChildAccount: true,
      activeFamilyId: "famM",
      ageOutYearMonth: 203801,
    });
    db().seed("families/famM/members/flagged", { role: "scout", isChild: true, consentPending: true });
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/reqflag`, {
      kind: "member_flag",
      familyId: "famM",
      childUserId: "flagged",
      guardianUid: "captain",
      guardianRole: "creator",
      guardianEmail: "captain@example.com",
      expectedAgeOutYearMonth: 203801,
      status: "pending",
      attempts: 0,
      expiresAtMillis: Date.now() + 60_000,
      method: "email_plus",
      assuranceLevel: 1,
      nonceHash: hashConsentNonce("cc".repeat(16)),
      ...launchEvidence(),
    });

    const calls = await post(formatConsentToken("reqflag", "cc".repeat(16)));

    expect(calls.statusCode).toBe(200);
    expect(calls.body).toBe(consentConfirmedPage("member_flag"));
    expect(calls.body).toContain(escapeHtml(NOTICE_DECK["notice.confirmed.body.member_flag"]));
    expect(calls.body).not.toContain(escapeHtml(NOTICE_DECK["notice.confirmed.body.join"]));
  });

  it("POST: a stored vector that fails the re-check gets the scope_selection_invalid page (409), not the generic retry copy", async () => {
    const { familyId } = await childAwaiting();
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const path = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
    const vector = JSON.parse(JSON.stringify(found.data.scopeVector));
    vector.analytics_internal.state = "granted";
    db().store.set(path, { ...db().store.get(path)!, scopeVector: vector });
    const token = cleanToken(found.requestId, "reqbad", found.data.pendingLinkNonce as string);

    const calls = await post(token);

    expect(calls.statusCode).toBe(409);
    expect(calls.body).toBe(confirmationFailurePage("scope_selection_invalid"));
    expect(calls.body).toContain(escapeHtml(NOTICE_DECK["notice.failure.scope_selection_invalid.title"]));
    expect(calls.body).toContain(escapeHtml(NOTICE_DECK["notice.failure.scope_selection_invalid.body"]));
    expect(calls.body).not.toContain("Please try the link again in a moment.");
    expect(db().store.get("users/kid")?.activeFamilyId).toBeUndefined();
  });

  describe("the onCreate trigger emails the restatement of the request's own vector", () => {
    const savedEnv = { ...process.env };
    beforeEach(() => {
      process.env.GCLOUD_PROJECT = "demo-test";
      process.env.RESEND_API_KEY = "test-key";
      process.env.WELCOME_EMAIL_FROM = "noreply@example.test";
    });

    async function runTrigger(id: string): Promise<void> {
      const ref = db().collection(CONSENT_REQUESTS_COLLECTION).doc(id);
      const snapshot = { id, ref, data: () => db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${id}`) };
      try {
        await (onConsentRequestCreatedSendEmail as unknown as {
          run: (snap: unknown, ctx: unknown) => Promise<void>;
        }).run(snapshot, { params: { requestId: id } });
      } finally {
        process.env = { ...savedEnv };
      }
    }

    it.each([
      ["join_admission", "notice.request.scope_core.join"],
      ["member_flag", "notice.request.scope_core.member_flag"],
    ] as const)("%s: the sent email restates core and the four unavailable scopes", async (kind, coreKey) => {
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/req1`, {
        kind,
        status: "pending",
        guardianEmail: "captain@example.com",
        childUserName: "Speedy",
        noticeFamilyName: "Hammers",
        emailDelivery: { state: "queued" },
        pendingLinkNonce: "ab".repeat(16),
        ...launchEvidence(),
      });

      await runTrigger("req1");

      expect(holder.sentEmails).toHaveLength(1);
      const email = holder.sentEmails[0];
      for (const key of ["notice.request.scopes_heading", coreKey, "notice.scopes_unavailable"] as const) {
        expect(email.text).toContain(NOTICE_DECK[key]);
      }
      // The fake stores a dotted update path as a literal key (real Firestore nests it).
      expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/req1`)!["emailDelivery.state"]).toBe(
        "sent"
      );
    });

    it("a request whose stored vector fails validation sends nothing", async () => {
      const vector = buildScopeVector(["core"]) as Record<string, any>;
      vector.ads_child_directed.state = "granted";
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/req2`, {
        status: "pending",
        guardianEmail: "captain@example.com",
        emailDelivery: { state: "queued" },
        pendingLinkNonce: "ab".repeat(16),
        ...launchEvidence(),
        scopeVector: vector,
      });

      await runTrigger("req2");

      expect(holder.sentEmails).toHaveLength(0);
      expect(
        (db().store.get(`${CONSENT_REQUESTS_COLLECTION}/req2`)!.emailDelivery as Record<string, unknown>).state
      ).toBe("failed");
    });
  });

  it("the plus notice restates the retained vector per kind, and a confirmed request without one is retried, never sent", async () => {
    const base = {
      familyId: "famX",
      childUserId: "kid",
      guardianUid: "captain",
      guardianEmail: "captain@example.com",
      status: "confirmed",
      confirmedAtMillis: 1_000,
      childUserName: "Speedy",
      noticeFamilyName: "Hammers",
    };
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/pj`, { ...base, ...launchEvidence() });
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/pm`, { ...base, kind: "member_flag", ...launchEvidence() });
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/pnone`, { ...base });
    const sendEmail = vi.fn(async (_params: Record<string, string>) => ({ providerMessageId: "msg" }));

    const result = await sendDueConsentPlusNotices(db() as never, {
      nowMillis: 1_000 + CONSENT_PLUS_NOTICE_DELAY_MS,
      delayMillis: CONSENT_PLUS_NOTICE_DELAY_MS,
      envLabel: "",
      sendEmail: sendEmail as never,
    });

    expect(result).toEqual({ sent: 2, failed: 1, abandoned: 0 });
    const texts = sendEmail.mock.calls.map((call) => call[0].text);
    expect(texts.some((t) => t.includes(NOTICE_DECK["notice.plus.scope_core.join"]))).toBe(true);
    expect(texts.some((t) => t.includes(NOTICE_DECK["notice.plus.scope_core.member_flag"]))).toBe(true);
    for (const text of texts) {
      expect(text).toContain(NOTICE_DECK["notice.plus.scopes_heading"]);
      expect(text).toContain(NOTICE_DECK["notice.plus.scopes_unavailable"]);
    }
    const none = db().store.get(`${CONSENT_REQUESTS_COLLECTION}/pnone`)!;
    expect(none.plusNoticeAttempts).toBe(1);
    expect(none.plusNoticeSentAtMillis).toBeUndefined();
    expect(none.guardianEmail).toBe("captain@example.com"); // kept for the retry path
  });
});

// ---------------------------------------------------------------------------
// F-21 slice 6: noticeLanguage — stored on the request, read by every notice
// ---------------------------------------------------------------------------

describe("F-21 slice 6: the notices follow the request's noticeLanguage", () => {
  function fakeResponse() {
    const calls: { statusCode?: number; body?: string } = {};
    const res = {
      set: () => res,
      status(code: number) {
        calls.statusCode = code;
        return res;
      },
      send(body: string) {
        calls.body = body;
        return res;
      },
    };
    return { res, calls };
  }

  async function post(token: string) {
    const { res, calls } = fakeResponse();
    await confirmParentalConsent({ method: "POST", body: { t: token }, query: {} } as never, res as never);
    return calls;
  }

  /** childAwaiting(), with extra approve-payload fields. */
  async function childAwaitingWith(extra: Record<string, unknown>): Promise<{ familyId: string }> {
    const { familyId } = await run.createFamily("captain", "Hammers");
    const { code } = await run.createShareCode("captain", familyId);
    const { inviteId } = await run.redeemShareCode("kid", code);
    await run.acceptInvite("kid", inviteId);
    const requestId = [...db().store.entries()]
      .filter(([path, data]) => path.startsWith(`families/${familyId}/pending/`) && data.status === "pending")[0][0]
      .split("/")
      .pop()!;
    await run.approve("captain", { familyId, requestId, ...CHILD_APPROVAL, ...extra });
    return { familyId };
  }

  /** Moves the live request to a shape-valid id and returns its token. */
  function liveToken(familyId: string, toId: string): string {
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const from = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
    db().store.set(`${CONSENT_REQUESTS_COLLECTION}/${toId}`, db().store.get(from)!);
    db().store.delete(from);
    return formatConsentToken(toId, found.data.pendingLinkNonce as string);
  }

  it.each([
    ["es", "es"],
    ["fr", "fr"],
    ["en", "en"],
    ["de", "en"],
    ["es-419", "en"],
    [42, "en"],
    [undefined, "en"],
  ] as const)("the approve payload's noticeLanguage %s is stored as %s, never refused", async (sent, stored) => {
    const { familyId } = await childAwaitingWith(sent === undefined ? {} : { noticeLanguage: sent });
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    expect(found.data.noticeLanguage).toBe(stored);
    expect(found.data).toMatchObject(launchEvidence());
  });

  it("a request created without a language (a direct creator call) stores en", async () => {
    db().seed("families/famM", { name: "The Ms" });
    const { requestId } = await createMemberFlagConsentRequest(db() as never, {
      familyId: "famM",
      childUserId: "flagged",
      guardianUid: "captain",
      guardianRole: "creator",
      guardianEmail: "captain@example.com",
      childUserName: "Flagged",
      expectedAgeOutYearMonth: 203801,
      scopeVector: buildScopeVector(["core"]),
      consentTextVersion: CONSENT_TEXT_VERSION,
    });
    expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${requestId}`)!.noticeLanguage).toBe("en");
  });

  it("POST success, already-confirmed and the failure page answer in the request's language", async () => {
    const { familyId } = await childAwaitingWith({ noticeLanguage: "es" });
    const token = liveToken(familyId, "reqes");

    const first = await post(token);
    expect(first.statusCode).toBe(200);
    expect(first.body).toBe(consentConfirmedPage("join_admission", "es"));
    expect(first.body).toContain(`<html lang="es">`);
    expect(first.body).toContain(escapeHtml(CONSENT_NOTICE_STRINGS.es.confirmed.body.join));
    expect(first.body).not.toContain("Thank you");

    const second = await post(token);
    expect(second.statusCode).toBe(200);
    expect(second.body).toBe(consentEndpointPage("alreadyConfirmed", "es"));
    expect(second.body).toContain(CONSENT_NOTICE_STRINGS.es.pages.alreadyConfirmed.title);
  });

  it("a permanent failure renders in French for a French request", async () => {
    const { familyId } = await childAwaitingWith({ noticeLanguage: "fr" });
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const path = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
    const vector = JSON.parse(JSON.stringify(found.data.scopeVector));
    vector.analytics_internal.state = "granted";
    db().store.set(path, { ...db().store.get(path)!, scopeVector: vector });

    const calls = await post(liveToken(familyId, "reqfr"));

    expect(calls.statusCode).toBe(409);
    expect(calls.body).toBe(confirmationFailurePage("scope_selection_invalid", "fr"));
    expect(calls.body).toContain(escapeHtml(CONSENT_NOTICE_STRINGS.fr.failure.scopeSelectionInvalid.body));
  });

  it("an expired link is told so in its own language", async () => {
    const { familyId } = await childAwaitingWith({ noticeLanguage: "fr" });
    const token = liveToken(familyId, "reqold");
    const path = `${CONSENT_REQUESTS_COLLECTION}/reqold`;
    db().store.set(path, { ...db().store.get(path)!, expiresAtMillis: 1 });

    const calls = await post(token);

    expect(calls.statusCode).toBe(410);
    expect(calls.body).toBe(consentEndpointPage("expired", "fr"));
  });

  it("an unverified link gets the trilingual page and learns nothing about the request's language", async () => {
    const { familyId } = await childAwaitingWith({ noticeLanguage: "fr" });
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const from = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
    db().store.set(`${CONSENT_REQUESTS_COLLECTION}/reqwrong`, db().store.get(from)!);
    db().store.delete(from);

    const wrong = await post(formatConsentToken("reqwrong", "ff".repeat(16)));
    const malformed = await post("not-a-token");

    expect(wrong.statusCode).toBe(400);
    expect(wrong.body).toBe(consentEndpointPage("refused"));
    expect(malformed.statusCode).toBe(400);
    expect(malformed.body).toBe(wrong.body);
    for (const language of ["en", "es", "fr"] as const) {
      expect(wrong.body).toContain(`<section id="${language}" lang="${language}">`);
      expect(wrong.body).toContain(escapeHtmlText(CONSENT_NOTICE_STRINGS[language].pages.refused.body));
    }
  });

  it("GET: all three languages restate before their buttons, still with no read", async () => {
    const { FakeDocumentRef, FakeTransaction, FakeQuery, FakeCollectionRef } = await import(
      "./testSupport/fakeFirestore"
    );
    const spies = [
      vi.spyOn(db(), "collection"),
      vi.spyOn(db(), "collectionGroup"),
      vi.spyOn(db(), "runTransaction"),
      vi.spyOn(db(), "batch"),
      vi.spyOn(FakeDocumentRef.prototype, "get"),
      vi.spyOn(FakeTransaction.prototype, "get"),
      vi.spyOn(FakeQuery.prototype, "get"),
      vi.spyOn(FakeCollectionRef.prototype, "get"),
    ];
    const before = new Map(db().store);
    try {
      const { res, calls } = fakeResponse();
      await confirmParentalConsent(
        { method: "GET", query: { t: `abc123.${"ab".repeat(16)}` } } as never,
        res as never
      );
      expect(calls.statusCode).toBe(200);
      for (const language of ["en", "es", "fr"] as const) {
        const strings = CONSENT_NOTICE_STRINGS[language];
        const start = calls.body!.indexOf(`<section id="${language}"`);
        const form = calls.body!.indexOf("<form", start);
        expect(start).toBeGreaterThan(-1);
        for (const line of [strings.interstitial.scopesHeading, strings.interstitial.scopeCore]) {
          const at = calls.body!.indexOf(escapeHtml(line), start);
          expect(at).toBeGreaterThan(start);
          expect(at).toBeLessThan(form);
        }
      }
      for (const spy of spies) expect(spy).not.toHaveBeenCalled();
      expect(db().store).toEqual(before);
    } finally {
      for (const spy of spies) spy.mockRestore();
    }
  });

  describe("the email trigger and the plus notice", () => {
    const savedEnv = { ...process.env };
    beforeEach(() => {
      process.env.GCLOUD_PROJECT = "demo-test";
      process.env.RESEND_API_KEY = "test-key";
      process.env.WELCOME_EMAIL_FROM = "noreply@example.test";
    });

    async function runTrigger(id: string): Promise<void> {
      const ref = db().collection(CONSENT_REQUESTS_COLLECTION).doc(id);
      const snapshot = { id, ref, data: () => db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${id}`) };
      try {
        await (onConsentRequestCreatedSendEmail as unknown as {
          run: (snap: unknown, ctx: unknown) => Promise<void>;
        }).run(snapshot, { params: { requestId: id } });
      } finally {
        process.env = { ...savedEnv };
      }
    }

    it.each([
      ["es", "join_admission"],
      ["fr", "member_flag"],
      ["xx", "join_admission"],
    ] as const)("noticeLanguage %s (%s): the request email is sent in that language", async (stored, kind) => {
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/req1`, {
        kind,
        status: "pending",
        guardianEmail: "captain@example.com",
        childUserName: "Speedy",
        noticeFamilyName: "Hammers",
        emailDelivery: { state: "queued" },
        pendingLinkNonce: "ab".repeat(16),
        noticeLanguage: stored,
        ...launchEvidence(),
      });

      await runTrigger("req1");

      expect(holder.sentEmails).toHaveLength(1);
      const email = holder.sentEmails[0];
      const language = stored === "xx" ? "en" : stored;
      const expected = buildConsentRequestEmailContent({
        familyDisplayName: "Hammers",
        childUserName: "Speedy",
        confirmUrl: email.text.split("\n").find((line: string) => line.startsWith("https://"))!,
        envLabel: "",
        ttlHours: Math.round(CONSENT_REQUEST_TTL_MS / 3_600_000),
        kind,
        scopeVector: buildScopeVector(["core"]),
        language,
      });
      expect(email.subject).toBe(expected.subject);
      expect(email.text).toBe(expected.text);
      expect(email.html).toBe(expected.html);
      const strings = CONSENT_NOTICE_STRINGS[language];
      expect(email.text).toContain(
        kind === "member_flag" ? strings.request.scopeCore.memberFlag : strings.request.scopeCore.join
      );
    });

    it("the plus notice is written in the request's language; no language means English", async () => {
      const base = {
        familyId: "famX",
        childUserId: "kid",
        guardianUid: "captain",
        guardianEmail: "captain@example.com",
        status: "confirmed",
        confirmedAtMillis: 1_000,
        childUserName: "Speedy",
        noticeFamilyName: "Hammers",
        ...launchEvidence(),
      };
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/pes`, { ...base, noticeLanguage: "es" });
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/pfr`, { ...base, kind: "member_flag", noticeLanguage: "fr" });
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/pnone`, { ...base });
      const sendEmail = vi.fn(async (_params: Record<string, string>) => ({ providerMessageId: "msg" }));

      const result = await sendDueConsentPlusNotices(db() as never, {
        nowMillis: 1_000 + CONSENT_PLUS_NOTICE_DELAY_MS,
        delayMillis: CONSENT_PLUS_NOTICE_DELAY_MS,
        envLabel: "",
        sendEmail: sendEmail as never,
      });

      expect(result).toEqual({ sent: 3, failed: 0, abandoned: 0 });
      const texts = sendEmail.mock.calls.map((call) => call[0].text);
      expect(texts.some((t) => t.includes(CONSENT_NOTICE_STRINGS.es.plus.scopeCore.join))).toBe(true);
      expect(texts.some((t) => t.includes(CONSENT_NOTICE_STRINGS.fr.plus.scopeCore.memberFlag))).toBe(true);
      expect(texts.some((t) => t.includes(CONSENT_NOTICE_STRINGS.en.plus.scopeCore.join))).toBe(true);
    });
  });

  it("English result pages are byte-identical to the pre-slice pages", () => {
    const golden = JSON.parse(
      readFileSync(join(__dirname, "testSupport/consentNoticeEnglishGolden.json"), "utf8")
    ) as Record<string, string>;
    expect(consentConfirmedPage("join_admission")).toBe(golden["confirmed.join_admission"]);
    expect(consentConfirmedPage("member_flag", "en")).toBe(golden["confirmed.member_flag"]);
    for (const reason of [
      "scope_selection_invalid",
      "missing_age_out_marker",
      "child_gone",
      "other_family",
      "row_gone",
      "member_gone",
      "request_not_pending",
    ]) {
      expect(confirmationFailurePage(reason, "en")).toBe(golden[`failure.${reason}`]);
    }
    expect(confirmationFailurePage(undefined)).toBe(golden["failure.generic"]);
    // The "en" refused / error goldens cover only the verified-link paths; before a link
    // is verified those pages are the trilingual stacked page by design (pinned above).
    expect(consentEndpointPage("error", "en")).toBe(golden["failure.generic"]);
    expect(consentEndpointPage("alreadyConfirmed", "en")).toBe(golden["page.alreadyConfirmed"]);
    expect(consentEndpointPage("expired", "en")).toBe(golden["page.expired"]);
    expect(consentEndpointPage("refused", "en")).toBe(golden["page.refused"]);
  });

  it("every result page exists in Spanish and French, distinct per reason and per language", () => {
    const reasons = [
      "scope_selection_invalid",
      "missing_age_out_marker",
      "child_gone",
      "other_family",
      "row_gone",
      "member_gone",
    ];
    for (const language of ["es", "fr"] as const) {
      const pages = [
        ...reasons.map((reason) => confirmationFailurePage(reason, language)),
        consentConfirmedPage("join_admission", language),
        consentConfirmedPage("member_flag", language),
        ...(["alreadyConfirmed", "expired", "refused", "error"] as const).map((page) =>
          consentEndpointPage(page, language)
        ),
      ];
      expect(new Set(pages).size).toBe(pages.length);
      for (const page of pages) {
        expect(page).toContain(`<html lang="${language}">`);
        expect(page).not.toContain("RoadTrip Royale can't");
      }
      expect(confirmationFailurePage("request_not_pending", language)).toBe(
        consentEndpointPage("error", language)
      );
    }
  });
});

// ---------------------------------------------------------------------------
// R5 (owner 2026-11-18): a request is kept only while something still reads it
// ---------------------------------------------------------------------------

describe("R5: consent requests are stripped, then deleted, once their last duty is done", () => {
  const DAY = 24 * 60 * 60 * 1000;

  function fakeResponse() {
    const calls: { statusCode?: number; body?: string } = {};
    const res = {
      set: () => res,
      status(code: number) {
        calls.statusCode = code;
        return res;
      },
      send(body: string) {
        calls.body = body;
        return res;
      },
    };
    return { res, calls };
  }

  async function post(token: string) {
    const { res, calls } = fakeResponse();
    await confirmParentalConsent({ method: "POST", body: { t: token }, query: {} } as never, res as never);
    return calls;
  }

  /** Moves the live request to a shape-valid id and returns its emailed token. */
  function liveToken(familyId: string, toId: string): string {
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const from = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
    db().store.set(`${CONSENT_REQUESTS_COLLECTION}/${toId}`, db().store.get(from)!);
    db().store.delete(from);
    return formatConsentToken(toId, found.data.pendingLinkNonce as string);
  }

  function plusPass(nowMillis: number) {
    return {
      nowMillis,
      delayMillis: CONSENT_PLUS_NOTICE_DELAY_MS,
      envLabel: "",
      sendEmail: (async () => ({ providerMessageId: "msg_r5" })) as never,
    };
  }

  /** A full request document as the creator writes it, plus overrides. */
  function fullRequest(extra: Record<string, unknown>): Record<string, unknown> {
    return {
      kind: "join_admission",
      familyId: "famR",
      childUserId: "kid",
      joinRequestId: "row1",
      guardianUid: "captain",
      guardianRole: "creator",
      guardianEmail: "captain@example.com",
      childUserName: "Speedy",
      noticeFamilyName: "Hammers",
      expectedAgeOutYearMonth: 203703,
      newRole: "scout",
      nonceHash: hashConsentNonce("ab".repeat(16)),
      attempts: 0,
      requestedAtMillis: 1_000,
      expiresAtMillis: Date.now() + DAY,
      emailDelivery: { state: "sent", sentAtMillis: 2_000, providerMessageId: "msg_1" },
      method: "email_plus",
      assuranceLevel: 1,
      noticeLanguage: "en",
      ...launchEvidence(),
      ...extra,
    };
  }

  function namesUid(data: Record<string, unknown>, uid: string): boolean {
    return JSON.stringify(data).includes(`"${uid}"`);
  }

  it("confirmed: intact until the plus notice, then the tombstone answers a re-click; deleted after expiry", async () => {
    const { familyId } = await childAwaiting();
    const token = liveToken(familyId, "reqr5");
    const path = `${CONSENT_REQUESTS_COLLECTION}/reqr5`;

    const first = await post(token);
    expect(first.statusCode).toBe(200);
    expect(first.body).toBe(consentConfirmedPage("join_admission", "en"));

    // Confirmed, plus notice not yet sent: everything the notice needs is still there.
    const confirmed = db().store.get(path)!;
    expect(confirmed).toMatchObject({
      status: "confirmed",
      familyId,
      childUserId: "kid",
      guardianUid: "captain",
      guardianEmail: "captain@example.com",
      childUserName: "Speedy",
      noticeFamilyName: "Hammers",
      noticeLanguage: "en",
      ...launchEvidence(),
    });
    const before = structuredClone(confirmed);
    await purgeFinishedConsentRequests(db() as never, Date.now());
    expect(db().store.get(path)).toEqual(before);

    const due = (confirmed.confirmedAtMillis as number) + CONSENT_PLUS_NOTICE_DELAY_MS;
    expect(await sendDueConsentPlusNotices(db() as never, plusPass(due))).toEqual({
      sent: 1,
      failed: 0,
      abandoned: 0,
    });
    const tombstone = db().store.get(path)!;
    expect(Object.keys(tombstone).sort()).toEqual(CONFIRMED_SENT_TOMBSTONE_KEYS);
    // The send is also stamped, uid-free, on the record this request produced.
    expect(db().store.get("users/kid/private/guardianship")).toMatchObject({
      consentRequestId: "reqr5",
      plusNoticeSentAtMillis: due,
    });
    expect(namesUid(tombstone, "kid")).toBe(false);
    expect(namesUid(tombstone, "captain")).toBe(false);
    expect(JSON.stringify(tombstone)).not.toContain("Speedy");
    expect(JSON.stringify(tombstone)).not.toContain("Hammers");
    expect(JSON.stringify(tombstone)).not.toContain("example.com");

    // The owner's device-pass behavior: a second click still says "Already confirmed".
    const second = await post(token);
    expect(second.statusCode).toBe(200);
    expect(second.body).toBe(consentEndpointPage("alreadyConfirmed", "en"));

    // The nightly job keeps the tombstone until the link would have expired anyway...
    await purgeFinishedConsentRequests(db() as never, due + 1);
    expect(db().store.get(path)).toEqual(tombstone);
    // ...then deletes it.
    expect(
      await purgeFinishedConsentRequests(db() as never, tombstone.expiresAtMillis as number)
    ).toEqual({ stripped: 0, deleted: 1 });
    expect(db().store.has(path)).toBe(false);
    expect(db().store.get("users/kid/private/guardianship")?.plusNoticeSentAtMillis).toBe(due);
    const third = await post(token);
    expect(third.statusCode).toBe(400);
    expect(third.body).toBe(consentEndpointPage("refused"));
  });

  it("a confirmed request whose link has already expired is deleted with its plus notice", async () => {
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/late`, fullRequest({
      status: "confirmed",
      confirmedAtMillis: 5_000,
      expiresAtMillis: 6_000,
    }));
    await sendDueConsentPlusNotices(db() as never, plusPass(5_000 + CONSENT_PLUS_NOTICE_DELAY_MS));
    expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/late`)).toBe(false);
  });

  it("an abandoned plus notice past the link's expiry deletes the request at once", async () => {
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/gaveup`, fullRequest({
      status: "confirmed",
      confirmedAtMillis: 5_000,
      expiresAtMillis: 6_000,
      plusNoticeAttempts: CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS - 1,
    }));
    const result = await sendDueConsentPlusNotices(db() as never, {
      ...plusPass(5_000 + CONSENT_PLUS_NOTICE_DELAY_MS),
      sendEmail: (async () => {
        throw new Error("hard bounce");
      }) as never,
    });
    expect(result.abandoned).toBe(1);
    expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/gaveup`)).toBe(false);
  });

  it("the nightly job deletes tombstones past their expiry and nothing else", async () => {
    const now = Date.now();
    const docs: Record<string, Record<string, unknown>> = {
      livePending: fullRequest({ status: "pending", expiresAtMillis: now + DAY }),
      lapsedPending: fullRequest({ status: "pending", expiresAtMillis: now - 1 }),
      awaitingPlus: fullRequest({ status: "confirmed", confirmedAtMillis: now - DAY }),
      liveTombstone: buildConsentRequestTombstone(
        fullRequest({ status: "confirmed", confirmedAtMillis: 1, plusNoticeSentAtMillis: 2 }),
        3
      ),
      expiredTombstone: buildConsentRequestTombstone(
        fullRequest({
          status: "confirmed",
          confirmedAtMillis: 1,
          plusNoticeSentAtMillis: 2,
          expiresAtMillis: now - 1,
        }),
        3
      ),
    };
    for (const [id, data] of Object.entries(docs)) {
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/${id}`, data);
    }

    expect(await purgeFinishedConsentRequests(db() as never, now)).toEqual({
      stripped: 0,
      deleted: 1,
    });

    expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/expiredTombstone`)).toBe(false);
    for (const id of ["livePending", "lapsedPending", "awaitingPlus", "liveTombstone"]) {
      expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${id}`)).toEqual(docs[id]);
    }
  });

  it("the nightly job is also the backstop for a final request an inline path left whole", async () => {
    const now = Date.now();
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/superseded`, fullRequest({ status: "superseded" }));
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/expired`, fullRequest({ status: "expired", expiresAtMillis: 1 }));
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/sentWhole`, fullRequest({
      status: "confirmed",
      confirmedAtMillis: now - DAY,
      plusNoticeSentAtMillis: now - 1,
      plusNoticeProviderMessageId: "msg_2",
    }));

    expect(await purgeFinishedConsentRequests(db() as never, now)).toEqual({
      stripped: 1,
      deleted: 2,
    });
    expect(consentRequestDocs().map(([path]) => path)).toEqual([
      `${CONSENT_REQUESTS_COLLECTION}/sentWhole`,
    ]);
    expect(Object.keys(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/sentWhole`)!).sort()).toEqual(
      CONFIRMED_SENT_TOMBSTONE_KEYS
    );
  });

  it("the retention verdict, pinned pure", () => {
    const now = 10_000;
    const confirmed = { status: "confirmed", confirmedAtMillis: 1, expiresAtMillis: now + 1 };
    expect(consentRequestRetentionAction({ status: "pending", expiresAtMillis: 1 }, now)).toBe("keep");
    expect(consentRequestRetentionAction(confirmed, now)).toBe("keep");
    expect(consentRequestRetentionAction({ ...confirmed, plusNoticeSentAtMillis: 2, childUserName: "x" }, now)).toBe("strip");
    expect(consentRequestRetentionAction({ ...confirmed, plusNoticeAbandonedAtMillis: 2, guardianUid: "g" }, now)).toBe("strip");
    expect(
      consentRequestRetentionAction(
        buildConsentRequestTombstone({ ...confirmed, plusNoticeSentAtMillis: 2, guardianUid: "g" }, 5),
        now
      )
    ).toBe("keep");
    expect(consentRequestRetentionAction({ ...confirmed, plusNoticeSentAtMillis: 2, expiresAtMillis: now }, now)).toBe("delete");
    expect(consentRequestRetentionAction({ ...confirmed, plusNoticeSentAtMillis: 2, expiresAtMillis: undefined }, now)).toBe("delete");
    expect(consentRequestRetentionAction({ status: "superseded", expiresAtMillis: now + 1 }, now)).toBe("delete");
    expect(consentRequestRetentionAction({ status: "expired" }, now)).toBe("delete");
  });

  it("deleting the CHILD's account leaves no consent request naming the child", async () => {
    const { familyId, requestId } = await childAwaiting(); // a live pending request for kid
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/otherFam`, fullRequest({
      status: "confirmed",
      confirmedAtMillis: Date.now() - DAY,
    }));
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/unrelated`, fullRequest({
      childUserId: "someoneElse",
      guardianUid: "otherGuardian",
      status: "pending",
    }));
    const unrelated = structuredClone(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/unrelated`));
    expect(findLiveConsentRequest(db(), { familyId, childUserId: "kid" })).not.toBeNull();

    await executeAccountDeletionForUser(db() as never, {
      userId: "kid",
      actorId: "kid",
      clientMetadata: null,
    });

    expect(consentRequestDocs().filter(([, data]) => namesUid(data, "kid"))).toEqual([]);
    expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/unrelated`)).toEqual(unrelated);
    // The awaiting_guardian row its request kept live is retired with it, as the expiry
    // sweep would have — nothing else would ever retire it once the request is gone — and,
    // now decided, deleted with the rest of the account's rows (R9 / FR-50).
    expect(db().store.has(`families/${familyId}/pending/${requestId}`)).toBe(false);
  });

  it("deleting the GUARDIAN's account leaves no consent request naming the guardian; a pending one expires", async () => {
    const { familyId, requestId } = await childAwaiting(); // pending, guardian = captain
    const pending = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const pendingPath = `${CONSENT_REQUESTS_COLLECTION}/${pending.requestId}`;
    db().seed(`${CONSENT_REQUESTS_COLLECTION}/awaitingPlus`, fullRequest({
      childUserId: "kid2",
      status: "confirmed",
      confirmedAtMillis: Date.now() - DAY,
    }));
    db().seed("users/kid2/private/guardianship", { consentRequestId: "awaitingPlus" });

    const now = Date.now();
    const result = await retireConsentRequestsForDeletedUser(db() as never, "captain", now);
    expect(result).toEqual({ deleted: 0, stripped: 1, expired: 1 });
    expect(consentRequestDocs().filter(([, data]) => namesUid(data, "captain"))).toEqual([]);

    // The pending request: guardian gone, link now expired, still pending for the sweep.
    const expired = db().store.get(pendingPath)!;
    expect(expired.status).toBe("pending");
    expect(expired.guardianEmail).toBe("__delete__");
    expect(expired.guardianUid).toBe("__delete__");
    expect(expired["emailDelivery.providerMessageId"]).toBe("__delete__");
    expect(expired.expiresAtMillis).toBe(now);
    // The confirmed one: its plus notice can no longer go out — abandoned, then stripped.
    const tombstone = db().store.get(`${CONSENT_REQUESTS_COLLECTION}/awaitingPlus`)!;
    expect(tombstone.plusNoticeAbandonedAtMillis).toBe(now);
    expect(namesUid(tombstone, "kid2")).toBe(false);
    expect(db().store.get("users/kid2/private/guardianship")?.plusNoticeAbandonedAtMillis).toBe(now);

    // The sweep then runs refusal-by-silence: request deleted, row retired, child deleted.
    await sweepExpiredConsentRequests(db() as never, now + 1);
    expect(db().store.has(pendingPath)).toBe(false);
    // Retired, then deleted with the child's account (R9 / FR-50).
    expect(db().store.has(`families/${familyId}/pending/${requestId}`)).toBe(false);
    expect(db().store.has("users/kid")).toBe(false);
  });

  it("an abandoned plus notice stays a reconcile finding after its request is deleted", async () => {
    const { familyId } = await childAwaiting();
    const token = liveToken(familyId, "reqab");
    const path = `${CONSENT_REQUESTS_COLLECTION}/reqab`;
    expect((await post(token)).statusCode).toBe(200);
    const confirmed = db().store.get(path)!;
    db().store.set(path, {
      ...confirmed,
      plusNoticeAttempts: CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS - 1,
    });

    // Abandoned only after the link expired: the request is deleted at once.
    const late = (confirmed.expiresAtMillis as number) + 1;
    const result = await sendDueConsentPlusNotices(db() as never, {
      ...plusPass(late),
      sendEmail: (async () => {
        throw new Error("hard bounce");
      }) as never,
    });
    expect(result.abandoned).toBe(1);
    expect(db().store.has(path)).toBe(false);
    expect(db().store.get("users/kid/private/guardianship")).toMatchObject({
      consentRequestId: "reqab",
      plusNoticeAbandonedAtMillis: late,
    });

    const reconcile = await reconcileConsentRecords(db() as never, { nowMillis: late });
    expect(reconcile.plusNoticeAbandoned).toEqual(["reqab"]);
  });

  it("a request deleted mid-pass does not end the plus-notice pass", async () => {
    for (const [id, email] of [
      ["first", "a@example.com"],
      ["second", "b@example.com"],
    ]) {
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/${id}`, fullRequest({
        status: "confirmed",
        confirmedAtMillis: 5_000,
        guardianEmail: email,
      }));
    }
    const result = await sendDueConsentPlusNotices(db() as never, {
      ...plusPass(5_000 + CONSENT_PLUS_NOTICE_DELAY_MS),
      sendEmail: (async (params: { to: string }) => {
        if (params.to === "a@example.com") {
          // The child's account deletion lands while this send is failing.
          db().store.delete(`${CONSENT_REQUESTS_COLLECTION}/first`);
          throw new Error("resend 503");
        }
        return { providerMessageId: "msg_ok" };
      }) as never,
    });
    expect(result).toEqual({ sent: 1, failed: 1, abandoned: 0 });
    expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/first`)).toBe(false);
    expect(Object.keys(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/second`)!).sort()).toEqual(
      CONFIRMED_SENT_TOMBSTONE_KEYS
    );
  });

  it("a request deleted between the decision and the commit gets the 409 not-pending page", async () => {
    const { familyId } = await childAwaiting();
    const token = liveToken(familyId, "reqrc");
    const firestore = db();
    const original = firestore.runTransaction.bind(firestore);
    const spy = vi.spyOn(firestore, "runTransaction").mockImplementationOnce((async (
      update: never
    ) => {
      const decided = await original(update);
      // A supersede, decline or child deletion lands right after the decision.
      firestore.store.delete(`${CONSENT_REQUESTS_COLLECTION}/reqrc`);
      return decided;
    }) as never);
    try {
      const response = await post(token);
      expect(response.statusCode).toBe(409);
      expect(response.body).toBe(confirmationFailurePage("request_not_pending", "en"));
    } finally {
      spy.mockRestore();
    }
    expect(db().store.has(`families/${familyId}/members/kid`)).toBe(false);
    expect(grantedRows()).toEqual([]);
  });

  it("the commit refuses on its own read when the link lapsed or the guardian is gone", async () => {
    const { familyId } = await childAwaiting();
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const path = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
    const ref = db().collection(CONSENT_REQUESTS_COLLECTION).doc(found.requestId) as never;
    // The endpoint's snapshot, read while the request was still whole.
    const request: ConfirmableRequest = {
      familyId,
      childUserId: "kid",
      joinRequestId: found.data.joinRequestId as string,
      guardianUid: "captain",
      guardianRole: "creator",
      newRole: "scout",
      expectedAgeOutYearMonth: null,
      assuranceLevel: 1,
    };
    const whole = structuredClone(db().store.get(path)!);

    // The guardian's account deletion: uid gone, expiry brought to now.
    const deletedAt = Date.now();
    await retireConsentRequestsForDeletedUser(db() as never, "captain", deletedAt);
    expect(
      await commitGuardianConfirmation(db() as never, ref, request, deletedAt + 1)
    ).toMatchObject({ committed: false, reason: "request_not_pending" });

    // Each half alone refuses too: a lapsed link, and a missing guardian uid.
    db().store.set(path, { ...whole, expiresAtMillis: deletedAt - 1 });
    expect(
      await commitGuardianConfirmation(db() as never, ref, request, deletedAt)
    ).toMatchObject({ committed: false, reason: "request_not_pending" });
    const { guardianUid: _gone, ...noGuardian } = whole;
    db().store.set(path, noGuardian);
    expect(
      await commitGuardianConfirmation(db() as never, ref, request, deletedAt)
    ).toMatchObject({ committed: false, reason: "request_not_pending" });

    expect(db().store.has("users/kid/private/guardianship")).toBe(false);
    expect(db().store.has(`families/${familyId}/members/kid`)).toBe(false);
    expect(grantedRows()).toEqual([]);
  });

  it("the guardian phase runs inside account deletion", async () => {
    await childAwaiting();
    await executeAccountDeletionForUser(db() as never, {
      userId: "captain",
      actorId: "captain",
      clientMetadata: null,
    });
    expect(consentRequestDocs()).toHaveLength(1);
    expect(consentRequestDocs().filter(([, data]) => namesUid(data, "captain"))).toEqual([]);
  });
});

describe("L41: the plus notice's outcome is also one consent audit row, ids only", () => {
  const DAY = 24 * 60 * 60 * 1000;
  const PATH = `${CONSENT_REQUESTS_COLLECTION}/reqL41`;

  function seedConfirmed(): number {
    const confirmedAtMillis = Date.now() - DAY;
    db().seed(PATH, {
      kind: "join_admission",
      familyId: "famL",
      childUserId: "kidL",
      joinRequestId: "rowL",
      guardianUid: "parentL",
      guardianRole: "creator",
      guardianEmail: "parent@example.com",
      childUserName: "Speedy",
      noticeFamilyName: "Rivera",
      nonceHash: hashConsentNonce("cd".repeat(16)),
      attempts: 0,
      requestedAtMillis: confirmedAtMillis - 1_000,
      expiresAtMillis: Date.now() + DAY,
      method: "email_plus",
      assuranceLevel: 1,
      noticeLanguage: "en",
      status: "confirmed",
      confirmedAtMillis,
      ...launchEvidence(),
    });
    db().seed("users/kidL/private/guardianship", { consentRequestId: "reqL41" });
    return confirmedAtMillis;
  }

  function plusNoticeRows(): Record<string, unknown>[] {
    return [...db().store.entries()]
      .filter(
        ([path, data]) =>
          path.startsWith("audit_logs/") && data.eventType === "AUDIT_PARENTAL_CONSENT_PLUS_NOTICE"
      )
      .map(([, data]) => data);
  }

  function expectIdsOnly(row: Record<string, unknown>, reason: string): void {
    expect(row).toMatchObject({
      actorId: "parentL",
      subjectType: "user",
      subjectId: "kidL",
      metadata: { consentRequestId: "reqL41", method: "email_plus", reason },
    });
    expect(Object.keys(row).sort()).toEqual(
      ["actorId", "createdAt", "eventType", "metadata", "subjectId", "subjectType"]
    );
    expect(Object.keys(row.metadata as object).sort()).toEqual(["consentRequestId", "method", "reason"]);
    const text = JSON.stringify(row);
    for (const personal of ["example.com", "Speedy", "Rivera"]) expect(text).not.toContain(personal);
  }

  function pass(nowMillis: number, sendEmail: () => Promise<unknown>) {
    return { nowMillis, delayMillis: CONSENT_PLUS_NOTICE_DELAY_MS, envLabel: "", sendEmail: sendEmail as never };
  }

  it("sent: one row naming the parent, the child and the request", async () => {
    const due = seedConfirmed() + CONSENT_PLUS_NOTICE_DELAY_MS;
    const result = await sendDueConsentPlusNotices(db() as never, pass(due, async () => ({ providerMessageId: "m" })));
    expect(result.sent).toBe(1);
    const rows = plusNoticeRows();
    expect(rows).toHaveLength(1);
    expectIdsOnly(rows[0], "plus_notice_sent");
  });

  it("given up after the last failed attempt: one row", async () => {
    const due = seedConfirmed() + CONSENT_PLUS_NOTICE_DELAY_MS;
    db().store.set(PATH, { ...db().store.get(PATH)!, plusNoticeAttempts: CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS - 1 });
    const result = await sendDueConsentPlusNotices(db() as never, pass(due, async () => {
      throw new Error("hard bounce");
    }));
    expect(result.abandoned).toBe(1);
    const rows = plusNoticeRows();
    expect(rows).toHaveLength(1);
    expectIdsOnly(rows[0], "plus_notice_abandoned");
  });

  it("a failed attempt that is retried later writes no row", async () => {
    const due = seedConfirmed() + CONSENT_PLUS_NOTICE_DELAY_MS;
    const result = await sendDueConsentPlusNotices(db() as never, pass(due, async () => {
      throw new Error("resend 503");
    }));
    expect(result.failed).toBe(1);
    expect(plusNoticeRows()).toHaveLength(0);
  });

  it("given up because the parent's account is deleted: one row", async () => {
    seedConfirmed();
    await retireConsentRequestsForDeletedUser(db() as never, "parentL", Date.now());
    const rows = plusNoticeRows();
    expect(rows).toHaveLength(1);
    expectIdsOnly(rows[0], "plus_notice_abandoned");
    // A second deletion pass finds no request naming the parent and writes nothing.
    await retireConsentRequestsForDeletedUser(db() as never, "parentL", Date.now());
    expect(plusNoticeRows()).toHaveLength(1);
  });

  it("run twice: one row for one notice", async () => {
    const due = seedConfirmed() + CONSENT_PLUS_NOTICE_DELAY_MS;
    const send = async () => ({ providerMessageId: "m" });
    await sendDueConsentPlusNotices(db() as never, pass(due, send));
    await sendDueConsentPlusNotices(db() as never, pass(due + 900_000, send));
    // A late second finish with the same stamp. By now the request is a tombstone: it
    // keeps the sent stamp but no child id, so either check stops a second row here. The
    // stamp check alone (request still names the child) is covered by the next test.
    await finishConsentRequest(db() as never, db().collection(CONSENT_REQUESTS_COLLECTION).doc("reqL41") as never, {
      nowMillis: due,
      patch: { plusNoticeSentAtMillis: due },
    });
    await purgeFinishedConsentRequests(db() as never, due + 2 * DAY);
    expect(plusNoticeRows()).toHaveLength(1);
  });

  it("a request that already holds an outcome stamp gets no second row, even while it still names the child", async () => {
    seedConfirmed();
    const stampedAt = Date.now() - 1_000;
    db().store.set(PATH, { ...db().store.get(PATH)!, plusNoticeSentAtMillis: stampedAt });
    await finishConsentRequest(db() as never, db().collection(CONSENT_REQUESTS_COLLECTION).doc("reqL41") as never, {
      nowMillis: Date.now(),
      patch: { plusNoticeSentAtMillis: stampedAt },
    });
    expect(plusNoticeRows()).toHaveLength(0);
  });

  it("the nightly purge alone writes no row", async () => {
    seedConfirmed();
    await purgeFinishedConsentRequests(db() as never, Date.now());
    expect(plusNoticeRows()).toHaveLength(0);
  });
});

// ---------------------------------------------------------------------------
// SRS L96 (owner 2026-12-16): Founder at consent
// ---------------------------------------------------------------------------

describe("L96: a child gets Founder at consent while the programme runs", () => {
  const PROGRAM_PATH = "app_config/founder_program";
  const CONSENT_ONLY = { __arrayUnion__: ["signedUpEquivalent"] };
  const BOTH_TAGS = { __arrayUnion__: ["signedUpEquivalent", "founder"] };

  /** Every document in the mark collection (owner 2026-12-16: the mark, by consent id). */
  const marks = () =>
    db().docPathsMatching((path) => path.startsWith(`${FOUNDER_CONSENT_FAILURES_COLLECTION}/`));
  const liveConsentRequestId = (familyId: string) =>
    findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!.requestId;

  /** The real commit at a chosen consent time (the endpoint passes Date.now()). */
  async function confirmAt(familyId: string, nowMillis: number) {
    const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
    const data = found.data;
    const request: ConfirmableRequest = {
      familyId,
      childUserId: "kid",
      joinRequestId: data.joinRequestId as string,
      guardianUid: data.guardianUid as string,
      guardianRole: (data.guardianRole as string) ?? "captain",
      newRole: (data.newRole as string) ?? "scout",
      expectedAgeOutYearMonth: null,
      assuranceLevel: 1,
      kind: "join_admission",
    };
    return commitGuardianConfirmation(
      db() as never,
      db().collection(CONSENT_REQUESTS_COLLECTION).doc(found.requestId) as never,
      request,
      nowMillis
    );
  }

  it("no programme record (the programme counts as on): both tags, in the one update", async () => {
    const { familyId } = await childAwaiting();
    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
    expect(outcome).toEqual({ committed: true });
    expect(db().store.get("users/kid")?.entitlementTags).toEqual(BOTH_TAGS);
    // No document of its own and no audit row for the tag.
    expect(
      [...db().store.values()].filter((d) => d.eventType === "founder_entitlement_granted")
    ).toEqual([]);
    expect(db().store.get(PROGRAM_PATH)).toBeUndefined();
    // A healthy consent: no mark, no failure log line.
    expect(marks()).toEqual([]);
    expect(holder.founderLogCalls).toEqual([]);
  });

  it("enabled false: only the consent tag", async () => {
    db().seed(PROGRAM_PATH, { enabled: false });
    const { familyId } = await childAwaiting();
    expect((await confirmGuardianConsent(db(), { familyId, childUserId: "kid" })).committed).toBe(true);
    expect(db().store.get("users/kid")?.entitlementTags).toEqual(CONSENT_ONLY);
  });

  it("endsAt before the consent's time: only the consent tag", async () => {
    const now = Date.now();
    db().seed(PROGRAM_PATH, { enabled: true, endsAt: now - 1 });
    const { familyId } = await childAwaiting();
    expect(await confirmAt(familyId, now)).toEqual({ committed: true });
    expect(db().store.get("users/kid")?.entitlementTags).toEqual(CONSENT_ONLY);
  });

  it("endsAt after the consent's time: both tags", async () => {
    const now = Date.now();
    db().seed(PROGRAM_PATH, { enabled: true, endsAt: new Date(now + 1).toISOString() });
    const { familyId } = await childAwaiting();
    expect(await confirmAt(familyId, now)).toEqual({ committed: true });
    expect(db().store.get("users/kid")?.entitlementTags).toEqual(BOTH_TAGS);
  });

  it("endsAt exactly the consent's time: ended, as isFounderProgramActive rules (endsAt <= now)", async () => {
    const now = Date.now();
    db().seed(PROGRAM_PATH, { enabled: true, endsAt: now });
    const { familyId } = await childAwaiting();
    expect(await confirmAt(familyId, now)).toEqual({ committed: true });
    expect(db().store.get("users/kid")?.entitlementTags).toEqual(CONSENT_ONLY);
  });

  it("a badly typed endsAt (the parse throws): the consent still commits, consent tag only, the code returned and the mark written", async () => {
    db().seed(PROGRAM_PATH, { enabled: true, endsAt: { toDate: "not a function" } });
    const { familyId, requestId } = await childAwaiting();
    const consentRequestId = liveConsentRequestId(familyId);
    const now = Date.now() - 5_000;
    const outcome = await confirmAt(familyId, now);
    expect(outcome).toEqual({ committed: true, founderDecisionError: "parse_failed" });
    const kid = db().store.get("users/kid")!;
    expect(kid.entitlementTags).toEqual(CONSENT_ONLY);
    expect(kid.activeFamilyId).toBe(familyId);
    expect(db().store.get(`families/${familyId}/members/kid`)?.isChild).toBe(true);
    expect(db().store.get(`families/${familyId}/pending/${requestId}`)?.status).toBe("approved");
    // The mark, against the consent request id: the consent's time and a fixed code, nothing else.
    expect(marks()).toEqual([`${FOUNDER_CONSENT_FAILURES_COLLECTION}/${consentRequestId}`]);
    expect(db().store.get(`${FOUNDER_CONSENT_FAILURES_COLLECTION}/${consentRequestId}`)).toEqual({
      founderDecisionFailedAtMillis: now,
      founderDecisionErrorCode: "parse_failed",
    });
    // One log line, called with the code and the consent's time only.
    expect(holder.founderLogCalls).toEqual([["parse_failed", now]]);
    // The commit sends nothing: the nightly job tells support (founderAtConsentFailures.ts).
    expect(holder.sentEmails).toEqual([]);
  });

  it("a programme record that cannot be READ: the consent still commits, consent tag only, code read_failed", async () => {
    const { FakeTransaction } = await import("./testSupport/fakeFirestore");
    const original = FakeTransaction.prototype.get;
    const spy = vi
      .spyOn(FakeTransaction.prototype, "get")
      .mockImplementation(function (this: unknown, ref: any) {
        if (ref?.path === PROGRAM_PATH) {
          return Promise.reject(new Error(`read failed at users/kid in families/x`));
        }
        return (original as any).call(this, ref);
      });
    try {
      const { familyId } = await childAwaiting();
      const consentRequestId = liveConsentRequestId(familyId);
      const now = Date.now();
      const outcome = await confirmAt(familyId, now);
      expect(outcome).toEqual({ committed: true, founderDecisionError: "read_failed" });
      expect(db().store.get("users/kid")?.entitlementTags).toEqual(CONSENT_ONLY);
      expect(db().store.get(`${FOUNDER_CONSENT_FAILURES_COLLECTION}/${consentRequestId}`)).toEqual({
        founderDecisionFailedAtMillis: now,
        founderDecisionErrorCode: "read_failed",
      });
      // No id and no raw error text reaches the log step.
      expect(holder.founderLogCalls).toEqual([["read_failed", now]]);
      const logged = JSON.stringify(holder.founderLogCalls);
      for (const forbidden of [consentRequestId, familyId, "kid", "read failed", "users/"]) {
        expect(logged).not.toContain(forbidden);
      }
    } finally {
      spy.mockRestore();
    }
  });

  it("the mark is in the very commit that holds the consent, not a later write (review 2026-12-16)", async () => {
    // Look at the database the moment each transaction commits: the first commit that shows
    // the child in the family must already show the mark. A mark written after the commit
    // (a separate set) would pass the failed-commit test below but fails here.
    db().seed(PROGRAM_PATH, { enabled: true, endsAt: { toDate: "not a function" } });
    const { familyId } = await childAwaiting();
    const consentRequestId = liveConsentRequestId(familyId);
    const markPath = `${FOUNDER_CONSENT_FAILURES_COLLECTION}/${consentRequestId}`;
    const { FakeTransaction } = await import("./testSupport/fakeFirestore");
    const original = FakeTransaction.prototype.commit;
    const seen: Array<{ consent: boolean; mark: boolean }> = [];
    const spy = vi.spyOn(FakeTransaction.prototype, "commit").mockImplementation(function (this: unknown) {
      (original as any).call(this);
      seen.push({
        consent: db().store.get("users/kid")?.activeFamilyId === familyId,
        mark: db().store.get(markPath) !== undefined,
      });
    });
    try {
      expect(await confirmAt(familyId, Date.now())).toEqual({ committed: true, founderDecisionError: "parse_failed" });
    } finally {
      spy.mockRestore();
    }
    const first = seen.find((commit) => commit.consent);
    expect(first).toEqual({ consent: true, mark: true });
  });

  it("the mark rides the consent's own commit: a failed commit leaves neither the consent nor the mark", async () => {
    db().seed(PROGRAM_PATH, { enabled: true, endsAt: { toDate: "not a function" } });
    const { familyId } = await childAwaiting();
    db().failNextCommit({ message: "commit refused" });
    await expect(confirmAt(familyId, Date.now())).rejects.toThrow("commit refused");
    expect(db().store.get("users/kid")?.activeFamilyId).not.toBe(familyId);
    expect(marks()).toEqual([]);
    expect(holder.founderLogCalls).toEqual([]);
  });

  it("the mark survives the strip and the deletion of its consent request (R5)", async () => {
    db().seed(PROGRAM_PATH, { enabled: true, endsAt: { toDate: "not a function" } });
    const { familyId } = await childAwaiting();
    const consentRequestId = liveConsentRequestId(familyId);
    const now = Date.now();
    await confirmAt(familyId, now);
    const markPath = `${FOUNDER_CONSENT_FAILURES_COLLECTION}/${consentRequestId}`;
    const mark = db().store.get(markPath);
    const requestRef = db().collection(CONSENT_REQUESTS_COLLECTION).doc(consentRequestId) as never;

    // The follow-up notice goes out while the link is still live: the request is stripped.
    expect(
      await finishConsentRequest(db() as never, requestRef, {
        nowMillis: now + 1,
        patch: { plusNoticeSentAtMillis: now + 1 },
      })
    ).toBe("strip");
    expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${consentRequestId}`)?.strippedAtMillis).toBe(now + 1);
    expect(db().store.get(markPath)).toEqual(mark);

    // The link lapses: the tombstone is deleted, the mark stays until the owner's fix.
    const expiresAt = db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${consentRequestId}`)!.expiresAtMillis as number;
    expect(await finishConsentRequest(db() as never, requestRef, { nowMillis: expiresAt + 1 })).toBe("delete");
    expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/${consentRequestId}`)).toBeUndefined();
    expect(db().store.get(markPath)).toEqual(mark);
  });

  it("uses the consent's own time, not the wall clock (review 2026-12-16)", async () => {
    // Ended a day ago by the wall clock, still running at a consent two days ago: the
    // consent's time decides. With `new Date()` in place of the consent time this fails.
    const day = 24 * 60 * 60 * 1000;
    db().seed(PROGRAM_PATH, { enabled: true, endsAt: Date.now() - day });
    const { familyId } = await childAwaiting();
    expect(await confirmAt(familyId, Date.now() - 2 * day)).toEqual({ committed: true });
    expect(db().store.get("users/kid")?.entitlementTags).toEqual(BOTH_TAGS);
  });

  describe("member_flag (a member marked as a child later) gets no founder tag (review 2026-12-16)", () => {
    function seedFlaggedMember(): void {
      db().seed("families/famM", { name: "The Ms", creatorId: "captain", status: "active" });
      db().seed("families/famM/members/captain", { role: "creator" });
      db().seed("users/flagged", {
        userName: "Flagged",
        isChildAccount: true,
        activeFamilyId: "famM",
        entitlementTags: ["signedUpEquivalent"],
      });
      db().seed("families/famM/members/flagged", { role: "scout", isChild: true, consentPending: true });
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/mfL96`, {
        kind: "member_flag",
        familyId: "famM",
        childUserId: "flagged",
        guardianUid: "captain",
        guardianRole: "creator",
        guardianEmail: "captain@example.com",
        expectedAgeOutYearMonth: 203801,
        status: "pending",
        expiresAtMillis: Date.now() + 60_000,
        method: "email_plus",
        assuranceLevel: 1,
        ...launchEvidence(),
      });
    }

    it.each([
      ["the programme running (no record)", undefined],
      ["a badly typed record", { enabled: true, endsAt: { toDate: "not a function" } }],
    ])("%s: tags unchanged, no founderDecisionError", async (_label, record) => {
      if (record) db().seed(PROGRAM_PATH, record);
      seedFlaggedMember();
      const outcome = await confirmGuardianConsent(db(), { familyId: "famM", childUserId: "flagged" });
      expect(outcome).toEqual({ committed: true });
      expect(db().store.get("users/flagged")?.entitlementTags).toEqual(["signedUpEquivalent"]);
      expect(db().store.get("users/flagged/private/guardianship")?.familyId).toBe("famM");
      expect(marks()).toEqual([]);
    });
  });

  describe("every refusal is unchanged and writes no founder tag (programme running)", () => {
    const cases: Array<[string, (familyId: string, requestId: string) => void]> = [
      ["child_gone", () => db().store.delete("users/kid")],
      ["already_member", (familyId) =>
        db().store.set("users/kid", { ...db().store.get("users/kid")!, activeFamilyId: familyId })],
      ["other_family", () =>
        db().store.set("users/kid", { ...db().store.get("users/kid")!, activeFamilyId: "elsewhere" })],
      ["row_gone", (familyId, requestId) => {
        const rowPath = `families/${familyId}/pending/${requestId}`;
        db().store.set(rowPath, { ...db().store.get(rowPath)!, status: "declined" });
      }],
      ["missing_age_out_marker", () => {
        const { ageOutYearMonth: _drop, ...rest } = db().store.get("users/kid")!;
        void _drop;
        db().store.set("users/kid", rest);
      }],
      ["scope_selection_invalid", (familyId) => {
        const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
        const path = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
        db().store.set(path, { ...db().store.get(path)!, scopeVector: "corrupt" });
      }],
    ];

    it.each(cases)("%s (with a badly typed record: still no mark, no log line)", async (reason, breakIt) => {
      db().seed(PROGRAM_PATH, { enabled: true, endsAt: { toDate: "not a function" } });
      const { familyId, requestId } = await childAwaiting();
      breakIt(familyId, requestId);
      const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
      expect(outcome).toEqual({ committed: false, reason });
      expect(db().store.get("users/kid")?.entitlementTags).toBeUndefined();
      expect(marks()).toEqual([]);
      expect(holder.founderLogCalls).toEqual([]);
    });

    it("request_not_pending (a second click): the first commit's tags only, nothing more", async () => {
      const { familyId } = await childAwaiting();
      const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
      expect((await confirmGuardianConsent(db(), { familyId, childUserId: "kid" })).committed).toBe(true);
      const before = db().store.get("users/kid");
      // A badly typed record now must not produce an error on a refusal either.
      db().seed(PROGRAM_PATH, { endsAt: { toDate: 1 } });
      const again = await commitGuardianConfirmation(
        db() as never,
        db().collection(CONSENT_REQUESTS_COLLECTION).doc(found.requestId) as never,
        {
          familyId,
          childUserId: "kid",
          joinRequestId: found.data.joinRequestId as string,
          guardianUid: "captain",
          guardianRole: "creator",
          newRole: "scout",
          expectedAgeOutYearMonth: null,
          assuranceLevel: 1,
          kind: "join_admission",
        },
        Date.now()
      );
      expect(again).toEqual({ committed: false, reason: "request_not_pending" });
      expect(db().store.get("users/kid")).toEqual(before);
      expect(marks()).toEqual([]);
      expect(holder.founderLogCalls).toEqual([]);
    });
  });

  describe("the endpoint: no e-mail and no secret; the mark is the record (owner 2026-12-16)", () => {
    function fakeResponse() {
      const calls: { statusCode?: number; body?: string } = {};
      const res = {
        set: () => res,
        status(code: number) {
          calls.statusCode = code;
          return res;
        },
        send(body: string) {
          calls.body = body;
          return res;
        },
      };
      return { res, calls };
    }

    async function postLive(familyId: string) {
      const found = findLiveConsentRequest(db(), { familyId, childUserId: "kid" })!;
      const from = `${CONSENT_REQUESTS_COLLECTION}/${found.requestId}`;
      db().store.set(`${CONSENT_REQUESTS_COLLECTION}/reqfounder`, db().store.get(from)!);
      db().store.delete(from);
      const token = formatConsentToken("reqfounder", found.data.pendingLinkNonce as string);
      const { res, calls } = fakeResponse();
      await confirmParentalConsent({ method: "POST", body: { t: token }, query: {} } as never, res as never);
      return calls;
    }

    const supportEmails = () => holder.sentEmails.filter((e) => e.to === "support@roadtriproyale.com");

    it("holds no secret: a plain onRequest, as before L96", () => {
      const endpoint = (confirmParentalConsent as unknown as { __endpoint: Record<string, unknown> }).__endpoint;
      expect(endpoint.httpsTrigger).toBeDefined();
      expect(endpoint.secretEnvironmentVariables ?? []).toEqual([]);
      // The probe sees secrets where they are bound (the plus-notice job holds both).
      const plus = (deliverConsentPlusNotices as unknown as { __endpoint: Record<string, unknown> }).__endpoint;
      expect((plus.secretEnvironmentVariables as Array<{ key: string }>).map((s) => s.key).sort()).toEqual([
        "RESEND_API_KEY",
        "WELCOME_EMAIL_FROM",
      ]);
    });

    it("a working programme record: 200, both tags, no mark, no support e-mail", async () => {
      const { familyId } = await childAwaiting();
      const calls = await postLive(familyId);
      expect(calls.statusCode).toBe(200);
      expect(db().store.get("users/kid")?.entitlementTags).toEqual(BOTH_TAGS);
      expect(marks()).toEqual([]);
      expect(supportEmails()).toEqual([]);
    });

    it("a badly typed record: 200, consent tag only, the mark against the request id, no e-mail at all", async () => {
      db().seed(PROGRAM_PATH, { enabled: true, endsAt: { toDate: "not a function" } });
      const { familyId } = await childAwaiting();
      const before = Date.now();
      const sentBefore = holder.sentEmails.length;
      const calls = await postLive(familyId);
      expect(calls.statusCode).toBe(200);
      expect(db().store.get("users/kid")?.activeFamilyId).toBe(familyId);
      expect(db().store.get("users/kid")?.entitlementTags).toEqual(CONSENT_ONLY);
      expect(marks()).toEqual([`${FOUNDER_CONSENT_FAILURES_COLLECTION}/reqfounder`]);
      const mark = db().store.get(`${FOUNDER_CONSENT_FAILURES_COLLECTION}/reqfounder`)!;
      expect(Object.keys(mark).sort()).toEqual(["founderDecisionErrorCode", "founderDecisionFailedAtMillis"]);
      expect(mark.founderDecisionErrorCode).toBe("parse_failed");
      expect(mark.founderDecisionFailedAtMillis).toBeGreaterThanOrEqual(before);
      expect(holder.sentEmails.length).toBe(sentBefore);
      expect(holder.founderLogCalls).toEqual([["parse_failed", mark.founderDecisionFailedAtMillis]]);
    });

    it("the programme on writes exactly what it writes when off: same count, same documents, one audit row (review 2026-12-16)", async () => {
      // The tag rides in the one existing update of users/kid: no second write, no new
      // document, no audit row of its own, anywhere in the endpoint.
      const seeded = new Map([...db().store.entries()].map(([k, v]) => [k, structuredClone(v)]));
      const shapes: Array<{ writes: number; paths: string[] }> = [];
      for (const record of [undefined, { enabled: false }]) {
        db().store.clear();
        for (const [k, v] of seeded) db().store.set(k, structuredClone(v));
        if (record) db().seed(PROGRAM_PATH, record);
        const { familyId } = await childAwaiting();
        const before = new Map([...db().store.entries()].map(([k, v]) => [k, JSON.stringify(v)]));
        const writesBefore = db().writeCount;
        expect((await postLive(familyId)).statusCode).toBe(200);
        const changed = [...before.keys(), ...db().store.keys()].filter(
          (k, i, all) =>
            all.indexOf(k) === i && before.get(k) !== JSON.stringify(db().store.get(k) ?? null)
        );
        const auditRows = changed.filter((k) => k.startsWith("audit_logs/"));
        expect(auditRows).toHaveLength(1);
        expect(db().store.get(auditRows[0])?.subjectId).toBe("kid");
        expect(db().store.get(auditRows[0])?.eventType).toBe("AUDIT_PARENTAL_CONSENT_GRANTED");
        shapes.push({
          writes: db().writeCount - writesBefore,
          paths: changed.map((k) => k.split(familyId).join("F").replace(/auto_\d+/g, "auto")).sort(),
        });
      }
      expect(db().store.get("users/kid")?.entitlementTags).toEqual(CONSENT_ONLY);
      expect(shapes[0]).toEqual(shapes[1]);
    });
  });
});

// ---------------------------------------------------------------------------
// SRS L125: the guardian's confirmation of a join can make an account a child that was not
// marked before (the captain approves with isChild: true). The child's account never holds
// the month the player turns 18, so the follow-ups delete users/{uid}/private/age, best effort.
// ---------------------------------------------------------------------------

describe("L125: the guardian's confirmation removes the child's private/age record", () => {
  /** An account that is not marked as a child but carries the age-out marker and the record. */
  function seedUnmarkedKidWithAgeRecord(): void {
    db().seed("users/kid", {
      userName: "Speedy",
      avatarId: "scout_otter",
      ageOutYearMonth: 203703,
    });
    db().seed("users/kid/private/age", { adultYearMonth: 203105 });
    // SRS L126 ("Adults only"): the guardian is an adult, so this record is a passed month.
    // It is here to show that the confirmation removes the child's record only.
    db().seed("users/captain/private/age", { adultYearMonth: 202001 });
  }

  it("an account that held the record becomes a child by the confirmation and has no record afterwards", async () => {
    seedUnmarkedKidWithAgeRecord();
    const { familyId } = await childAwaiting();
    expect(db().store.has("users/kid/private/age")).toBe(true);

    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });

    expect(outcome.committed).toBe(true);
    expect(db().store.get("users/kid")?.isChildAccount).toBe(true);
    expect(db().store.has("users/kid/private/age")).toBe(false);
    expect(db().store.get("users/captain/private/age")).toEqual({ adultYearMonth: 202001 });
  });

  it("a failing delete does not fail the confirmation", async () => {
    seedUnmarkedKidWithAgeRecord();
    const { familyId } = await childAwaiting();
    const originalDelete = FakeDocumentRef.prototype.delete;
    const spy = vi
      .spyOn(FakeDocumentRef.prototype, "delete")
      .mockImplementation(async function (this: FakeDocumentRef) {
        if (this.path === "users/kid/private/age") throw new Error("simulated delete failure");
        return originalDelete.call(this);
      });
    try {
      const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });

      expect(outcome.committed).toBe(true);
      expect(db().store.get("users/kid")?.isChildAccount).toBe(true);
      expect(db().store.get("users/kid")?.activeFamilyId).toBe(familyId);
      expect(db().store.get(`families/${familyId}/members/kid`)?.isChild).toBe(true);
      expect(spy.mock.contexts.some((ref) => (ref as FakeDocumentRef).path === "users/kid/private/age")).toBe(true);
    } finally {
      spy.mockRestore();
    }
  });
});
