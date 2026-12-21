import { execFileSync } from "child_process";
import { readFileSync } from "fs";
import { dirname, join } from "path";
import { fileURLToPath } from "url";
import { describe, expect, it } from "vitest";
import {
  AFFIRMATION_TEXT_HASH,
  AFFIRMATION_VERSION,
  CONSENT_NOTICE_TEXT_HASH,
  CONSENT_NOTICE_TEXT_VERSION,
  CONSENT_POLICY_VERSIONS,
  CONSENT_TEXT_HASH,
  CONSENT_TEXT_VERSION,
  PRIVACY_POLICY_TEXT_HASH,
  TERMS_OF_SERVICE_TEXT_HASH,
} from "./childAccountCore";
import {
  checkLabels,
  FileStep,
  isPlainDate,
  LabelStates,
  lastTextChanges,
  plainDateOfLastUpdatedLine,
  readLabelStates,
  ruleInForce,
} from "./testSupport/consentLabelDateRule";

/**
 * Guard for the owner's rule of 2026-12-20: a consent version label is the plain date of
 * the day its text last changed.
 *
 * The lock tests (`consentTextLock`, `consentNoticeTextLock`, `affirmationTextLock`,
 * `policyTextLock`) stop a text from changing unnoticed: they fail until the recorded
 * hash is updated. They cannot see whether the LABEL was set too; between 2026-12-01 and
 * 2026-12-20 three commits moved hashes with the label kept, under the pre-release
 * exception of that time. This file closes that gap. It reads the history of
 * `childAccountCore.ts` from git, finds for each text the last commit that moved its
 * recorded hash (or today, for a change not committed yet), and fails while the label is
 * older than that day. Setting the label to the current day puts it right, also for a
 * mistake that is already in the history.
 *
 * It also holds: every label is a plain date and not a coming day; each policy label is
 * the date that policy shows in all three languages; the app's copy of the consent card
 * label equals the server's.
 *
 * The day of a commit is its AUTHOR day: a rebase or a cherry-pick keeps it, so moving
 * commits around never asks for new labels. A change landed as a new commit (a patch
 * applied and committed) carries the day it was landed.
 *
 * What it cannot see: the website's copy of the policies; a text that no lock covers; and
 * it is a test, so it speaks only when the server tests are run. It needs `git` and the
 * full history of this checkout, and fails without them rather than passing on nothing.
 */

const here = dirname(fileURLToPath(import.meta.url));
const APP = join(here, "../../LicensePlateApp");
const SOURCE_FILE = join(here, "childAccountCore.ts");
/** The same file as git names it, from the repository root. */
const SOURCE_IN_REPO = "LicensePlateAppiOS/functions/src/childAccountCore.ts";
/** The day the rule began (commit ebab1c71). Commits of earlier days are never judged. */
const RULE_START_DAY = "2026-12-20";

function git(args: string[]): string | null {
  try {
    return execFileSync("git", args, {
      cwd: here,
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
      maxBuffer: 32 * 1024 * 1024,
    });
  } catch {
    return null;
  }
}

function localToday(): string {
  const now = new Date();
  const two = (value: number) => String(value).padStart(2, "0");
  return `${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())}`;
}

describe("consent labels are dates: the rule itself", () => {
  const TEXTS = [
    "consent card text",
    "guardian sentence",
    "consent e-mail and pages",
    "Privacy Policy",
    "Terms of Service",
  ] as const;
  /** Every text with the same label and hash, then the given changes on top. */
  function states(
    label: string,
    hash: string | null,
    changes: Partial<Record<(typeof TEXTS)[number], { label?: string; hash?: string | null }>> = {}
  ): LabelStates {
    return Object.fromEntries(
      TEXTS.map((text) => [text, { label, hash, ...(changes[text] ?? {}) }])
    ) as LabelStates;
  }
  const BEFORE_THE_RULE = states("2026-11-19.consent-scopes", "a");
  const AT_THE_START = states("2026-12-20", "a");
  const step = (day: string, before: LabelStates, after: LabelStates): FileStep => ({
    where: `commit of ${day}`,
    day,
    before,
    after,
  });
  const INTO_THE_RULE = step("2026-12-20", BEFORE_THE_RULE, AT_THE_START);

  it("accepts only a real day written YYYY-MM-DD", () => {
    expect(isPlainDate("2026-12-20")).toBe(true);
    for (const value of ["2026-12-20.2", "2026-11-19.consent-scopes", "2026-02-30", "26-12-20", ""]) {
      expect(isPlainDate(value)).toBe(false);
    }
  });

  it("a text that changed needs a label of that day or later", () => {
    const forgot = states("2026-12-20", "a", { "consent e-mail and pages": { hash: "b" } });
    const changes = lastTextChanges([step("2026-12-23", AT_THE_START, forgot), INTO_THE_RULE]);
    expect(changes["consent e-mail and pages"]).toEqual({ day: "2026-12-23", where: "commit of 2026-12-23" });
    expect(changes["consent card text"]).toBeNull();
    const problems = checkLabels(forgot, changes, "2026-12-23");
    expect(problems).toHaveLength(1);
    expect(problems[0]).toContain("CONSENT_NOTICE_TEXT_VERSION");
  });

  it("a mistake is put right by a later commit that sets the label", () => {
    const forgot = states("2026-12-20", "a", { "consent e-mail and pages": { hash: "b" } });
    const fixed = states("2026-12-20", "a", {
      "consent e-mail and pages": { hash: "b", label: "2026-12-24" },
    });
    const history = [
      step("2026-12-24", forgot, fixed),
      step("2026-12-23", AT_THE_START, forgot),
      INTO_THE_RULE,
    ];
    expect(checkLabels(fixed, lastTextChanges(history), "2026-12-24")).toEqual([]);
  });

  it("the label set in the same commit as the text passes, and one a day early does not", () => {
    const sameCommit = states("2026-12-20", "a", { "Terms of Service": { hash: "b", label: "2026-12-23" } });
    expect(
      checkLabels(sameCommit, lastTextChanges([step("2026-12-23", AT_THE_START, sameCommit)]), "2026-12-23")
    ).toEqual([]);
    const dayEarly = states("2026-12-20", "a", { "Terms of Service": { hash: "b", label: "2026-12-22" } });
    expect(
      checkLabels(dayEarly, lastTextChanges([step("2026-12-23", AT_THE_START, dayEarly)]), "2026-12-23")
    ).toHaveLength(1);
  });

  it("a second change on the same day keeps that day's label", () => {
    const second = states("2026-12-20", "a", { "consent card text": { hash: "c" } });
    expect(
      checkLabels(second, lastTextChanges([step("2026-12-20", AT_THE_START, second), INTO_THE_RULE]), "2026-12-20")
    ).toEqual([]);
  });

  it("the latest change counts, in whatever order the steps come", () => {
    const first = states("2026-12-20", "a", { "Privacy Policy": { hash: "b", label: "2026-12-22" } });
    const second = states("2026-12-20", "a", { "Privacy Policy": { hash: "c", label: "2026-12-22" } });
    const steps = [step("2026-12-22", AT_THE_START, first), step("2026-12-27", first, second)];
    expect(lastTextChanges(steps)["Privacy Policy"]?.day).toBe("2026-12-27");
    expect(lastTextChanges([...steps].reverse())["Privacy Policy"]?.day).toBe("2026-12-27");
    expect(checkLabels(second, lastTextChanges(steps), "2026-12-27")).toHaveLength(1);
  });

  it("a guardian sentence change moves the consent card label too", () => {
    const onlyOne = states("2026-12-20", "a", { "guardian sentence": { hash: "b", label: "2026-12-23" } });
    const problems = checkLabels(onlyOne, lastTextChanges([step("2026-12-23", AT_THE_START, onlyOne)]), "2026-12-23");
    expect(problems).toHaveLength(1);
    expect(problems[0]).toContain("CONSENT_TEXT_VERSION");
    const both = states("2026-12-20", "a", {
      "guardian sentence": { hash: "b", label: "2026-12-23" },
      "consent card text": { label: "2026-12-23" },
    });
    expect(checkLabels(both, lastTextChanges([step("2026-12-23", AT_THE_START, both)]), "2026-12-23")).toEqual([]);
  });

  it("a label may move without its text, and a hash that is new is not a change", () => {
    const moved = states("2026-12-22", "a");
    expect(checkLabels(moved, lastTextChanges([step("2026-12-22", AT_THE_START, moved)]), "2026-12-22")).toEqual([]);
    const noHashYet = states("2026-12-20", "a", { "Privacy Policy": { hash: null } });
    const firstLock = states("2026-12-20", "a", { "Privacy Policy": { hash: "p" } });
    expect(lastTextChanges([step("2026-12-21", noHashYet, firstLock)])["Privacy Policy"]).toBeNull();
  });

  it("a label is never a coming day and stays a plain date", () => {
    const coming = states("2026-12-20", "a", { "Privacy Policy": { label: "2026-12-25" } });
    expect(checkLabels(coming, lastTextChanges([]), "2026-12-23")).toHaveLength(1);
    const suffix = states("2026-12-20", "a", { "Privacy Policy": { label: "2026-12-20.2" } });
    expect(checkLabels(suffix, lastTextChanges([]), "2026-12-23")).toHaveLength(1);
  });

  it("the step into the rule is not counted, whatever it changed", () => {
    // The commit that introduced the dates, or a merge onto a line that never had them.
    const arrived = states("2026-12-20", "b");
    expect(lastTextChanges([step("2027-01-15", BEFORE_THE_RULE, arrived)])["consent card text"]).toBeNull();
    const older = states("2026-11-17.notice-v3", "z");
    expect(lastTextChanges([step("2026-12-11", older, BEFORE_THE_RULE)])["consent card text"]).toBeNull();
    expect(ruleInForce(BEFORE_THE_RULE)).toBe(false);
    expect(ruleInForce(AT_THE_START)).toBe(true);
  });

  it("reads the policies' own date line in the three languages", () => {
    expect(plainDateOfLastUpdatedLine("Last updated: December 20, 2026", "en")).toBe("2026-12-20");
    expect(plainDateOfLastUpdatedLine("Last updated: March 5, 2027", "en")).toBe("2027-03-05");
    expect(plainDateOfLastUpdatedLine("Última actualización: 20 de diciembre de 2026", "es")).toBe("2026-12-20");
    expect(plainDateOfLastUpdatedLine("Dernière mise à jour : 20 décembre 2026", "fr")).toBe("2026-12-20");
    expect(plainDateOfLastUpdatedLine("Dernière mise à jour\u00a0: 1er août 2027", "fr")).toBe("2027-08-01");
    expect(plainDateOfLastUpdatedLine("Last updated: Dec 20, 2026", "en")).toBeNull();
    expect(plainDateOfLastUpdatedLine("Last updated: December 20, 2026", "es")).toBeNull();
  });
});

describe("consent labels are dates: this checkout", () => {
  const workingSource = readFileSync(SOURCE_FILE, "utf8");
  const working = readLabelStates(workingSource);

  it("reads the same labels and hashes from the file's text as the code exports", () => {
    // If a constant is renamed or reshaped, the reader would go blind and the history
    // check would pass on nothing. This pins the reader to the live values.
    expect(working).toEqual({
      "consent card text": { label: CONSENT_TEXT_VERSION, hash: CONSENT_TEXT_HASH },
      "guardian sentence": { label: AFFIRMATION_VERSION, hash: AFFIRMATION_TEXT_HASH },
      "consent e-mail and pages": {
        label: CONSENT_NOTICE_TEXT_VERSION,
        hash: CONSENT_NOTICE_TEXT_HASH,
      },
      "Privacy Policy": {
        label: CONSENT_POLICY_VERSIONS.privacyPolicy,
        hash: PRIVACY_POLICY_TEXT_HASH,
      },
      "Terms of Service": {
        label: CONSENT_POLICY_VERSIONS.termsOfService,
        hash: TERMS_OF_SERVICE_TEXT_HASH,
      },
    });
    expect(Object.keys(CONSENT_POLICY_VERSIONS).sort()).toEqual(["privacyPolicy", "termsOfService"]);
  });

  it("each policy label is the date that policy shows, in English, Spanish and French", () => {
    const TERMS_LINE_KEY = /Text\("(Last updated: [^"]*)"\.localized\)/g;
    const screen = readFileSync(join(APP, "Views/App Settings/HelpAboutView.swift"), "utf8");
    const termsLiterals = [...screen.matchAll(TERMS_LINE_KEY)].map((match) => match[1]);
    expect(
      termsLiterals,
      "expected exactly one literal 'Last updated' line in HelpAboutView.swift (the Terms)"
    ).toHaveLength(1);
    const termsKey = termsLiterals[0].replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

    for (const locale of ["en", "es", "fr"] as const) {
      const strings = readFileSync(join(APP, `${locale}.lproj/Localizable.strings`), "utf8");
      const privacyLine = /^"privacy\.last_updated"\s*=\s*"([^"]*)"\s*;/m.exec(strings);
      expect(privacyLine, `privacy.last_updated not found in ${locale}.lproj`).not.toBeNull();
      expect(
        plainDateOfLastUpdatedLine(privacyLine![1], locale),
        `The Privacy Policy shows "${privacyLine![1]}" (${locale}); CONSENT_POLICY_VERSIONS.privacyPolicy must be that day.`
      ).toBe(CONSENT_POLICY_VERSIONS.privacyPolicy);

      const termsLine = new RegExp(`^"${termsKey}"\\s*=\\s*"([^"]*)"\\s*;`, "m").exec(strings);
      expect(
        termsLine,
        `the Terms date line "${termsLiterals[0]}" has no entry in ${locale}.lproj`
      ).not.toBeNull();
      expect(
        plainDateOfLastUpdatedLine(termsLine![1], locale),
        `The Terms show "${termsLine![1]}" (${locale}); CONSENT_POLICY_VERSIONS.termsOfService must be that day.`
      ).toBe(CONSENT_POLICY_VERSIONS.termsOfService);
    }
  });

  it("the app's copy of the consent card label equals the server's", () => {
    // The Swift tests hold this too; here it is inside the server suite, so a server-side
    // label change cannot leave the app behind with every server test green.
    const catalog = readFileSync(join(APP, "Services/ConsentScopeCatalog.swift"), "utf8");
    const literal = /^\s*static let consentTextVersion = "([^"]*)"/m.exec(catalog);
    expect(literal, "ConsentScopeCatalog.consentTextVersion not found").not.toBeNull();
    expect(literal![1]).toBe(CONSENT_TEXT_VERSION);
  });

  it("no label is older than the last change of its text (history and working copy)", () => {
    expect(working, "childAccountCore.ts could not be read (see the first test)").not.toBeNull();
    const today = localToday();
    const NEEDS_GIT = "This guard needs git and the full history of this checkout";
    expect(git(["rev-parse", "--is-shallow-repository"])?.trim(), `${NEEDS_GIT} (not a shallow copy).`).toBe("false");

    // "<commit> <author day>" for every commit that touched the file. ":(top)" counts the
    // path from the repository root, wherever the tests are run from.
    const log = git(["log", "--format=%H %as", "HEAD", "--", `:(top)${SOURCE_IN_REPO}`]);
    expect(log, `${NEEDS_GIT} (git log failed).`).not.toBeNull();
    const commits = log!
      .split("\n")
      .filter((line) => line.trim() !== "")
      .map((line) => {
        const [sha, day] = line.trim().split(" ");
        return { sha, day };
      });
    expect(commits.length, "git log lists no commit for childAccountCore.ts").toBeGreaterThan(0);

    // Each commit since the rule began, against the same file in its parent.
    const steps: FileStep[] = [];
    const unreadable: string[] = [];
    for (const commit of commits) {
      if (commit.day < RULE_START_DAY) continue;
      const where = `commit ${commit.sha.slice(0, 8)}`;
      const afterSource = git(["show", `${commit.sha}:${SOURCE_IN_REPO}`]);
      const beforeSource = git(["show", `${commit.sha}~1:${SOURCE_IN_REPO}`]);
      // No parent, or the file is new in this commit: there is no step to judge.
      if (afterSource === null || beforeSource === null) continue;
      const after = readLabelStates(afterSource);
      const before = readLabelStates(beforeSource);
      if (after === null || before === null) {
        unreadable.push(`${where} (${commit.day})`);
        continue;
      }
      steps.push({ where, day: commit.day, before, after });
    }
    // If a constant changes shape one day, teach `readLabelStates` both shapes: a commit
    // it cannot read would otherwise drop out of the history without a word.
    expect(
      unreadable,
      `childAccountCore.ts could not be read at: ${unreadable.join(", ")}. Make readLabelStates read those versions too.`
    ).toEqual([]);

    const committedSource = git(["show", `HEAD:${SOURCE_IN_REPO}`]);
    expect(committedSource, `${NEEDS_GIT} (git show HEAD failed).`).not.toBeNull();
    if (committedSource !== workingSource) {
      const committed = readLabelStates(committedSource!);
      expect(committed, "the committed childAccountCore.ts could not be read").not.toBeNull();
      steps.push({
        where: "the working copy, not committed yet",
        day: today,
        before: committed!,
        after: working!,
      });
    }

    const problems = checkLabels(working!, lastTextChanges(steps), today);
    expect(problems, problems.join("\n")).toEqual([]);
  });
});
