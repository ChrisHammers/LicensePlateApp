/**
 * The owner's rule of 2026-12-20 for the consent version labels, as plain functions, so
 * the guard (`consentLabelDateGuard.test.ts`) and its own tests share one statement of it:
 *
 *   - a label is the plain date, "YYYY-MM-DD", of the day its text last changed;
 *   - so a label is never OLDER than the last change of its text, and never a day that
 *     has not come yet;
 *   - a second change on the same day keeps that day's label. The owner accepted that
 *     two wordings of one day share a label: "Yes that's fine. We won't have a new app
 *     version to change the number they saw. Unless we do remote config later";
 *   - the consent card label also follows the guardian sentence, because it is the only
 *     label the app sends (the long-standing note in `childAccountCore.ts`: change both).
 *
 * The rule is about where things stand NOW, read against the file's history. A commit
 * that forgot the label makes the guard fail until a later commit sets the label to that
 * day or a later one: a mistake can be put right going forward.
 *
 * Nothing here runs in the deployed functions (the build leaves `testSupport/` out).
 */

/** The five labelled texts, by the name used in the guard's messages. */
export const LABELLED_TEXTS = [
  "consent card text",
  "guardian sentence",
  "consent e-mail and pages",
  "Privacy Policy",
  "Terms of Service",
] as const;
export type LabelledText = (typeof LABELLED_TEXTS)[number];

/** The constant that holds each text's label, for the messages. */
export const LABEL_CONSTANT: Record<LabelledText, string> = {
  "consent card text": "CONSENT_TEXT_VERSION",
  "guardian sentence": "AFFIRMATION_VERSION",
  "consent e-mail and pages": "CONSENT_NOTICE_TEXT_VERSION",
  "Privacy Policy": "CONSENT_POLICY_VERSIONS.privacyPolicy",
  "Terms of Service": "CONSENT_POLICY_VERSIONS.termsOfService",
};

/** A label and the recorded hash of its text. */
export interface LabelState {
  label: string;
  /** `null` in a version of the file from before that text had a recorded hash. */
  hash: string | null;
}

export type LabelStates = Record<LabelledText, LabelState>;

/** One change of `childAccountCore.ts`: a commit against its parent, or the working copy against HEAD. */
export interface FileStep {
  /** For the messages: "commit 1a2b3c4d" or "the working copy". */
  where: string;
  /** The day of that change, "YYYY-MM-DD" (a commit's author day; today for the working copy). */
  day: string;
  before: LabelStates;
  after: LabelStates;
}

export type LastChanges = Record<LabelledText, { day: string; where: string } | null>;

/** True for a real calendar day written "YYYY-MM-DD", nothing before or after it. */
export function isPlainDate(value: string): boolean {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (!match) return false;
  const [year, month, day] = [Number(match[1]), Number(match[2]), Number(match[3])];
  const date = new Date(Date.UTC(year, month - 1, day));
  return (
    date.getUTCFullYear() === year && date.getUTCMonth() === month - 1 && date.getUTCDate() === day
  );
}

/** The rule applies to a version once any of its labels is a plain date. */
export function ruleInForce(states: LabelStates): boolean {
  return LABELLED_TEXTS.some((text) => isPlainDate(states[text].label));
}

function capture(source: string, pattern: RegExp): string | null {
  const match = pattern.exec(source);
  return match ? match[1] : null;
}

/**
 * Reads the five labels and the hashes out of the TEXT of `childAccountCore.ts` (any
 * version: the working file, or one fetched from the history). Only a declaration at the
 * start of a line counts, so a value quoted in a comment is never read. Returns `null`
 * when a label, or one of the three hashes that are older than the rule, is not found;
 * the two policy hashes came later and read as `null` where a version does not have them.
 */
export function readLabelStates(source: string): LabelStates | null {
  const label = (name: string) =>
    capture(source, new RegExp(`^export const ${name}\\s*=\\s*"([^"]*)";`, "m"));
  const hash = (name: string) =>
    capture(source, new RegExp(`^export const ${name}\\s*=\\s*"([0-9a-f]{64})";`, "m"));
  const policy = (key: string) => capture(source, new RegExp(`^\\s*${key}:\\s*"([^"]*)",`, "m"));

  const consentLabel = label("CONSENT_TEXT_VERSION");
  const consentHash = hash("CONSENT_TEXT_HASH");
  const affirmationLabel = label("AFFIRMATION_VERSION");
  const affirmationHash = hash("AFFIRMATION_TEXT_HASH");
  const noticeLabel = label("CONSENT_NOTICE_TEXT_VERSION");
  const noticeHash = hash("CONSENT_NOTICE_TEXT_HASH");
  const privacyLabel = policy("privacyPolicy");
  const termsLabel = policy("termsOfService");
  if (
    consentLabel === null ||
    consentHash === null ||
    affirmationLabel === null ||
    affirmationHash === null ||
    noticeLabel === null ||
    noticeHash === null ||
    privacyLabel === null ||
    termsLabel === null
  ) {
    return null;
  }
  return {
    "consent card text": { label: consentLabel, hash: consentHash },
    "guardian sentence": { label: affirmationLabel, hash: affirmationHash },
    "consent e-mail and pages": { label: noticeLabel, hash: noticeHash },
    "Privacy Policy": { label: privacyLabel, hash: hash("PRIVACY_POLICY_TEXT_HASH") },
    "Terms of Service": { label: termsLabel, hash: hash("TERMS_OF_SERVICE_TEXT_HASH") },
  };
}

/**
 * For each text, the latest day on which a step moved its recorded hash: that is the last
 * time the text changed. The steps may come in any order. Not counted:
 *   - a step from a version of before the rule (it is the step that introduced the dates,
 *     or a merge onto an old line; the labels were set there on the owner's word);
 *   - a hash that appears for the first time (the start of a lock, not a change of text).
 * A recorded hash also moves when the way it is computed changes; that counts as a change.
 */
export function lastTextChanges(steps: readonly FileStep[]): LastChanges {
  const result = Object.fromEntries(LABELLED_TEXTS.map((text) => [text, null])) as LastChanges;
  for (const step of steps) {
    if (!ruleInForce(step.before) || !ruleInForce(step.after)) continue;
    for (const text of LABELLED_TEXTS) {
      const earlier = step.before[text].hash;
      const later = step.after[text].hash;
      if (earlier === null || later === null || earlier === later) continue;
      const known = result[text];
      if (known === null || step.day > known.day) {
        result[text] = { day: step.day, where: step.where };
      }
    }
  }
  return result;
}

/**
 * Judges the labels as they stand (`current`) against the last change of each text and
 * today's date. One sentence per broken rule; an empty list means all is well.
 */
export function checkLabels(current: LabelStates, changes: LastChanges, today: string): string[] {
  const problems: string[] = [];
  for (const text of LABELLED_TEXTS) {
    const { label } = current[text];
    const constant = LABEL_CONSTANT[text];
    if (!isPlainDate(label)) {
      problems.push(`${text}: ${constant} is "${label}", not a plain date (YYYY-MM-DD).`);
      continue;
    }
    if (label > today) {
      problems.push(`${text}: ${constant} is ${label}, a day that has not come yet (today is ${today}).`);
    }
    const change = changes[text];
    if (change !== null && label < change.day) {
      problems.push(
        `${text}: the text last changed on ${change.day} (${change.where}) but ${constant} is ` +
          `${label}. Set it to today's date, ${today}, with its test pins.`
      );
    }
  }
  const guardian = changes["guardian sentence"];
  const consentLabel = current["consent card text"].label;
  if (guardian !== null && isPlainDate(consentLabel) && consentLabel < guardian.day) {
    problems.push(
      `consent card text: the guardian sentence changed on ${guardian.day} (${guardian.where}) ` +
        `but CONSENT_TEXT_VERSION is ${consentLabel}. It is the only label the app sends, so it ` +
        `moves with the guardian sentence: set it to today's date, ${today}, with the Swift ` +
        "constant, both fixtures and the test pins."
    );
  }
  return problems;
}

const MONTHS = {
  en: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
  es: ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"],
  fr: ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"],
} as const;

/** The three shapes the policies' date line has; `\s` also takes a no-break space. */
const LAST_UPDATED_LINE = {
  en: /^Last updated: ([A-Za-z]+) (\d{1,2}), (\d{4})$/,
  es: /^Última actualización: (\d{1,2}) de ([a-zñ]+) de (\d{4})$/,
  fr: /^Dernière mise à jour\s*:\s*(\d{1,2})(?:er)? ([a-zéû]+) (\d{4})$/,
} as const;

/**
 * "Last updated: December 20, 2026" (en), "Última actualización: 20 de diciembre de 2026"
 * (es), "Dernière mise à jour : 20 décembre 2026" (fr) -> "2026-12-20"; `null` when the
 * line has another shape.
 */
export function plainDateOfLastUpdatedLine(line: string, locale: "en" | "es" | "fr"): string | null {
  const match = LAST_UPDATED_LINE[locale].exec(line);
  if (!match) return null;
  const [monthName, dayText] = locale === "en" ? [match[1], match[2]] : [match[2], match[1]];
  const month = (MONTHS[locale] as readonly string[]).indexOf(monthName);
  if (month < 0) return null;
  const value = `${match[3]}-${String(month + 1).padStart(2, "0")}-${dayText.padStart(2, "0")}`;
  return isPlainDate(value) ? value : null;
}
