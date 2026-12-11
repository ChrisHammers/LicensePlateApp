/**
 * F-21 slice 6 (NP-2, email part): the consent notices in English, Latin American Spanish
 * and Canadian French.
 *
 *  - Every language table carries every key the English one does, and nothing is blank.
 *  - The Spanish and French name the parts exactly as the app's consent cards do (read
 *    from es.lproj / fr.lproj, not retyped).
 *  - The request email and the plus notice, both kinds, in each language: that
 *    language's core line, the not-available line naming all four parts, in text and
 *    HTML, and no English left in a Spanish or French notice.
 *  - The pre-button page carries all three languages, each restating before its own button.
 *  - English output is byte-identical to what the builders produced before this slice
 *    (testSupport/consentNoticeEnglishGolden.json was captured from the pre-slice code).
 *    The four request.* html values were re-captured on 2026-11-19 for the email button
 *    markup only (table cell + inline-block link, so a wrapped label stays in one box).
 *
 * The endpoint, trigger, plus-sender and stored-field wiring is pinned in
 * consentRequests.test.ts and familyChildStatusFlows.test.ts.
 */

import { readFileSync } from "fs";
import { dirname, join } from "path";
import { fileURLToPath } from "url";
import { describe, expect, it } from "vitest";
import {
  buildConsentInterstitialPage,
  buildConsentPlusNoticeEmailContent,
  buildConsentRequestEmailContent,
  escapeHtml,
  type ConsentRequestKind,
} from "./consentRequestsCore";
import { buildScopeVector } from "./childAccountCore";
import {
  CONSENT_NOTICE_LANGUAGES,
  CONSENT_NOTICE_STRINGS,
  formatConsentNoticeList,
  resolveConsentNoticeLanguage,
  type ConsentNoticeLanguage,
  type ConsentNoticeStrings,
} from "./consentNoticeStrings";

const here = dirname(fileURLToPath(import.meta.url));
const LAUNCH = buildScopeVector(["core"]);
const KINDS: readonly ConsentRequestKind[] = ["join_admission", "member_flag"];
const FOREIGN: readonly ConsentNoticeLanguage[] = ["es", "fr"];

/** `"key" = "value";` lines of one app Localizable.strings file. */
function appStrings(language: "es" | "fr"): Map<string, string> {
  const text = readFileSync(
    join(here, `../../LicensePlateApp/${language}.lproj/Localizable.strings`),
    "utf8"
  );
  const map = new Map<string, string>();
  for (const match of text.matchAll(/^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";/gm)) {
    map.set(match[1], match[2].replace(/\\"/g, "\"").replace(/\\\\/g, "\\"));
  }
  return map;
}

/** Every leaf of a table, by dotted path. */
function leaves(value: unknown, path = ""): Map<string, string> {
  const out = new Map<string, string>();
  if (typeof value === "string") {
    out.set(path, value);
    return out;
  }
  for (const [key, child] of Object.entries(value as Record<string, unknown>)) {
    for (const [p, v] of leaves(child, path ? `${path}.${key}` : key)) out.set(p, v);
  }
  return out;
}

/**
 * English fragments that must never appear in a Spanish or French notice: every English
 * leaf, cut at its placeholders, keeping pieces long enough to be distinctive.
 */
const ENGLISH_FRAGMENTS = [...leaves(CONSENT_NOTICE_STRINGS.en).entries()]
  .filter(([path]) => !["languageName", "nameQuote.open", "nameQuote.close"].includes(path))
  .flatMap(([, value]) => value.split(/\{(?:child|family|hours)\}/))
  .map((fragment) => fragment.trim())
  .filter((fragment) => fragment.length >= 12);

function expectNoEnglish(output: string): void {
  for (const fragment of ENGLISH_FRAGMENTS) {
    expect(output, `English fragment "${fragment}"`).not.toContain(fragment);
  }
}

function unavailableLine(strings: ConsentNoticeStrings, which: "request" | "plus"): string {
  const names = [
    strings.scopeListNames.analytics_internal,
    strings.scopeListNames.ads_child_directed,
    strings.scopeListNames.location_family_shared,
    strings.scopeListNames.cross_family_visibility,
  ];
  const parts = which === "plus" ? strings.plus.scopesUnavailable : strings.scopesUnavailable;
  return `${parts.prefix}${formatConsentNoticeList(names, strings.list)}${parts.suffix}`;
}

function requestEmail(
  language: ConsentNoticeLanguage,
  kind: ConsentRequestKind,
  names: { family: string; child: string } = { family: "Hammers", child: "Speedy" }
) {
  return buildConsentRequestEmailContent({
    familyDisplayName: names.family,
    childUserName: names.child,
    confirmUrl: "https://example.test/confirm?t=abc.def",
    envLabel: "",
    ttlHours: 72,
    kind,
    scopeVector: LAUNCH,
    language,
  });
}

function plusNotice(
  language: ConsentNoticeLanguage,
  kind: ConsentRequestKind,
  names: { family: string; child: string } = { family: "Hammers", child: "Speedy" }
) {
  return buildConsentPlusNoticeEmailContent({
    familyDisplayName: names.family,
    childUserName: names.child,
    envLabel: "",
    kind,
    scopeVector: LAUNCH,
    language,
  });
}

describe("noticeLanguage is read leniently", () => {
  it("en, es and fr select themselves; anything else is English, never an error", () => {
    expect(resolveConsentNoticeLanguage("en")).toBe("en");
    expect(resolveConsentNoticeLanguage("es")).toBe("es");
    expect(resolveConsentNoticeLanguage("fr")).toBe("fr");
    for (const other of [undefined, null, "", "de", "es-419", "fr-CA", "ES", "Spanish", 42, {}, ["es"]]) {
      expect(resolveConsentNoticeLanguage(other)).toBe("en");
    }
    expect(CONSENT_NOTICE_LANGUAGES).toEqual(["en", "es", "fr"]);
  });
});

describe("the three tables", () => {
  const english = leaves(CONSENT_NOTICE_STRINGS.en);

  it.each(FOREIGN)("%s carries exactly the English keys, none blank, and is translated", (language) => {
    const table = leaves(CONSENT_NOTICE_STRINGS[language]);
    expect([...table.keys()].sort()).toEqual([...english.keys()].sort());
    for (const [path, value] of table) {
      expect(value.trim().length, path).toBeGreaterThan(0);
    }
    // Everything a reader sees differs from the English (the quote marks may not).
    for (const [path, value] of table) {
      if (path.startsWith("nameQuote.") || path === "list.separator") continue;
      expect(value, path).not.toBe(english.get(path));
    }
  });

  it.each(FOREIGN)("%s names the parts exactly as the app's consent cards do", (language) => {
    const app = appStrings(language as "es" | "fr");
    const strings = CONSENT_NOTICE_STRINGS[language];
    for (const id of [
      "analytics_internal",
      "ads_child_directed",
      "location_family_shared",
      "cross_family_visibility",
    ] as const) {
      const cardName = app.get(`family.consent_scope.${id}.name`);
      expect(cardName, id).toBeTruthy();
      expect(strings.scopeListNames[id]).toBe(cardName);
    }
    // Family play, by its app name, opens every core line.
    const coreName = app.get("family.consent_scope.core.name")!;
    expect(coreName).toBe(language === "es" ? "Juego en familia" : "Jeu en famille");
    for (const line of [
      strings.request.scopeCore.join,
      strings.request.scopeCore.memberFlag,
      strings.interstitial.scopeCore,
      strings.plus.scopeCore.join,
      strings.plus.scopeCore.memberFlag,
    ]) {
      expect(line.startsWith(coreName)).toBe(true);
    }
    // The captain wording (owner Q2a: any captain) carries over.
    expect(strings.scopesUnavailable.suffix).toContain(language === "es" ? "capitán" : "capitaine");
  });

  it("French says courriel, never e-mail; Spanish addresses the reader with tú, French with vous", () => {
    const fr = JSON.stringify(CONSENT_NOTICE_STRINGS.fr);
    expect(fr).toContain("courriel");
    expect(fr).not.toMatch(/e-?mail/i);
    const es = JSON.stringify(CONSENT_NOTICE_STRINGS.es);
    expect(es).not.toMatch(/\busted\b/i);
    expect(CONSENT_NOTICE_STRINGS.es.request.scopesHeading).toBe("Lo que estás aceptando");
    expect(CONSENT_NOTICE_STRINGS.fr.request.scopesHeading).toBe("Ce que vous acceptez");
  });

  it("list grammar: Spanish y, French et, no serial comma", () => {
    expect(formatConsentNoticeList(["a", "b"], CONSENT_NOTICE_STRINGS.es.list)).toBe("a y b");
    expect(formatConsentNoticeList(["a", "b", "c"], CONSENT_NOTICE_STRINGS.es.list)).toBe("a, b y c");
    expect(formatConsentNoticeList(["a", "b"], CONSENT_NOTICE_STRINGS.fr.list)).toBe("a et b");
    expect(formatConsentNoticeList(["a", "b", "c"], CONSENT_NOTICE_STRINGS.fr.list)).toBe("a, b et c");
  });
});

describe("the request email in each language (both kinds)", () => {
  for (const language of CONSENT_NOTICE_LANGUAGES) {
    for (const kind of KINDS) {
      it(`${language} / ${kind}: heading, core line and all four unavailable parts, in text and HTML`, () => {
        const strings = CONSENT_NOTICE_STRINGS[language];
        const content = requestEmail(language, kind);
        const core =
          kind === "member_flag" ? strings.request.scopeCore.memberFlag : strings.request.scopeCore.join;
        for (const line of [strings.request.scopesHeading, core, unavailableLine(strings, "request")]) {
          expect(content.text).toContain(line);
          expect(content.html).toContain(escapeHtml(line));
        }
        for (const name of Object.values(strings.scopeListNames)) {
          expect(content.text).toContain(name);
          expect(content.html).toContain(escapeHtml(name));
        }
        expect(content.text).toContain(strings.request.notCollected);
        expect(content.text).toContain(`${strings.request.whoCanSee.label} ${strings.request.whoCanSee.body}`);
        expect(content.text).toContain(strings.request.linkIntro.replace("{hours}", "72"));
        expect(content.html).toContain(strings.consentButton);
        expect(content.subject).toContain("Speedy");
        expect(content.subject).toContain("Hammers");
        if (language !== "en") {
          expectNoEnglish(content.subject);
          expectNoEnglish(content.text);
          expectNoEnglish(content.html);
          expect(content.html).toContain(`<div lang="${language}" `);
        }
      });
    }
  }

  it("the names are quoted in the language's own marks in text, and bold and escaped in HTML", () => {
    const fr = requestEmail("fr", "join_admission", { family: "O'Neil & <Co>", child: "Zip" });
    expect(fr.text).toContain("famille « O'Neil & <Co> »");
    expect(fr.html).toContain("<strong>O&#39;Neil &amp; &lt;Co&gt;</strong>");
    expect(fr.html).not.toContain("<Co>");
    const es = requestEmail("es", "member_flag", { family: "Hammers", child: "Zip" });
    expect(es.text).toContain("familia \"Zip\"");
  });

  it("a request with no names uses the language's own fallback, never English", () => {
    const es = requestEmail("es", "join_admission", { family: "", child: "" });
    expect(es.text).toContain("\"tu familia\"");
    expect(es.text).toContain("\"el jugador de tu familia\"");
    const fr = plusNotice("fr", "join_admission", { family: " ", child: "" });
    expect(fr.text).toContain("« votre famille »");
    expect(fr.subject).toContain("le joueur de votre famille");
    const en = requestEmail("en", "join_admission", { family: "", child: "" });
    expect(en.text).toContain("\"your family\"");
    expect(en.text).toContain("\"your family's player\"");
  });

  // C14 (16 CFR 312.4(c)(1)): the direct notice carries a hyperlink to the online notice.
  it.each(CONSENT_NOTICE_LANGUAGES)(
    "%s: the Privacy Policy line links to the policy page of its own language, in text and HTML",
    (language) => {
      const { privacyPolicy, howUsed, linkIntro } = CONSENT_NOTICE_STRINGS[language].request;
      const expectedUrl = {
        en: "https://roadtriproyale.com/privacy",
        es: "https://roadtriproyale.com/es-419/privacy",
        fr: "https://roadtriproyale.com/fr-CA/privacy",
      }[language];
      expect(privacyPolicy.url).toBe(expectedUrl);
      for (const kind of KINDS) {
        const content = requestEmail(language, kind);
        expect(content.text).toContain(`${privacyPolicy.label} ${privacyPolicy.body} ${expectedUrl}`);
        expect(content.html).toContain(
          `<p><strong>${privacyPolicy.label}</strong> ${privacyPolicy.body} <a href="${expectedUrl}" style="color:#1d4ed8;">${expectedUrl}</a></p>`
        );
        // After "How it is used", before the consent link.
        const howAt = content.text.indexOf(howUsed.label);
        const policyAt = content.text.indexOf(privacyPolicy.label);
        const linkAt = content.text.indexOf(linkIntro.replace("{hours}", "72"));
        expect(howAt).toBeGreaterThanOrEqual(0);
        expect(policyAt).toBeGreaterThan(howAt);
        expect(linkAt).toBeGreaterThan(policyAt);
      }
    }
  );
});

describe("the plus notice in each language (both kinds)", () => {
  for (const language of CONSENT_NOTICE_LANGUAGES) {
    for (const kind of KINDS) {
      it(`${language} / ${kind}: heading, core line and the nothing-else line, in text and HTML`, () => {
        const strings = CONSENT_NOTICE_STRINGS[language];
        const content = plusNotice(language, kind);
        const core = kind === "member_flag" ? strings.plus.scopeCore.memberFlag : strings.plus.scopeCore.join;
        for (const line of [strings.plus.scopesHeading, core, unavailableLine(strings, "plus")]) {
          expect(content.text).toContain(line);
          expect(content.html).toContain(escapeHtml(line));
        }
        for (const name of Object.values(strings.scopeListNames)) {
          expect(content.text).toContain(name);
        }
        expect(content.text).toContain(`${strings.plus.withdraw.label} ${strings.plus.withdraw.body}`);
        expect(content.text).toContain(strings.plus.notYou);
        if (language !== "en") {
          expectNoEnglish(content.subject);
          expectNoEnglish(content.text);
          expectNoEnglish(content.html);
        }
      });
    }
  }
});

describe("the pre-button page is trilingual and built from the catalog alone", () => {
  const token = `abc123.${"ab".repeat(16)}`;
  const page = buildConsentInterstitialPage({ token, envLabel: "DEV" });

  it("one section per language, in order, each restating before its own button", () => {
    let cursor = 0;
    for (const language of CONSENT_NOTICE_LANGUAGES) {
      const strings = CONSENT_NOTICE_STRINGS[language];
      const start = page.indexOf(`<section id="${language}" lang="${language}">`);
      expect(start, language).toBeGreaterThan(cursor - 1);
      const form = page.indexOf("<form", start);
      const end = page.indexOf("</section>", start);
      expect(form).toBeGreaterThan(start);
      expect(form).toBeLessThan(end);
      for (const line of [
        strings.interstitial.scopesHeading,
        strings.interstitial.scopeCore,
        unavailableLine(strings, "request"),
      ]) {
        const at = page.indexOf(escapeHtml(line), start);
        expect(at, `${language}: ${line.slice(0, 30)}`).toBeGreaterThan(start);
        expect(at).toBeLessThan(form);
      }
      expect(page.slice(form, end)).toContain(`name="t" value="${token}"`);
      expect(page.slice(form, end)).toContain(strings.consentButton);
      cursor = end;
    }
    expect(page.match(/<form method="post">/g)).toHaveLength(3);
    expect(page).toContain(
      "<title>[DEV] Confirm parental consent · Confirmar el consentimiento parental · Confirmer le consentement parental</title>"
    );
    expect(page).toContain(`<a href="#es" lang="es">Español</a>`);
    expect(page).not.toContain("Speedy");
  });
});

describe("English output is unchanged by this slice (pinned against the pre-slice builders)", () => {
  const golden = JSON.parse(
    readFileSync(join(here, "testSupport/consentNoticeEnglishGolden.json"), "utf8")
  ) as Record<string, { subject: string; html: string; text: string }>;

  for (const kind of KINDS) {
    for (const [env, family, child] of [
      ["prod", "Hammers", "Speedy"],
      ["DEV", "O'Neil & <Co>", "\"Zip\" <b>"],
    ] as const) {
      it(`request email and plus notice, ${kind}, ${env}`, () => {
        const envLabel = env === "prod" ? "" : env;
        expect(
          buildConsentRequestEmailContent({
            familyDisplayName: family,
            childUserName: child,
            confirmUrl: "https://example.test/confirm?t=abc.def&x=1",
            envLabel,
            ttlHours: 72,
            kind,
            scopeVector: LAUNCH,
          })
        ).toEqual(golden[`request.${kind}.${env}`]);
        expect(
          buildConsentPlusNoticeEmailContent({
            familyDisplayName: family,
            childUserName: child,
            envLabel,
            kind,
            scopeVector: LAUNCH,
            language: "en",
          })
        ).toEqual(golden[`plus.${kind}.${env}`]);
      });
    }
  }
});
