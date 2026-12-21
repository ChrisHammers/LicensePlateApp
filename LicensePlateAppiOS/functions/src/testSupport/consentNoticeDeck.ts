/**
 * F-21 slice 3: the owner-approved copy deck's `notice.*` English, verbatim (generated
 * from the deck JSON, not retyped). The restatement tests compare rendered notices with
 * these literals so a paraphrase in `consentNoticeStrings.ts` fails loudly.
 */
export const NOTICE_DECK = {
  "notice.request.scopes_heading":
    "What you are agreeing to",
  "notice.request.scope_core.join":
    "Family play: required to join a family. We save your child's nickname, cartoon avatar and cosmetics, game activity (plates found, scores, ranks, achievements, the trips they join, and the names they give to trips), the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID the app creates, and account dates and settings, plus a notification token if notifications are on, basic device details, and crash reports. Some of this was already sent to us when your child entered your family's share code (Privacy Policy, section 12.1). Members of your family can see the nickname, avatar, and scores, and people on a trip with your child see that trip; while the trip is in progress, they are always family. Their apps can also read the rest of your child's profile, including the home state or province. Notifications are about your family, your trips, and play reminders, never ads.",
  "notice.request.scope_core.member_flag":
    "Family play: required to stay in the family. We save this player's nickname, cartoon avatar and cosmetics, game activity (plates found, scores, ranks, achievements, the trips they join, and the names they give to trips), the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID the app creates, and account dates and settings, plus a notification token if notifications are on, basic device details, and crash reports. The account also keeps what it already holds, such as earlier play and an email address the player signed up with. Until you confirm, the player stays in the family and their play is still sent to us and saved. Members of your family can see the nickname, avatar, and scores, and people on a trip with them see that trip; while the trip is in progress, they are always family. Their apps can also read the rest of this player's profile, including the home state or province. Notifications are about your family, your trips, and play reminders, never ads.",
  "notice.scopes_unavailable":
    "Not available yet (off for every child, nothing collected): usage analytics, ads made for kids, location shared with family, and being seen by other families. If we ever offer one of these, a parent or guardian who is a captain of your family will be asked first.",
  "notice.interstitial.scopes_heading":
    "By confirming, you agree to:",
  "notice.interstitial.scope_core":
    "Family play: your child's nickname, cartoon avatar and cosmetics, game activity, the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID, account dates and settings, basic device details, crash reports, and a notification token if notifications are on are saved. Members of your family can see the nickname, avatar, and scores, and people on a trip with your child see that trip; while the trip is in progress, they are always family. Their apps can also read the rest of your child's profile, including the home state or province. Notifications are about your family, your trips, and play reminders, never ads. This is required for your child to play in your family.",
  "notice.plus.scopes_heading":
    "What you agreed to",
  "notice.plus.scope_core.join":
    "Family play (required to join a family): we save this player's nickname, cartoon avatar and cosmetics, game activity, the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID, and account dates and settings, plus a notification token if notifications are on, basic device details, and crash reports. Members of your family can see the nickname, avatar, and scores, and people on a trip with them see that trip. Their apps can also read the rest of this player's profile, including the home state or province. Notifications are about your family, your trips, and play reminders.",
  "notice.plus.scope_core.member_flag":
    "Family play (required to stay in the family): we save this player's nickname, cartoon avatar and cosmetics, game activity, the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID, and account dates and settings, plus a notification token if notifications are on, basic device details, and crash reports. The account also keeps what it already holds, such as earlier play and an email address the player signed up with. Members of your family can see the nickname, avatar, and scores, and people on a trip with them see that trip. Their apps can also read the rest of this player's profile, including the home state or province. Notifications are about your family, your trips, and play reminders.",
  "notice.plus.scopes_unavailable":
    "Nothing else is turned on: usage analytics, ads made for kids, location shared with family, and being seen by other families are not available and are off.",
  "notice.confirmed.title":
    "Consent confirmed",
  "notice.confirmed.body.join":
    "Thank you. The player's account is now active in your family. You agreed to Family play: their nickname, cartoon avatar, and game activity are saved and shown to your family, and notifications are about your family, your trips, and play reminders. Nothing else is turned on: usage analytics, ads made for kids, location shared with family, and being seen by other families are not available. You can review this, or withdraw consent, at any time: in Family settings in the RoadTrip Royale app while you are the family's creator or a captain, or by contacting us at support@roadtriproyale.com.",
  "notice.confirmed.body.member_flag":
    "Thank you. Their account stays active in your family. You agreed to Family play: their nickname, cartoon avatar, and game activity are saved and shown to your family, and notifications are about your family, your trips, and play reminders. Nothing else is turned on: usage analytics, ads made for kids, location shared with family, and being seen by other families are not available. You can review this, or withdraw consent, at any time: in Family settings in the RoadTrip Royale app while you are the family's creator or a captain, or by contacting us at support@roadtriproyale.com.",
  "notice.failure.scope_selection_invalid.title":
    "This link can't be completed",
  "notice.failure.scope_selection_invalid.body":
    "What this link asked you to agree to has changed, so it can't go through, and trying again won't help. Open RoadTrip Royale and approve the request again; you'll get a fresh email.",
  "notice.reject.consent_text_outdated":
    "This version of RoadTrip Royale can't approve a child. Update the app to the latest version and try again.",
  "notice.reject.consent_scopes_invalid":
    "This version of RoadTrip Royale can't approve a child. Update the app to the latest version and try again.",
} as const;
