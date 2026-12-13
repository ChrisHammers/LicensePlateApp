/**
 * The welcome trigger (onUserProfileSendWelcomeEmail) writes the e-mail in the language the
 * app saved on users/{uid}/private/contact (owner, 2026-12-12), and the language changes
 * nothing about WHETHER it is sent: the e-mail-changed test, the child suppression and
 * once per account still decide that. Run against FakeFirestore; the provider call is
 * captured, never sent.
 */

import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";

const holder = vi.hoisted(() => ({
  db: undefined as any,
  sentEmails: [] as Array<Record<string, any>>,
}));

vi.mock("./utils/email", () => ({
  sendTransactionalEmail: async (params: Record<string, any>) => {
    holder.sentEmails.push(params);
    return { providerMessageId: "msg_test" };
  },
}));

vi.mock("./audit", () => ({
  writeAuditLog: vi.fn(async () => undefined),
}));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
  };
  const auth: any = () => ({
    getUser: async (uid: string) => ({ uid, email: `${uid}@example.test` }),
  });
  return { default: { firestore, auth }, firestore, auth };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { onUserProfileSendWelcomeEmail } from "./welcomeEmail";
import { WELCOME_EMAIL_START_TRIP_URLS, WELCOME_EMAIL_STRINGS } from "./welcomeEmailStrings";

type Data = Record<string, unknown>;

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

function snapshot(data: Data | null) {
  return { exists: data !== null, data: () => (data === null ? undefined : data) };
}

async function runTrigger(uid: string, before: Data | null, after: Data | null): Promise<void> {
  await (onUserProfileSendWelcomeEmail as unknown as {
    run: (change: unknown, context: unknown) => Promise<void>;
  }).run({ before: snapshot(before), after: snapshot(after) }, { params: { userId: uid } });
}

const savedEnv = { ...process.env };

beforeEach(() => {
  db().store.clear();
  holder.sentEmails.length = 0;
  process.env.GCLOUD_PROJECT = "demo-test";
  process.env.RESEND_API_KEY = "test-key";
  process.env.WELCOME_EMAIL_FROM = "noreply@example.test";
});

afterEach(() => {
  process.env = { ...savedEnv };
});

describe("onUserProfileSendWelcomeEmail — the app's language", () => {
  it.each([
    ["es", "es"],
    ["fr", "fr"],
    ["en", "en"],
    [undefined, "en"],
    ["de", "en"],
    ["fr-CA", "en"],
  ] as const)("contact language %s sends the %s e-mail", async (language, expected) => {
    db().seed("users/u1", { userName: "Alex" });
    const contact: Data = { email: "u1@example.test" };
    if (language !== undefined) contact.language = language;
    await runTrigger("u1", null, contact);
    expect(holder.sentEmails).toHaveLength(1);
    const strings = WELCOME_EMAIL_STRINGS[expected];
    expect(holder.sentEmails[0].subject).toBe(strings.subject);
    expect(holder.sentEmails[0].text).toContain(strings.lede);
    expect(holder.sentEmails[0].text).toContain(strings.pageLinksLeadIn);
  });

  it("a language change alone (same e-mail) sends nothing", async () => {
    db().seed("users/u1", { userName: "Alex" });
    await runTrigger(
      "u1",
      { email: "u1@example.test", language: "en" },
      { email: "u1@example.test", language: "fr" }
    );
    expect(holder.sentEmails).toHaveLength(0);
  });

  it("a child account gets no e-mail whatever language the record holds", async () => {
    db().seed("users/kid", { userName: "Kid", isChildAccount: true });
    await runTrigger("kid", null, { email: "kid@example.test", language: "es" });
    expect(holder.sentEmails).toHaveLength(0);
    expect(db().store.get("users/kid/private/welcomeEmail")).toBeUndefined();
  });

  it("is still sent once per account", async () => {
    db().seed("users/u1", { userName: "Alex" });
    await runTrigger("u1", null, { email: "first@example.test", language: "es" });
    await runTrigger(
      "u1",
      { email: "first@example.test", language: "es" },
      { email: "second@example.test", language: "fr" }
    );
    expect(holder.sentEmails).toHaveLength(1);
    expect(holder.sentEmails[0].subject).toBe(WELCOME_EMAIL_STRINGS.es.subject);
  });
});

describe("onUserProfileSendWelcomeEmail — the start-trip button (L73)", () => {
  it.each([
    ["es", "https://roadtriproyale.com/es-419/start-trip"],
    ["fr", "https://roadtriproyale.com/fr-CA/start-trip"],
    ["en", "https://roadtriproyale.com/start-trip"],
    [undefined, "https://roadtriproyale.com/start-trip"],
  ] as const)("contact language %s sends the button to %s", async (language, url) => {
    db().seed("users/u1", { userName: "FrenchGuy", firstName: "Frenchy" });
    const contact: Data = { email: "u1@example.test" };
    if (language !== undefined) contact.language = language;
    await runTrigger("u1", null, contact);
    expect(holder.sentEmails).toHaveLength(1);
    const sent = holder.sentEmails[0];
    expect(Object.values(WELCOME_EMAIL_START_TRIP_URLS)).toContain(url);
    expect([...String(sent.html).matchAll(/href="([^"]*start-trip[^"]*)"/g)].map((m) => m[1])).toEqual([url]);
    expect(String(sent.text).split("\n")).toContain(url);
  });
});
