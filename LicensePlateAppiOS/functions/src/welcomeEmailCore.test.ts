import { readFileSync } from "fs";
import { dirname, join } from "path";
import { fileURLToPath } from "url";
import { describe, expect, it } from "vitest";
import {
  applyWelcomeEmailSubjectLabel,
  buildWelcomeEmailContent,
  normalizeEmail,
  profileEmailChanged,
  redactEmailAddresses,
  shouldSuppressWelcomeEmailForChild,
  welcomeEmailLanguageFromContact,
} from "./welcomeEmailCore";
import {
  resolveWelcomeEmailLanguage,
  WELCOME_EMAIL_ICON_URL,
  WELCOME_EMAIL_LANGUAGES,
  WELCOME_EMAIL_PAGE_LINKS,
  WELCOME_EMAIL_PAGE_URL_EN,
  WELCOME_EMAIL_PAGE_URL_ES,
  WELCOME_EMAIL_PAGE_URL_FR,
  WELCOME_EMAIL_START_TRIP_URLS,
  WELCOME_EMAIL_STRINGS,
  type WelcomeEmailLanguage,
} from "./welcomeEmailStrings";

describe("normalizeEmail", () => {
  it("normalizes valid emails", () => {
    expect(normalizeEmail(" Player@Example.com ")).toBe("player@example.com");
  });

  it("rejects invalid values", () => {
    expect(normalizeEmail(undefined)).toBeNull();
    expect(normalizeEmail("not-an-email")).toBeNull();
    expect(normalizeEmail("   ")).toBeNull();
  });
});

describe("profileEmailChanged", () => {
  it("returns true when email is first set", () => {
    expect(
      profileEmailChanged(null, { email: "player@example.com" })
    ).toBe(true);
  });

  it("returns false when email is unchanged", () => {
    expect(
      profileEmailChanged(
        { email: "player@example.com" },
        { email: "Player@Example.com" }
      )
    ).toBe(false);
  });

  it("returns true when email changes", () => {
    expect(
      profileEmailChanged(
        { email: "old@example.com" },
        { email: "new@example.com" }
      )
    ).toBe(true);
  });
});

describe("applyWelcomeEmailSubjectLabel", () => {
  const base = "Welcome to RoadTrip Royale!";

  it("leaves subject unchanged when label is empty", () => {
    expect(applyWelcomeEmailSubjectLabel(base)).toBe(base);
    expect(applyWelcomeEmailSubjectLabel(base, "")).toBe(base);
    expect(applyWelcomeEmailSubjectLabel(base, "   ")).toBe(base);
    expect(applyWelcomeEmailSubjectLabel(base, null)).toBe(base);
  });

  it("prefixes subject when label is set", () => {
    expect(applyWelcomeEmailSubjectLabel(base, "DEV")).toBe(`[DEV] ${base}`);
    expect(applyWelcomeEmailSubjectLabel(base, "  DEV  ")).toBe(`[DEV] ${base}`);
  });
});

describe("buildWelcomeEmailContent", () => {
  it("prefers first name in greeting", () => {
    const content = buildWelcomeEmailContent({
      firstName: "Alex",
      userName: "alex_r",
    });
    expect(content.greetingName).toBe("Alex");
    expect(content.subject).toBe("Welcome to RoadTrip Royale!");
    expect(content.html).toContain("Hi Alex!");
    expect(content.text).toContain("Hi Alex!");
  });

  it("adds env label only to the subject", () => {
    const content = buildWelcomeEmailContent({ firstName: "Alex" }, "DEV");
    expect(content.subject).toBe("[DEV] Welcome to RoadTrip Royale!");
    expect(content.html).not.toContain("[DEV]");
    expect(content.text).not.toContain("[DEV]");
  });

  it("falls back to username then generic greeting", () => {
    expect(buildWelcomeEmailContent({ userName: "alex_r" }).greetingName).toBe(
      "alex_r"
    );
    const anonymous = buildWelcomeEmailContent({});
    expect(anonymous.greetingName).toBe("");
    expect(anonymous.text.startsWith("Hi there!\n")).toBe(true);
    expect(anonymous.html).toContain(">Hi there!</h2>");
  });
});

// L59 (pc01): the welcome e-mail's look, languages and text part.
describe("buildWelcomeEmailContent — languages (L59)", () => {
  it("writes each language from its own strings table", () => {
    const expectations: Record<WelcomeEmailLanguage, { lang: string; subject: string; greeting: string }> = {
      en: { lang: "en", subject: "Welcome to RoadTrip Royale!", greeting: "Hi Alex!" },
      es: { lang: "es-419", subject: "¡Te damos la bienvenida a RoadTrip Royale!", greeting: "¡Hola, Alex!" },
      fr: { lang: "fr-CA", subject: "Bienvenue dans RoadTrip Royale !", greeting: "Bonjour Alex\u00A0!" },
    };
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const expected = expectations[language];
      const content = buildWelcomeEmailContent({ userName: "Alex" }, null, language);
      expect(content.subject).toBe(expected.subject);
      expect(content.html).toContain(`<html lang="${expected.lang}">`);
      expect(content.text.startsWith(`${expected.greeting}\n`)).toBe(true);
      expect(content.html).toContain(escapeForTest(expected.greeting));
    }
  });

  it("uses tú in Spanish and vous / courriel in French", () => {
    const es = buildWelcomeEmailContent({}, null, "es").text;
    expect(es).toContain("Tu cuenta está lista");
    expect(es).not.toMatch(/\busted\b/i);
    const fr = buildWelcomeEmailContent({}, null, "fr").text;
    expect(fr).toContain("Votre compte est prêt");
    expect(fr).toContain("courriel");
    expect(fr).not.toMatch(/\b(tu|ton|ta|e-mail)\b/i);
  });

  it("falls back to English for an absent, unknown or malformed language", () => {
    const english = buildWelcomeEmailContent({ userName: "Alex" });
    for (const value of [undefined, "de", "ES", "es-419", 3, null] as unknown[]) {
      const content = buildWelcomeEmailContent(
        { userName: "Alex" },
        null,
        value as WelcomeEmailLanguage
      );
      expect(content).toEqual(english);
    }
    expect(resolveWelcomeEmailLanguage("es")).toBe("es");
    expect(resolveWelcomeEmailLanguage("fr")).toBe("fr");
    expect(resolveWelcomeEmailLanguage("fr-CA")).toBe("en");
  });

  it("keeps the dev label on the subject in every language", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const content = buildWelcomeEmailContent({}, "DEV", language);
      expect(content.subject).toBe(`[DEV] ${WELCOME_EMAIL_STRINGS[language].subject}`);
      expect(content.html).not.toContain("[DEV]");
      expect(content.text).not.toContain("[DEV]");
    }
  });
});

describe("buildWelcomeEmailContent — hostile name (L59)", () => {
  const hostile = `<script>alert("x")</script> & 'Bob' <img src=x onerror=1>`;

  it("escapes the name in the HTML, keeps it out of the subject, and carries it as plain text", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const content = buildWelcomeEmailContent({ userName: hostile }, "DEV", language);
      expect(content.subject).toBe(`[DEV] ${WELCOME_EMAIL_STRINGS[language].subject}`);
      expect(content.html).not.toContain("<script");
      expect(content.html).not.toContain("onerror=1>");
      expect(content.html).not.toContain(hostile);
      expect(content.html).toContain(
        "&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt; &amp; &#39;Bob&#39; &lt;img src=x onerror=1&gt;"
      );
      // The text part is not HTML: the name is shown exactly as typed.
      const greeting = WELCOME_EMAIL_STRINGS[language].greeting.named.replace("{name}", () => hostile);
      expect(content.text.split("\n")[0]).toBe(greeting);
    }
  });

  it("does not treat a {name}-like or $-pattern name as a template", () => {
    const content = buildWelcomeEmailContent({ userName: "$& {name} $1" });
    expect(content.text.split("\n")[0]).toBe("Hi $& {name} $1!");
    expect(content.html).toContain(">Hi $&amp; {name} $1!</h2>");
  });
});

describe("buildWelcomeEmailContent — app icon and e-mail safety (L59)", () => {
  it("shows the public app icon with explicit size and translated alt text", () => {
    expect(WELCOME_EMAIL_ICON_URL).toBe("https://roadtriproyale.com/images/app-icon.png");
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const { html } = buildWelcomeEmailContent({}, null, language);
      const images = html.match(/<img\b[^>]*>/g) ?? [];
      expect(images).toHaveLength(1);
      expect(images[0]).toContain(`src="${WELCOME_EMAIL_ICON_URL}"`);
      expect(images[0]).toContain('width="96"');
      expect(images[0]).toContain('height="96"');
      expect(images[0]).toContain(`alt="${escapeForTest(WELCOME_EMAIL_STRINGS[language].iconAlt)}"`);
    }
  });

  it("has no script, no web font, and links only to start-trip, the home page and the three welcome pages", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const { html, text } = buildWelcomeEmailContent({ userName: "Alex" }, null, language);
      expect(html).not.toMatch(/<script/i);
      expect(html).not.toMatch(/@import|@font-face|fonts\.googleapis/i);
      expect(html).toContain('<meta name="color-scheme" content="light dark">');
      expect(html).toContain("@media (prefers-color-scheme: dark)");
      const hrefs = [...html.matchAll(/href="([^"]*)"/g)].map((m) => m[1]);
      expect(hrefs).toEqual([
        WELCOME_EMAIL_START_TRIP_URLS[language],
        "https://roadtriproyale.com/welcome-email",
        "https://roadtriproyale.com/es-419/welcome-email",
        "https://roadtriproyale.com/fr-CA/welcome-email",
        WELCOME_EMAIL_STRINGS[language].websiteUrl,
      ]);
      const textUrls = text.match(/https?:\/\/\S+/g) ?? [];
      expect(new Set(textUrls)).toEqual(new Set(hrefs));
      for (const url of [...hrefs, ...textUrls]) {
        expect(url).not.toContain("Alex");
        expect(url).not.toContain("?");
        expect(url).not.toContain("#");
      }
    }
  });

  it("puts every sentence in both the text part and the HTML part", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const strings = WELCOME_EMAIL_STRINGS[language];
      const { html, text } = buildWelcomeEmailContent({ userName: "Alex" }, null, language);
      const sentences = [
        strings.lede,
        strings.tagline,
        strings.featuresHeading,
        ...strings.features.flatMap((feature) => [feature.title, feature.body]),
        strings.callToAction,
        strings.safety.title,
        strings.safety.body,
        strings.signOff,
        strings.team,
        strings.pageLinksLeadIn,
        strings.footer,
      ];
      for (const sentence of sentences) {
        expect(text).toContain(sentence);
        expect(html).toContain(escapeForTest(sentence));
      }
      expect(text).toContain(strings.websiteUrl);
      // Decorative emoji stay out of the text part.
      for (const feature of strings.features) {
        expect(text).not.toContain(feature.emoji);
      }
    }
  });

  it("gives every language the same keys and four feature rows", () => {
    const shape = (value: unknown): unknown =>
      Array.isArray(value)
        ? value.map(shape)
        : value && typeof value === "object"
          ? Object.fromEntries(
              Object.entries(value as Record<string, unknown>).map(([k, v]) => [k, shape(v)])
            )
          : typeof value;
    const english = shape(WELCOME_EMAIL_STRINGS.en);
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      expect(shape(WELCOME_EMAIL_STRINGS[language])).toEqual(english);
      expect(WELCOME_EMAIL_STRINGS[language].features).toHaveLength(4);
      for (const value of Object.values(WELCOME_EMAIL_STRINGS[language])) {
        if (typeof value === "string") expect(value.trim()).not.toBe("");
      }
    }
  });
});

function escapeForTest(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

describe("welcome e-mail — review fixes (L59)", () => {
  it("lets a long username wrap in the greeting heading", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const { html } = buildWelcomeEmailContent({ userName: "RoadTripChampion_2026_XL" }, null, language);
      const heading = html.match(/<h2\b[^>]*>/)?.[0] ?? "";
      expect(heading).toContain("word-break:break-word;");
      expect(heading).toContain("overflow-wrap:anywhere;");
    }
  });

  it("writes \"email\" in English, as the app does", () => {
    const { html, text } = buildWelcomeEmailContent({ userName: "Alex" }, null, "en");
    expect(text).not.toMatch(/e-mail/i);
    expect(html).not.toMatch(/e-mail/i);
  });

  it("copies the app's own onboarding strings word for word in every language", () => {
    const folders: Record<WelcomeEmailLanguage, string> = { en: "en", es: "es", fr: "fr" };
    const intro = ["spot_voice", "map_trips", "regions", "friends_family"];
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const app = appStrings(folders[language]);
      const strings = WELCOME_EMAIL_STRINGS[language];
      const expected: Array<[string, string]> = [
        ["Spot license plates, conquer the map, and rule the open road!", strings.tagline],
        ["How It Works", strings.featuresHeading],
        ["Keep Road Trips Fun — And Safe", strings.safety.title],
        ["Let a passenger handle the app.", strings.safety.body],
        ...intro.flatMap((id, index): Array<[string, string]> => [
          [`onboarding.intro.${id}.title`, strings.features[index].title],
          [`onboarding.intro.${id}.description`, strings.features[index].body],
        ]),
      ];
      for (const [key, value] of expected) {
        const appValue = app.get(key);
        expect(appValue, `${language} ${key}`).toBeTruthy();
        expect(value, `${language} ${key}`).toBe(appValue);
      }
    }
  });
});

describe("shouldSuppressWelcomeEmailForChild (COPPA FR-35c)", () => {
  it("suppresses only for an explicit isChildAccount true", () => {
    expect(shouldSuppressWelcomeEmailForChild({ isChildAccount: true })).toBe(true);
    expect(shouldSuppressWelcomeEmailForChild({ isChildAccount: false })).toBe(false);
    expect(shouldSuppressWelcomeEmailForChild({})).toBe(false);
    expect(shouldSuppressWelcomeEmailForChild(undefined)).toBe(false);
    expect(shouldSuppressWelcomeEmailForChild(null)).toBe(false);
    expect(shouldSuppressWelcomeEmailForChild({ isChildAccount: "true" })).toBe(false);
  });
});

describe("redactEmailAddresses (COPPA FR-35a)", () => {
  it("scrubs addresses out of provider error text", () => {
    expect(
      redactEmailAddresses(
        "Invalid recipient kid.name+tag@sub.example.co.uk (bounced); retry later"
      )
    ).toBe("Invalid recipient [redacted-email] (bounced); retry later");
  });

  it("handles multiple addresses and leaves plain text alone", () => {
    expect(
      redactEmailAddresses("from a@b.io to c@d.org")
    ).toBe("from [redacted-email] to [redacted-email]");
    expect(redactEmailAddresses("timeout after 30s")).toBe("timeout after 30s");
  });
});

const here = dirname(fileURLToPath(import.meta.url));

/** The app's Localizable.strings for one language folder, key to value. */
function appStrings(folder: string): Map<string, string> {
  const text = readFileSync(
    join(here, `../../LicensePlateApp/${folder}.lproj/Localizable.strings`),
    "utf8"
  );
  const map = new Map<string, string>();
  for (const match of text.matchAll(/^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";/gm)) {
    map.set(match[1], match[2].replace(/\\"/g, "\"").replace(/\\\\/g, "\\"));
  }
  return map;
}

// The e-mail follows the app's language (owner, 2026-12-12), with a row of language buttons
// to the website's copy of this e-mail.
describe("welcome e-mail — the app's language and the language buttons", () => {
  it("pins the three final website addresses", () => {
    expect(WELCOME_EMAIL_PAGE_URL_EN).toBe("https://roadtriproyale.com/welcome-email");
    expect(WELCOME_EMAIL_PAGE_URL_ES).toBe("https://roadtriproyale.com/es-419/welcome-email");
    expect(WELCOME_EMAIL_PAGE_URL_FR).toBe("https://roadtriproyale.com/fr-CA/welcome-email");
    expect(WELCOME_EMAIL_PAGE_LINKS.map((link) => [link.label, link.url])).toEqual([
      ["English", WELCOME_EMAIL_PAGE_URL_EN],
      ["Español", WELCOME_EMAIL_PAGE_URL_ES],
      ["Français", WELCOME_EMAIL_PAGE_URL_FR],
    ]);
  });

  it("reads the language from the contact record: es and fr select it, anything else is English", () => {
    expect(welcomeEmailLanguageFromContact({ email: "a@b.io", language: "es" })).toBe("es");
    expect(welcomeEmailLanguageFromContact({ email: "a@b.io", language: "fr" })).toBe("fr");
    expect(welcomeEmailLanguageFromContact({ email: "a@b.io", language: "en" })).toBe("en");
    for (const value of [undefined, null, "", "de", "es-419", "fr-CA", "ES", 7, { x: 1 }]) {
      expect(welcomeEmailLanguageFromContact({ email: "a@b.io", language: value })).toBe("en");
    }
    expect(welcomeEmailLanguageFromContact({ email: "a@b.io" })).toBe("en");
    expect(welcomeEmailLanguageFromContact(null)).toBe("en");
    expect(welcomeEmailLanguageFromContact(undefined)).toBe("en");
  });

  it("writes the Spanish, French or English e-mail from the contact's language", () => {
    const cases: Array<[unknown, WelcomeEmailLanguage]> = [
      ["es", "es"],
      ["fr", "fr"],
      ["en", "en"],
      [undefined, "en"],
      ["pt", "en"],
    ];
    for (const [value, expected] of cases) {
      const content = buildWelcomeEmailContent(
        { userName: "Alex" },
        null,
        welcomeEmailLanguageFromContact({ email: "a@b.io", language: value })
      );
      const strings = WELCOME_EMAIL_STRINGS[expected];
      expect(content.subject).toBe(strings.subject);
      expect(content.text).toContain(strings.lede);
      expect(content.html).toContain(escapeForTest(strings.lede));
    }
  });

  it("shows the lead-in line and the three buttons in the HTML, after the signature and before the footer", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const strings = WELCOME_EMAIL_STRINGS[language];
      const { html } = buildWelcomeEmailContent({ userName: "Alex" }, null, language);
      const leadIn = html.indexOf(escapeForTest(strings.pageLinksLeadIn));
      expect(leadIn).toBeGreaterThan(html.indexOf(escapeForTest(strings.team)));
      expect(leadIn).toBeLessThan(html.indexOf(escapeForTest(strings.footer)));
      let previous = leadIn;
      for (const link of WELCOME_EMAIL_PAGE_LINKS) {
        const anchor = html.match(new RegExp(`<a\\b[^>]*href="${link.url}"[^>]*>([^<]*)</a>`));
        expect(anchor, `${language} ${link.label}`).not.toBeNull();
        expect(anchor![1]).toBe(link.label);
        expect(anchor![0]).toContain(`lang="${link.htmlLang}"`);
        const at = html.indexOf(anchor![0]);
        expect(at).toBeGreaterThan(previous);
        expect(at).toBeLessThan(html.indexOf(escapeForTest(strings.footer)));
        previous = at;
      }
    }
  });

  it("draws the buttons as outlined, wrapping, dark-mode-aware links unlike the solid call to action", () => {
    const { html } = buildWelcomeEmailContent({}, null, "en");
    const cells = html.match(/<td\b[^>]*class="rtr-button"[^>]*>/g) ?? [];
    expect(cells).toHaveLength(3);
    for (const cell of cells) {
      expect(cell).toContain("border:2px solid #2E70A3;");
      expect(cell).not.toContain("background");
    }
    const buttonTables = html.match(/<table\b[^>]*display:inline-block[^>]*>/g) ?? [];
    expect(buttonTables).toHaveLength(3);
    expect(html).toContain(".rtr-button { border-color:#5999CC !important; }");
    // The call to action stays a solid blue block (L73: now the start-trip button).
    expect(html).toMatch(/<td align="center" bgcolor="#2E70A3" style="background:#2E70A3;[^"]*"><a href="https:\/\/roadtriproyale\.com\/start-trip"[^>]*>Open the app, start a trip, and hit the road!<\/a><\/td>/);
  });

  it("lists the three addresses in the text part, one per line, each with its language name", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const strings = WELCOME_EMAIL_STRINGS[language];
      const lines = buildWelcomeEmailContent({ userName: "Alex" }, null, language).text.split("\n");
      const leadIn = lines.indexOf(strings.pageLinksLeadIn);
      expect(leadIn).toBeGreaterThan(lines.indexOf(strings.team));
      const colon = language === "fr" ? "\u00A0: " : ": ";
      expect(lines.slice(leadIn + 1, leadIn + 4)).toEqual([
        `English${colon}https://roadtriproyale.com/welcome-email`,
        `Español${colon}https://roadtriproyale.com/es-419/welcome-email`,
        `Français${colon}https://roadtriproyale.com/fr-CA/welcome-email`,
      ]);
      expect(lines.indexOf(strings.footer)).toBeGreaterThan(leadIn + 3);
      // The home-page link stays last, as before.
      expect(lines[lines.length - 1]).toBe(strings.websiteUrl);
    }
  });

  it("writes the lead-in line in each language, French with a no-break space before the colon", () => {
    expect(WELCOME_EMAIL_STRINGS.en.pageLinksLeadIn).toBe("Read this welcome on our website:");
    expect(WELCOME_EMAIL_STRINGS.es.pageLinksLeadIn).toBe("Lee esta bienvenida en nuestro sitio web:");
    expect(WELCOME_EMAIL_STRINGS.fr.pageLinksLeadIn).toBe(
      "Lisez ce message de bienvenue sur notre site Web\u00A0:"
    );
  });
});

// L73 (owner, 2026-12-13): the solid blue "Open the app, start a trip" block is a button to
// the website's start-trip address in the e-mail's language (a universal link to the app's
// Create Trip screen).
describe("welcome e-mail — the start-trip button (L73)", () => {
  const expected: Record<WelcomeEmailLanguage, string> = {
    en: "https://roadtriproyale.com/start-trip",
    es: "https://roadtriproyale.com/es-419/start-trip",
    fr: "https://roadtriproyale.com/fr-CA/start-trip",
  };

  it("pins the three start-trip addresses, one per e-mail language", () => {
    expect(WELCOME_EMAIL_START_TRIP_URLS).toEqual(expected);
  });

  it("links the call-to-action sentence to the address of the e-mail's language, exactly once", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const strings = WELCOME_EMAIL_STRINGS[language];
      const { html } = buildWelcomeEmailContent({ userName: "Alex" }, null, language);
      const anchors = [...html.matchAll(/<a\b[^>]*href="([^"]*start-trip[^"]*)"[^>]*>([^<]*)<\/a>/g)];
      expect(anchors, language).toHaveLength(1);
      expect(anchors[0][1]).toBe(expected[language]);
      // The link's text, and so its accessible name, is the sentence, unchanged.
      expect(anchors[0][2]).toBe(escapeForTest(strings.callToAction));
      expect(html.match(/start-trip/g)).toHaveLength(1);
    }
  });

  it("draws a solid blue button: the cell carries the blue, the padded block link is the tap area", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const { html } = buildWelcomeEmailContent({}, null, language);
      const anchor = html.match(/<a\b[^>]*href="[^"]*start-trip"[^>]*>/)?.[0] ?? "";
      const cell = html.slice(0, html.indexOf(anchor)).match(/<td\b[^>]*>$/)?.[0] ?? "";
      expect(cell).toContain('bgcolor="#2E70A3"');
      // Outlook for Windows ignores padding on a link: the cell carries it there.
      expect(cell).toContain("mso-padding-alt:18px 16px");
      expect(cell).toContain("background:#2E70A3;");
      expect(cell).toContain("border-radius:14px;");
      expect(anchor).toContain("display:block;");
      expect(anchor).toContain("padding:18px 16px;");
      expect(anchor).toContain("color:#FFFFFF;");
      expect(anchor).toContain("text-decoration:none;");
      expect(anchor).not.toContain("nowrap");
      // No dark-mode rule recolours it: it carries no class.
      expect(anchor).not.toContain("class=");
      expect(cell).not.toContain("class=");
    }
  });

  it("puts the address on its own line under the sentence in the text part", () => {
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const strings = WELCOME_EMAIL_STRINGS[language];
      const lines = buildWelcomeEmailContent({ userName: "Alex" }, null, language).text.split("\n");
      const at = lines.indexOf(strings.callToAction);
      expect(at, language).toBeGreaterThan(0);
      expect(lines[at + 1]).toBe(expected[language]);
      expect(lines.filter((line) => line.includes("start-trip"))).toHaveLength(1);
    }
  });

  it("carries nothing about the player in the address", () => {
    const profile = {
      firstName: "Frenchy",
      userName: "FrenchGuy",
      email: "frenchguy@example.test",
    };
    for (const language of WELCOME_EMAIL_LANGUAGES) {
      const { html, text } = buildWelcomeEmailContent(profile, "DEV", language);
      const urls = [
        ...[...html.matchAll(/href="([^"]*start-trip[^"]*)"/g)].map((m) => m[1]),
        ...(text.match(/https?:\/\/\S*start-trip\S*/g) ?? []),
      ];
      expect(urls).toEqual([expected[language], expected[language]]);
      for (const url of urls) {
        expect(url).not.toMatch(/frenchy|frenchguy|example|@|\?|#|DEV/i);
      }
    }
  });
});
