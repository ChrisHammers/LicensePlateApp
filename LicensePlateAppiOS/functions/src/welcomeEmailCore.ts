import {
  resolveWelcomeEmailLanguage,
  WELCOME_EMAIL_ICON_URL,
  WELCOME_EMAIL_PAGE_LINKS,
  WELCOME_EMAIL_START_TRIP_URLS,
  welcomeEmailStrings,
  type WelcomeEmailLanguage,
} from "./welcomeEmailStrings";

/**
 * The language the welcome e-mail is written in, read from the `users/{uid}/private/contact`
 * data that fired the trigger. The app writes `language` ("en", "es" or "fr") with the
 * e-mail address, never for a child session; missing or unknown is English.
 */
export function welcomeEmailLanguageFromContact(
  contact: Record<string, unknown> | null | undefined
): WelcomeEmailLanguage {
  return resolveWelcomeEmailLanguage(contact?.language);
}

export interface UserProfileSnapshot {
  email?: unknown;
  firstName?: unknown;
  userName?: unknown;
}

export interface WelcomeEmailContent {
  subject: string;
  html: string;
  text: string;
  /** The name the greeting uses (first name, else username); "" when there is none. */
  greetingName: string;
}

export function normalizeEmail(value: unknown): string | null {
  if (typeof value !== "string") {
    return null;
  }
  const trimmed = value.trim().toLowerCase();
  if (!trimmed || !trimmed.includes("@")) {
    return null;
  }
  return trimmed;
}

export function profileEmailChanged(
  before: UserProfileSnapshot | null | undefined,
  after: UserProfileSnapshot
): boolean {
  const nextEmail = normalizeEmail(after.email);
  if (!nextEmail) {
    return false;
  }
  const previousEmail = normalizeEmail(before?.email);
  return previousEmail !== nextEmail;
}

/**
 * COPPA FR-35(c): no welcome email is ever sent to a child account. The check reads the
 * authoritative `users/{uid}.isChildAccount` flag; missing flag ⇒ adult ⇒ send.
 */
export function shouldSuppressWelcomeEmailForChild(
  profile: Record<string, unknown> | undefined | null
): boolean {
  return profile?.isChildAccount === true;
}

const EMAIL_ADDRESS_PATTERN = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;

/**
 * COPPA FR-35(a): audit metadata and Cloud Logging sinks must never carry a plaintext
 * email address. Provider error messages routinely embed the recipient, so anything
 * derived from a send failure is scrubbed through this before it is logged or persisted.
 */
export function redactEmailAddresses(text: string): string {
  return text.replace(EMAIL_ADDRESS_PATTERN, "[redacted-email]");
}

/**
 * Prefixes the subject with `[LABEL]` when `envLabel` is non-empty after trim.
 * Empty / whitespace-only labels leave the subject unchanged.
 */
export function applyWelcomeEmailSubjectLabel(
  subject: string,
  envLabel?: string | null
): string {
  const label = typeof envLabel === "string" ? envLabel.trim() : "";
  if (!label) {
    return subject;
  }
  return `[${label}] ${subject}`;
}

/**
 * L59 (pc01): the welcome e-mail in one language, with the app icon, the app's colours
 * (Color.Theme: cream background, primary blue, accent yellow, soft brown) and a
 * license-plate badge. E-mail-client safe: table layout, inline CSS (one <style> block only
 * adds the dark-mode colours for clients that honour prefers-color-scheme), no script,
 * no web font, no tracking pixel; the only image is the public app icon and the links are
 * the start-trip button (L73, WELCOME_EMAIL_START_TRIP_URLS, the e-mail's language), the
 * website's home page and the three language copies of this e-mail
 * (WELCOME_EMAIL_PAGE_LINKS), none carrying user data. The plain-text part carries the same
 * sentences and addresses.
 *
 * `language` is the app's language from the contact record (welcomeEmailLanguageFromContact);
 * absent or unknown is English.
 */
export function buildWelcomeEmailContent(
  profile: UserProfileSnapshot,
  envLabel?: string | null,
  language: WelcomeEmailLanguage = "en"
): WelcomeEmailContent {
  const resolvedLanguage = resolveWelcomeEmailLanguage(language);
  const strings = welcomeEmailStrings(resolvedLanguage);
  // French sets a no-break space before ":" (as the strings tables do).
  const labelColon = resolvedLanguage === "fr" ? "\u00A0: " : ": ";
  const firstName =
    typeof profile.firstName === "string" ? profile.firstName.trim() : "";
  const userName =
    typeof profile.userName === "string" ? profile.userName.trim() : "";
  const greetingName = firstName || userName;
  const greeting = greetingName
    ? strings.greeting.named.replace("{name}", () => greetingName)
    : strings.greeting.anonymous;
  const htmlGreeting = greetingName
    ? escapeHtml(strings.greeting.named).replace("{name}", () => escapeHtml(greetingName))
    : escapeHtml(strings.greeting.anonymous);

  const subject = applyWelcomeEmailSubjectLabel(strings.subject, envLabel);
  // L73: the solid blue "Open the app, start a trip" block is a button to the start-trip
  // address of the e-mail's language. The table cell carries the blue so it still reads as a
  // button where a client ignores padding on a link (Outlook for Windows reads the cell's
  // mso-padding-alt instead, which no other client reads); the padded block <a> is the whole tap
  // area (about 60 px tall), wraps on a narrow screen, and its accessible name is the
  // sentence. White on #2E70A3 is 5.3:1, and no dark-mode rule touches it (it has no
  // rtr-link class), so it is the same blue button in light and dark.
  const startTripUrl = WELCOME_EMAIL_START_TRIP_URLS[resolvedLanguage];

  const text = [
    greeting,
    "",
    strings.lede,
    "",
    strings.tagline,
    "",
    strings.featuresHeading,
    ...strings.features.map((feature) => `- ${feature.title}: ${feature.body}`),
    "",
    strings.callToAction,
    startTripUrl,
    "",
    strings.safety.title,
    strings.safety.body,
    "",
    strings.signOff,
    strings.team,
    "",
    strings.pageLinksLeadIn,
    ...WELCOME_EMAIL_PAGE_LINKS.map((link) => `${link.label}${labelColon}${link.url}`),
    "",
    "---",
    strings.footer,
    strings.websiteUrl,
  ].join("\n");

  const e = escapeHtml;
  const font =
    "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";
  const plateFont = "'Courier New',Courier,monospace";
  const featureRows = strings.features
    .map(
      (feature) => `<tr>
                      <td style="padding:0 0 10px;">
                        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" class="rtr-row" style="background:#F2F0E6;border-radius:12px;">
                          <tr>
                            <td width="56" align="center" valign="middle" aria-hidden="true" style="width:56px;padding:12px 0 12px 8px;font-size:28px;line-height:32px;">${feature.emoji}</td>
                            <td valign="middle" class="rtr-text" style="padding:12px 14px 12px 6px;font-family:${font};font-size:15px;line-height:1.45;color:#1D1D1F;"><strong class="rtr-heading" style="color:#2E70A3;font-size:16px;">${e(feature.title)}</strong><br>${e(feature.body)}</td>
                          </tr>
                        </table>
                      </td>
                    </tr>`
    )
    .join("\n                    ");
  // The language buttons: small outlined pills, unlike the solid blue start-trip button
  // above them. Each is its own one-cell table shown inline-block, so they sit in
  // one row where there is room and wrap on a narrow screen (clients that ignore
  // inline-block stack them); the padded <a> is the whole tap area, as in the consent
  // e-mail's button.
  const pageLinkButtons = WELCOME_EMAIL_PAGE_LINKS.map(
    (link) =>
      `<table role="presentation" cellspacing="0" cellpadding="0" border="0" style="display:inline-block;vertical-align:middle;margin:4px;"><tr><td align="center" class="rtr-button" style="border:2px solid #2E70A3;border-radius:999px;"><a class="rtr-link" href="${link.url}" lang="${link.htmlLang}" hreflang="${link.htmlLang}" style="display:inline-block;padding:11px 16px;font-family:${font};font-size:14px;line-height:1.3;font-weight:600;color:#2E70A3;text-decoration:none;white-space:nowrap;">${e(link.label)}</a></td></tr></table>`
  ).join("");

  const html = `<!DOCTYPE html>
<html lang="${strings.htmlLang}">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="color-scheme" content="light dark">
    <meta name="supported-color-schemes" content="light dark">
    <title>${e(strings.subject)}</title>
    <style>
      :root { color-scheme: light dark; supported-color-schemes: light dark; }
      @media (prefers-color-scheme: dark) {
        .rtr-page { background:#1C1C1F !important; }
        .rtr-card { background:#2E2E33 !important; }
        .rtr-row { background:#1C1C1F !important; }
        .rtr-text { color:#F2F0E6 !important; }
        .rtr-heading { color:#5999CC !important; }
        .rtr-muted { color:#BFA68C !important; }
        .rtr-safety { background:#3A3220 !important; border-color:#FFCC59 !important; }
        .rtr-link { color:#5999CC !important; }
        .rtr-button { border-color:#5999CC !important; }
      }
    </style>
  </head>
  <body class="rtr-page" style="margin:0;padding:0;background:#F2F0E6;">
    <div style="display:none;max-height:0;overflow:hidden;mso-hide:all;">${e(strings.tagline)}</div>
    <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" class="rtr-page" style="background:#F2F0E6;">
      <tr>
        <td align="center" style="padding:24px 12px;">
          <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width:560px;">
            <tr>
              <td align="center" style="background:#2E70A3;border-radius:20px 20px 0 0;padding:32px 24px 26px;">
                <img src="${WELCOME_EMAIL_ICON_URL}" width="96" height="96" alt="${e(strings.iconAlt)}" style="display:block;width:96px;height:96px;border:0;border-radius:22px;">
                <h1 style="margin:16px 0 14px;font-family:${font};font-size:30px;line-height:1.15;font-weight:800;color:#FFFFFF;">RoadTrip Royale</h1>
                <table role="presentation" cellspacing="0" cellpadding="0" border="0" align="center">
                  <tr>
                    <td align="center" style="background:#FFCC59;border:3px solid #1D1D1F;border-radius:10px;padding:5px 20px 7px;">
                      <div style="font-family:${font};font-size:9px;line-height:12px;letter-spacing:0.25em;font-weight:700;color:#1D1D1F;">ROADTRIP ROYALE</div>
                      <div style="font-family:${plateFont};font-size:24px;line-height:28px;letter-spacing:0.12em;font-weight:700;color:#1D1D1F;">${e(strings.plateWord)}</div>
                    </td>
                  </tr>
                </table>
                <p style="margin:16px 0 0;font-family:${font};font-size:17px;line-height:1.4;font-weight:600;color:#FFFFFF;">${e(strings.tagline)}</p>
              </td>
            </tr>
            <tr>
              <td aria-hidden="true" style="background:#3A3A3C;padding:10px 24px;font-size:0;line-height:0;">
                <div style="border-top:4px dashed #FFCC59;font-size:0;line-height:0;">&nbsp;</div>
              </td>
            </tr>
            <tr>
              <td class="rtr-card" style="background:#FFFFFF;border-radius:0 0 20px 20px;padding:30px 26px 28px;">
                <h2 class="rtr-heading" style="margin:0 0 12px;font-family:${font};font-size:26px;line-height:1.2;color:#2E70A3;word-break:break-word;overflow-wrap:anywhere;">${htmlGreeting}</h2>
                <p class="rtr-text" style="margin:0 0 24px;font-family:${font};font-size:16px;line-height:1.6;color:#1D1D1F;">${e(strings.lede)}</p>
                <h3 class="rtr-muted" style="margin:0 0 12px;font-family:${font};font-size:13px;line-height:1.3;letter-spacing:0.08em;text-transform:uppercase;color:#644B37;">${e(strings.featuresHeading)}</h3>
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
                    ${featureRows}
                </table>
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="margin:14px 0 18px;">
                  <tr>
                    <td align="center" bgcolor="#2E70A3" style="background:#2E70A3;border-radius:14px;mso-padding-alt:18px 16px;"><a href="${startTripUrl}" style="display:block;padding:18px 16px;border-radius:14px;font-family:${font};font-size:18px;line-height:1.35;font-weight:700;color:#FFFFFF;text-decoration:none;">${e(strings.callToAction)}</a></td>
                  </tr>
                </table>
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="margin:0 0 24px;">
                  <tr>
                    <td class="rtr-safety rtr-text" style="background:#FFF6DB;border-left:6px solid #C89600;border-radius:10px;padding:14px 16px;font-family:${font};font-size:15px;line-height:1.5;color:#1D1D1F;"><strong>${e(strings.safety.title)}</strong><br>${e(strings.safety.body)}</td>
                  </tr>
                </table>
                <p class="rtr-text" style="margin:0 0 4px;font-family:${font};font-size:17px;line-height:1.5;font-weight:700;color:#1D1D1F;">${e(strings.signOff)}</p>
                <p class="rtr-muted" style="margin:0;font-family:${font};font-size:15px;line-height:1.5;color:#644B37;">${e(strings.team)}</p>
              </td>
            </tr>
            <tr>
              <td align="center" style="padding:22px 8px 0;">
                <p class="rtr-text" style="margin:0 0 6px;font-family:${font};font-size:14px;line-height:1.5;color:#1D1D1F;">${e(strings.pageLinksLeadIn)}</p>
                ${pageLinkButtons}
              </td>
            </tr>
            <tr>
              <td align="center" style="padding:20px 16px 0;">
                <p class="rtr-muted" style="margin:0 0 6px;font-family:${font};font-size:12px;line-height:1.5;color:#644B37;">${e(strings.footer)}</p>
                <a class="rtr-link" href="${strings.websiteUrl}" style="font-family:${font};font-size:12px;line-height:1.5;color:#2E70A3;">${e(strings.websiteUrl.replace("https://", ""))}</a>
              </td>
            </tr>
          </table>
        </td>
      </tr>
    </table>
  </body>
</html>`;

  return { subject, html, text, greetingName };
}

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}
