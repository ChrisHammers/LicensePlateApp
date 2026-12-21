/**
 * SRS L110, way A (the Quebec texts): the consent notices name the age line.
 *
 *  - The join e-mail's reason sentence names both numbers, for everyone.
 *  - The member-flag e-mail's reason sentence names both numbers, for everyone too: the
 *    server never uses a member's home place (the e-mail leaves the app before consent).
 *  - Every list of what is saved, in the e-mails and on the consent page, says
 *    "13 (14 in Quebec)".
 *
 * The approved English is l110-quebec-record/quebec-texts-final-wording.md, section 4.
 */

import { describe, expect, it } from "vitest";
import {
  buildConsentInterstitialPage,
  buildConsentPlusNoticeEmailContent,
  buildConsentRequestEmailContent,
  escapeHtml,
} from "./consentRequestsCore";
import { buildScopeVector } from "./childAccountCore";
import { CONSENT_NOTICE_LANGUAGES, type ConsentNoticeLanguage } from "./consentNoticeStrings";

const LAUNCH = buildScopeVector(["core"]);

function requestText(
  language: ConsentNoticeLanguage,
  kind: "join_admission" | "member_flag"
): string {
  return buildConsentRequestEmailContent({
    familyDisplayName: "Hammers",
    childUserName: "Speedy",
    confirmUrl: "https://example.test/confirm?t=abc.def",
    envLabel: "",
    ttlHours: 72,
    kind,
    scopeVector: LAUNCH,
    language,
  }).text;
}

const JOIN: Record<ConsentNoticeLanguage, string> = {
  en: 'You (or another manager of the "Hammers" family) approved a request from the player "Speedy" to join your family in RoadTrip Royale. Because this player indicated they are a child (under 13, or under 14 in Quebec), the law requires your verifiable consent before their account becomes active.',
  es: 'Tú (u otra persona que administra la familia "Hammers") aprobaste una solicitud del jugador "Speedy" para unirse a tu familia en RoadTrip Royale. Como este jugador indicó que es un menor (menos de 13 años, o menos de 14 en Quebec), la ley exige tu consentimiento verificable antes de que su cuenta se active.',
  fr: "Vous (ou une autre personne qui gère la famille «\u00a0Hammers\u00a0») avez approuvé une demande du joueur «\u00a0Speedy\u00a0» pour rejoindre votre famille sur RoadTrip Royale. Comme ce joueur a indiqué être un enfant (moins de 13 ans, ou moins de 14 ans au Québec), la loi exige votre consentement vérifiable avant que son compte devienne actif.",
};

const MEMBER_FLAG: Record<ConsentNoticeLanguage, string> = {
  en: 'You (or another manager of the "Hammers" family) marked the family member "Speedy" in RoadTrip Royale as a child (under 13, or under 14 in Quebec). Their account is already protected; the law requires your verifiable consent for them to continue playing as part of your family.',
  es: 'Tú (u otra persona que administra la familia "Hammers") marcaste al miembro de la familia "Speedy" en RoadTrip Royale como menor (menos de 13 años, o menos de 14 en Quebec). Su cuenta ya está protegida; la ley exige tu consentimiento verificable para que siga jugando como parte de tu familia.',
  fr: "Vous (ou une autre personne qui gère la famille «\u00a0Hammers\u00a0») avez indiqué que le membre de la famille «\u00a0Speedy\u00a0» sur RoadTrip Royale est un enfant (moins de 13 ans, ou moins de 14 ans au Québec). Son compte est déjà protégé; la loi exige votre consentement vérifiable pour qu'il continue à jouer au sein de votre famille.",
};

const LIST_PHRASE: Record<ConsentNoticeLanguage, { old: string; new: string }> = {
  en: { old: "the month and year they turn 13,", new: "the month and year they turn 13 (14 in Quebec)," },
  es: { old: "el mes y el año en que cumple 13 años,", new: "el mes y el año en que cumple 13 años (14 en Quebec)," },
  fr: { old: "le mois et l'année où il aura 13 ans,", new: "le mois et l'année où il aura 13 ans (14 ans au Québec)," },
};

describe("L110: the join e-mail's reason sentence names both numbers, for everyone", () => {
  it.each(CONSENT_NOTICE_LANGUAGES)("%s", (language) => {
    expect(requestText(language, "join_admission").split("\n")[0]).toBe(JOIN[language]);
  });
});

describe("L110: the member-flag e-mail's reason sentence names both numbers, for everyone", () => {
  it.each(CONSENT_NOTICE_LANGUAGES)("%s", (language) => {
    expect(requestText(language, "member_flag").split("\n")[0]).toBe(MEMBER_FLAG[language]);
  });
});

describe("L110: every list of what is saved says 13 (14 in Quebec)", () => {
  for (const language of CONSENT_NOTICE_LANGUAGES) {
    it(`${language}: request e-mail and follow-up notice, both kinds`, () => {
      for (const kind of ["join_admission", "member_flag"] as const) {
        const request = requestText(language, kind);
        const plus = buildConsentPlusNoticeEmailContent({
          familyDisplayName: "Hammers",
          childUserName: "Speedy",
          envLabel: "",
          kind,
          scopeVector: LAUNCH,
          language,
        }).text;
        for (const text of [request, plus]) {
          expect(text).toContain(LIST_PHRASE[language].new);
          expect(text).not.toContain(LIST_PHRASE[language].old);
        }
      }
    });
  }

  it("the consent page, every language section", () => {
    const page = buildConsentInterstitialPage({ token: "abc123.def", envLabel: "" });
    for (const language of CONSENT_NOTICE_LANGUAGES) {
      expect(page).toContain(escapeHtml(LIST_PHRASE[language].new));
      expect(page).not.toContain(escapeHtml(LIST_PHRASE[language].old));
    }
  });
});
