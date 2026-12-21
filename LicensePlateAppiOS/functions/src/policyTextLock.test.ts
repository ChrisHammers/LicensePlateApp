import { createHash } from "crypto";
import { readFileSync } from "fs";
import { dirname, join } from "path";
import { fileURLToPath } from "url";
import { describe, expect, it } from "vitest";
import {
  CONSENT_POLICY_VERSIONS,
  PRIVACY_POLICY_TEXT_HASH,
  TERMS_OF_SERVICE_TEXT_HASH,
} from "./childAccountCore";

/**
 * Policy-text lock (the owner's word of 2026-12-20: a test that refuses a text change
 * unless its label changes with it).
 *
 * `CONSENT_POLICY_VERSIONS` stamps every consent record with the label of the Privacy
 * Policy and of the Terms of Service the parent was shown. Until this lock, nothing
 * noticed when a sentence of either changed. This test hashes the LIVE text of both
 * screens, in English, Spanish and French, and compares it with the two recorded hashes:
 *
 *   - every `"...".localized` literal inside `struct TermsView` / `struct PrivacyView`
 *     (`LicensePlateApp/Views/App Settings/HelpAboutView.swift`). The literal is the
 *     English text and the key of its Spanish and French copies;
 *   - for the Privacy Policy also every `privacy.*` key of `Localizable.strings` (section
 *     12 and the date line).
 *
 * A changed, added or removed sentence in any of the three languages moves the hash. The
 * recorded hash is then updated by hand, and `consentLabelDateGuard.test.ts` stays red
 * until that policy's label, and the "Last updated" line it must equal, are the day of the
 * change or later.
 *
 * The sentences are hashed as a sorted set, each once: moving code around inside the
 * screen (or using a title twice, as the scroll targets do) does not look like a change
 * of the policy. So the ORDER of the sentences is not locked. Screen words that are not
 * policy text and are shared with the rest of the app (`NOT_POLICY_TEXT`) are left out, so
 * a fix to "Done" elsewhere does not ask for a new policy date.
 *
 * Not covered: the website's copies (another repository); how the screen arranges the
 * sentences; a sentence shown by other means than a `.localized` literal or a `privacy.*`
 * key (none today).
 */

const LOCALES = ["en", "es", "fr"] as const;
type Locale = (typeof LOCALES)[number];

/** Words on the two screens that are buttons, not policy text. */
const NOT_POLICY_TEXT: ReadonlySet<string> = new Set(["Done"]);

const here = dirname(fileURLToPath(import.meta.url));
const APP = join(here, "../../LicensePlateApp");

function readStringsTable(locale: Locale): Map<string, string> {
  const contents = readFileSync(join(APP, `${locale}.lproj/Localizable.strings`), "utf8");
  const table = new Map<string, string>();
  // Keys and values stay as written in the file (escapes untouched): the Swift literal is
  // compared with the key in the same written form.
  for (const match of contents.matchAll(/^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;/gm)) {
    table.set(match[1], match[2]);
  }
  return table;
}

/** The source of one top-level `struct <name>: View`, up to the next top-level type. */
function sourceOfView(screenSource: string, name: string): string {
  const start = screenSource.search(new RegExp(`^struct ${name}: View \\{`, "m"));
  if (start < 0) {
    throw new Error(
      `policyTextLock: "struct ${name}: View {" not found in HelpAboutView.swift. If the ` +
        "screen was renamed or moved, point this lock at its new place."
    );
  }
  const rest = screenSource.slice(start + 1);
  // The next top-level declaration, or the previews at the end of the file.
  const next = rest.search(
    /^(?:#Preview|(?:private |fileprivate )?(?:struct|enum|extension|final class|class|actor|protocol|func) )/m
  );
  return next < 0 ? screenSource.slice(start) : screenSource.slice(start, start + 1 + next);
}

function literalsOf(viewSource: string): string[] {
  return [...viewSource.matchAll(/"((?:[^"\\]|\\.)*)"\.localized/g)].map((match) => match[1]);
}

function hashPolicyText(view: "TermsView" | "PrivacyView"): { hash: string; items: number } {
  const screenSource = readFileSync(join(APP, "Views/App Settings/HelpAboutView.swift"), "utf8");
  const tables = new Map(LOCALES.map((locale) => [locale, readStringsTable(locale)] as const));
  const found = literalsOf(sourceOfView(screenSource, view)).filter(
    (literal) => !NOT_POLICY_TEXT.has(literal)
  );
  if (view === "PrivacyView") {
    found.push(...[...tables.get("en")!.keys()].filter((key) => key.startsWith("privacy.")));
  }
  const keys = [...new Set(found)].sort();
  const input = LOCALES.map((locale) => [
    locale,
    keys.map((key) => {
      const value = tables.get(locale)!.get(key);
      if (value === undefined) {
        throw new Error(
          `policyTextLock: ${view} shows a text that ${locale}.lproj/Localizable.strings does ` +
            `not have: "${key.slice(0, 80)}". Every policy sentence needs its English, Spanish ` +
            "and French entry."
        );
      }
      return [key, value];
    }),
  ]);
  return {
    hash: createHash("sha256").update(JSON.stringify(input)).digest("hex"),
    items: keys.length,
  };
}

function expectLocked(
  policy: string,
  view: "TermsView" | "PrivacyView",
  recorded: string,
  hashConstant: string,
  label: string,
  labelConstant: string
): void {
  const { hash } = hashPolicyText(view);
  if (hash !== recorded) {
    throw new Error(
      `The ${policy} text (English, Spanish or French) no longer matches ${hashConstant} in ` +
        "childAccountCore.ts. Every consent record names the policy the parent was shown: if " +
        `you changed the text on purpose, in the SAME commit set ${hashConstant} to the hash ` +
        `below, set ${labelConstant} to today's date (YYYY-MM-DD), and set the policy's "Last ` +
        'updated" line to that day in all three languages. The website shows the same ' +
        "policy: change it there too.\n" +
        `  newly computed hash: ${hash}\n` +
        `  recorded ${hashConstant}: ${recorded}\n` +
        `  ${labelConstant}: ${label}`
    );
  }
  expect(hash).toBe(recorded);
}

describe("policy-text lock", () => {
  it("TERMS_OF_SERVICE_TEXT_HASH matches the live Terms of Service in en/es/fr", () => {
    expectLocked(
      "Terms of Service",
      "TermsView",
      TERMS_OF_SERVICE_TEXT_HASH,
      "TERMS_OF_SERVICE_TEXT_HASH",
      CONSENT_POLICY_VERSIONS.termsOfService,
      "CONSENT_POLICY_VERSIONS.termsOfService"
    );
  });

  it("PRIVACY_POLICY_TEXT_HASH matches the live Privacy Policy in en/es/fr", () => {
    expectLocked(
      "Privacy Policy",
      "PrivacyView",
      PRIVACY_POLICY_TEXT_HASH,
      "PRIVACY_POLICY_TEXT_HASH",
      CONSENT_POLICY_VERSIONS.privacyPolicy,
      "CONSENT_POLICY_VERSIONS.privacyPolicy"
    );
  });

  it("reads a real policy, not an empty screen", () => {
    // If the screens are rewritten so the reader finds little or nothing, the hash would
    // lock an empty text. Both policies have dozens of sentences.
    expect(hashPolicyText("TermsView").items).toBeGreaterThan(30);
    expect(hashPolicyText("PrivacyView").items).toBeGreaterThan(30);
  });
});
