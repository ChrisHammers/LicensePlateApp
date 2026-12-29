import { describe, it, expect } from "vitest";
import {
  auditQueryFingerprint,
  buildDisplayName,
  classifySearchQuery,
  isRegisteredForSearch,
  isSearchIndexEligible,
  isUsernameSearchableFromUserData,
  normalizeEmail,
  normalizeUsernameLower,
  toPublicSearchHit,
} from "./userSearchCore";

describe("userSearchCore", () => {
  describe("isRegisteredForSearch", () => {
    it("treats missing isRegistered as registered", () => {
      expect(isRegisteredForSearch({})).toBe(true);
    });
    it("rejects explicit false", () => {
      expect(isRegisteredForSearch({ isRegistered: false })).toBe(false);
    });
    it("accepts explicit true", () => {
      expect(isRegisteredForSearch({ isRegistered: true })).toBe(true);
    });
    it("rejects null data", () => {
      expect(isRegisteredForSearch(null)).toBe(false);
    });
  });

  describe("normalizeEmail", () => {
    it("trims and lowercases", () => {
      expect(normalizeEmail("  John@Gmail.COM ")).toBe("john@gmail.com");
    });
  });

  describe("classifySearchQuery", () => {
    it("classifies email", () => {
      expect(classifySearchQuery("john@gmail.com")).toBe("email");
    });
    // N3 (owner 2026-11-18): there is no phone modality. A phone-shaped query is a
    // username query (and phone-shaped usernames are refused at creation).
    it("never classifies a phone-shaped query as phone", () => {
      expect(classifySearchQuery("(203) 555-1111")).toBe("username");
      expect(classifySearchQuery("+12035551111")).toBe("username");
    });
    it("classifies username", () => {
      expect(classifySearchQuery("roadtripper")).toBe("username");
    });
    it("classifies short digit strings as username", () => {
      expect(classifySearchQuery("123")).toBe("username");
    });
  });

  describe("buildDisplayName", () => {
    it("uses first and last", () => {
      expect(
        buildDisplayName({ userName: "u", firstName: "A", lastName: "B" })
      ).toBe("A B");
    });
    it("falls back to userName", () => {
      expect(buildDisplayName({ userName: "solo" })).toBe("solo");
    });
  });

  describe("toPublicSearchHit", () => {
    it("returns public fields only and omits anonymous", () => {
      expect(
        toPublicSearchHit(
          "u1",
          {
            userName: "Alpha",
            firstName: "Al",
            email: "secret@x.com",
            phoneNumber: "2035551111",
            isRegistered: false,
          },
          "email"
        )
      ).toBeNull();
    });

    it("builds hit without email/phone keys", () => {
      const hit = toPublicSearchHit(
        "u1",
        {
          userName: "Alpha",
          firstName: "Al",
          lastName: "Ph",
          avatarId: "avatar_1",
          equippedRingId: "teal",
          equippedAvatarVariantId: "steel",
          email: "secret@x.com",
          isRegistered: true,
        },
        "email"
      );
      expect(hit).toEqual({
        userId: "u1",
        userName: "Alpha",
        displayName: "Al Ph",
        avatarId: "avatar_1",
        equippedRingId: "teal",
        equippedAvatarVariantId: "steel",
        matchedField: "email",
      });
      expect(hit && "email" in hit).toBe(false);
    });

    it("gives null for a ring or an avatar color that is not picked", () => {
      expect(
        toPublicSearchHit("u2", { userName: "Beta", equippedRingId: "", equippedAvatarVariantId: 3 }, "username")
      ).toMatchObject({ avatarId: null, equippedRingId: null, equippedAvatarVariantId: null });
    });

    it("treats missing isRegistered as discoverable", () => {
      const hit = toPublicSearchHit(
        "legacy",
        { userName: "Legacy" },
        "username"
      );
      expect(hit?.userId).toBe("legacy");
    });

    // FR-9 (COPPA F-5b) — the single choke point every searchUsers modality funnels
    // through, including the raw userNameLower prefix scan.
    describe("FR-9: children never surface in a search result", () => {
      const child = {
        userName: "KidRacer",
        firstName: "Kid",
        lastName: "Racer",
        avatarId: "avatar_2",
        isRegistered: true,
        isChildAccount: true,
      };

      it("returns null for a child on every modality", () => {
        for (const field of ["username", "email"] as const) {
          expect(toPublicSearchHit("kid", child, field)).toBeNull();
        }
      });

      it("returns null for a consented child in a family too (no carve-out here)", () => {
        expect(
          toPublicSearchHit(
            "kid",
            { ...child, activeFamilyId: "fam1" },
            "username"
          )
        ).toBeNull();
      });

      it("pins missing flag ⇒ adult, and explicit false ⇒ adult", () => {
        expect(
          toPublicSearchHit("adult", { userName: "Grown" }, "username")?.userId
        ).toBe("adult");
        expect(
          toPublicSearchHit(
            "adult",
            { userName: "Grown", isChildAccount: false },
            "username"
          )?.userId
        ).toBe("adult");
      });

      it("ignores non-boolean truthy values (only literal true is a child)", () => {
        expect(
          toPublicSearchHit(
            "odd",
            { userName: "Odd", isChildAccount: "true" },
            "username"
          )?.userId
        ).toBe("odd");
      });
    });

    // FR-48 (COPPA F-11): username modality honors a per-user searchability opt-out.
    // toPublicSearchHit is the single choke point that has to carry this check, because
    // the prefix scan in searchByUsername calls it directly (bypassing any wrapper that
    // only guards the exact-match paths) — exactly the same reason FR-9's child check
    // lives here rather than only in the index syncers.
    describe("FR-48: username modality honors a per-user searchability opt-out", () => {
      it("hides a user who set privacy.usernameSearchable: false", () => {
        expect(
          toPublicSearchHit(
            "u2",
            { userName: "OptedOut", privacy: { usernameSearchable: false } },
            "username"
          )
        ).toBeNull();
      });

      it("defaults to searchable when the flag is missing (opt-out, not opt-in)", () => {
        expect(
          toPublicSearchHit("u3", { userName: "Default" }, "username")?.userId
        ).toBe("u3");
      });

      it("does not affect email/phone modalities — the opt-out is username-only", () => {
        const optedOutOfUsername = {
          userName: "OptedOut",
          privacy: { usernameSearchable: false, emailSearchable: true },
          email: "x@example.com",
        };
        expect(toPublicSearchHit("u4", optedOutOfUsername, "username")).toBeNull();
        expect(toPublicSearchHit("u4", optedOutOfUsername, "email")?.userId).toBe(
          "u4"
        );
      });
    });
  });

  // FR-11 (COPPA F-5b): the syncers' eligibility predicate.
  describe("isSearchIndexEligible", () => {
    it("treats a child exactly like a non-registered account", () => {
      expect(isSearchIndexEligible({ isChildAccount: true })).toBe(false);
      expect(
        isSearchIndexEligible({ isRegistered: true, isChildAccount: true })
      ).toBe(false);
      expect(
        isSearchIndexEligible({
          isRegistered: true,
          isChildAccount: true,
          activeFamilyId: "fam1",
        })
      ).toBe(false);
      expect(isSearchIndexEligible({ isRegistered: false })).toBe(false);
      expect(isSearchIndexEligible(null)).toBe(false);
    });

    it("keeps adults eligible, including legacy docs with no flags at all", () => {
      expect(isSearchIndexEligible({})).toBe(true);
      expect(isSearchIndexEligible({ isRegistered: true })).toBe(true);
      expect(isSearchIndexEligible({ isChildAccount: false })).toBe(true);
    });

    // P1 (owner 2026-12-06): an account whose deletion has started is never indexed.
    it("P1: a registered adult with a deletion mark is not eligible", () => {
      const adult = { userName: "Grown", isRegistered: true };
      expect(isSearchIndexEligible(adult)).toBe(true);
      expect(
        isSearchIndexEligible({ ...adult, pendingDeletionRequestedBy: "adult" })
      ).toBe(false);
      expect(
        isSearchIndexEligible({ ...adult, pendingDeletionRequestedAtMillis: 1 })
      ).toBe(false);
      expect(
        isSearchIndexEligible({
          ...adult,
          pendingDeletionRequestedBy: "adult",
          pendingDeletionRequestedAtMillis: 1,
        })
      ).toBe(false);
      // A null value is no mark (same reading as hasPendingDeletionMarker).
      expect(
        isSearchIndexEligible({
          ...adult,
          pendingDeletionRequestedBy: null,
          pendingDeletionRequestedAtMillis: null,
        })
      ).toBe(true);
    });

    /**
     * FR-85 (F-42) / FR-70 / FR-11 pin. FR-85 grants a consented child the `.signedUp`
     * capability through `users/{uid}.entitlementTags`, deliberately NOT by writing
     * `isRegistered: true` — that field is this predicate's input, so the prohibited
     * implementation would have re-indexed children into user search. This asserts the
     * capability grant is inert to every search-eligibility predicate.
     */
    it("FR-85: the signed-up-equivalent tag does not make a child indexable", () => {
      const consentedChild = {
        userName: "KidRacer",
        isChildAccount: true,
        isRegistered: false,
        activeFamilyId: "fam1",
        entitlementTags: ["signedUpEquivalent"],
      };
      expect(isSearchIndexEligible(consentedChild)).toBe(false);
      expect(isRegisteredForSearch(consentedChild)).toBe(false);
      expect(isUsernameSearchableFromUserData(consentedChild)).toBe(false);
      for (const field of ["username", "email"] as const) {
        expect(toPublicSearchHit("kid", consentedChild, field)).toBeNull();
      }
      // Even if some future code path flipped isRegistered, the child check still holds.
      expect(
        isSearchIndexEligible({ ...consentedChild, isRegistered: true })
      ).toBe(false);
    });
  });

  // FR-48 (COPPA F-11): username modality privacy gate. Opt-OUT model — the inverse
  // default from isContactSearchableFromUserData's email/phone gate (utils/validation.ts).
  describe("isUsernameSearchableFromUserData", () => {
    it("defaults to searchable when the flag is missing (opt-out, not opt-in)", () => {
      expect(isUsernameSearchableFromUserData({})).toBe(true);
      expect(isUsernameSearchableFromUserData(null)).toBe(true);
      expect(isUsernameSearchableFromUserData({ privacy: {} })).toBe(true);
    });

    it("returns false when privacy.usernameSearchable is explicitly false", () => {
      expect(
        isUsernameSearchableFromUserData({ privacy: { usernameSearchable: false } })
      ).toBe(false);
    });

    it("returns true when privacy.usernameSearchable is explicitly true", () => {
      expect(
        isUsernameSearchableFromUserData({ privacy: { usernameSearchable: true } })
      ).toBe(true);
    });

    it("ignores non-boolean values and falls back to the opt-out default", () => {
      expect(
        isUsernameSearchableFromUserData({ privacy: { usernameSearchable: "false" } })
      ).toBe(true);
    });

    it("FR-48 + FR-9: a child is never username-searchable, opted in or not", () => {
      expect(
        isUsernameSearchableFromUserData({
          isChildAccount: true,
          privacy: { usernameSearchable: true },
        })
      ).toBe(false);
    });

    it("leaves adults untouched — missing / false isChildAccount ⇒ not a child", () => {
      expect(isUsernameSearchableFromUserData({ isChildAccount: false })).toBe(true);
    });
  });

  describe("auditQueryFingerprint", () => {
    it("fully hashes every modality (see auditRedaction.test.ts for the leak checks)", () => {
      expect(auditQueryFingerprint("email", "john@gmail.com")).toMatch(
        /^email:[0-9a-f]{16}$/
      );
      expect(auditQueryFingerprint("username", "roadtrip")).toMatch(
        /^username:[0-9a-f]{16}$/
      );
    });
  });

  describe("normalizeUsernameLower", () => {
    it("lowercases", () => {
      expect(normalizeUsernameLower(" RoadTrip ")).toBe("roadtrip");
    });
  });
});
