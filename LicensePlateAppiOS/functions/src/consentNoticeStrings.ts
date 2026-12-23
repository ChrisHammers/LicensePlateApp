/**
 * F-21 (FR-65 / FR-103; slice 6 = NP-2's email part): every word of the server-shown
 * consent notices, in English, Latin American Spanish (es-419, "tú") and Canadian French
 * (fr-CA, "vous", "courriel"):
 *  - the consent-request email (subject, lede, the "What you are agreeing to"
 *    restatement, who sees it, how it is used, the Privacy Policy line with its link
 *    (C14), the link and expiry lines, the button);
 *  - the confirmation link's pre-button page (rendered in all three languages, stacked,
 *    because it reads nothing about the request);
 *  - the endpoint's result pages (confirmed, already confirmed, expired, not valid,
 *    something went wrong, and each permanent failure);
 *  - the plus notice;
 *  - the two HttpsError messages the child-consent entry points refuse with.
 *
 * The English is the owner-approved copy deck's (`notice.*` keys) character for
 * character, and every other English string is byte-identical to what the builders
 * shipped before slice 6. The Spanish and French reuse the app's own wording for the same
 * concepts (Juego en familia / Jeu en famille, capitán / capitaine, the four card names).
 *
 * The text sits under CONSENT_NOTICE_TEXT_VERSION (childAccountCore.ts):
 * `consentNoticeTextLock.test.ts` hashes `consentNoticeTextHashInput()` (all three
 * languages) and compares it with CONSENT_NOTICE_TEXT_HASH, so no string here can change
 * unnoticed. The owner's rule of 2026-12-20: a change sets CONSENT_NOTICE_TEXT_VERSION to
 * that day's date in the same commit (between 2026-12-01 and that day the label was kept
 * through three pre-release edits).
 *
 * Shape: one `ConsentNoticeStrings` table per language. Lists and names are composed from
 * data, never code, so the whole table stays hashable. Templates carry `{child}`,
 * `{family}` and `{hours}` placeholders that the builders fill (consentRequestsCore.ts).
 */

import type { ConsentScopeId } from "./childAccountCore";

/** The languages a consent notice is written in. Anything else renders as English. */
export const CONSENT_NOTICE_LANGUAGES = ["en", "es", "fr"] as const;

export type ConsentNoticeLanguage = (typeof CONSENT_NOTICE_LANGUAGES)[number];

/**
 * The lenient read of `noticeLanguage` (the captain's app language, sent beside the
 * consent scopes and stored on the consent request): exactly "es" or "fr" selects that
 * language; absent, unknown or malformed is English, never a refusal (builds from before
 * slice 6 send nothing).
 */
export function resolveConsentNoticeLanguage(value: unknown): ConsentNoticeLanguage {
  return value === "es" || value === "fr" ? value : "en";
}

/** A scope that can be listed as "not available": every catalog scope except core. */
export type ListableConsentScopeId = Exclude<ConsentScopeId, "core">;

/** Per-kind variants: a child joining (`join`) vs an existing member marked as a child. */
export interface ConsentNoticeKindVariants {
  join: string;
  memberFlag: string;
}

/** "A, B, C, and D" — the pieces of a language's list grammar. */
export interface ConsentNoticeListGrammar {
  /** Between two items when there are exactly two. */
  pairSeparator: string;
  /** Between items, except before the last of three or more. */
  separator: string;
  /** Before the last of three or more. */
  finalSeparator: string;
}

/** A bold label followed by the rest of its line ("Who can see it: only members…"). */
export interface ConsentNoticeLabelledLine {
  label: string;
  body: string;
}

/** A result page: its title (also the heading) and its one paragraph. */
export interface ConsentNoticePage {
  title: string;
  body: string;
}

export interface ConsentNoticeStrings {
  /** The language's own name, for the stacked page's language links. */
  languageName: string;
  /** How a child or family name is quoted in plain text ("Speedy", «&nbsp;Speedy&nbsp;»). */
  nameQuote: { open: string; close: string };
  /** Used when the request carries no family or child name. */
  fallback: { family: string; child: string };
  list: ConsentNoticeListGrammar;
  /** How each scope is named inside the "not available" lists. */
  scopeListNames: Readonly<Record<ListableConsentScopeId, string>>;
  /** The consent button, in the request email and on the pre-button page. */
  consentButton: string;
  request: {
    /** Template: {child}, {family} (bare). */
    subject: ConsentNoticeKindVariants;
    /** The email's heading. */
    title: string;
    /** Template: {child}, {family} (quoted in text, bold in HTML). */
    lede: ConsentNoticeKindVariants;
    /** notice.request.scopes_heading */
    scopesHeading: string;
    /** notice.request.scope_core.join / .member_flag */
    scopeCore: ConsentNoticeKindVariants;
    notCollected: string;
    whoCanSee: ConsentNoticeLabelledLine;
    howUsed: ConsentNoticeLabelledLine;
    /**
     * C14 (16 CFR 312.4(c)(1)): the direct notice's hyperlink to the online notice. `url`
     * is the Privacy Policy page in the notice's own language and is rendered as the link.
     */
    privacyPolicy: { label: string; body: string; url: string };
    /** Template: {hours}. Text part only, followed by the link. */
    linkIntro: string;
    /** Template: {hours}. HTML part only, before the refusal line. */
    linkExpiry: string;
    /** What happens without consent. */
    refusal: ConsentNoticeKindVariants;
  };
  /** notice.scopes_unavailable, split around the list of unavailable scopes. */
  scopesUnavailable: { prefix: string; suffix: string };
  interstitial: {
    pageTitle: string;
    title: string;
    intro: string;
    /** notice.interstitial.scopes_heading */
    scopesHeading: string;
    /** notice.interstitial.scope_core (kind-neutral) */
    scopeCore: string;
    footer: string;
  };
  plus: {
    /** Template: {child} (bare). */
    subject: string;
    title: string;
    /** Template: {child}, {family} (quoted in text, bold in HTML). */
    intro: string;
    /** notice.plus.scopes_heading */
    scopesHeading: string;
    /** notice.plus.scope_core.join / .member_flag */
    scopeCore: ConsentNoticeKindVariants;
    /** notice.plus.scopes_unavailable, split around the list of unavailable scopes. */
    scopesUnavailable: { prefix: string; suffix: string };
    withdraw: ConsentNoticeLabelledLine;
    notYou: string;
  };
  confirmed: {
    /** notice.confirmed.title */
    title: string;
    /** notice.confirmed.body.join / .member_flag */
    body: ConsentNoticeKindVariants;
  };
  /** The endpoint's generic result pages. */
  pages: {
    alreadyConfirmed: ConsentNoticePage;
    expired: ConsentNoticePage;
    refused: ConsentNoticePage;
    error: ConsentNoticePage;
  };
  /** One page per permanent `commitGuardianConfirmation` refusal reason. */
  failure: {
    /** notice.failure.scope_selection_invalid.title / .body */
    scopeSelectionInvalid: ConsentNoticePage;
    missingAgeOutMarker: ConsentNoticePage;
    childGone: ConsentNoticePage;
    otherFamily: ConsentNoticePage;
    rowGone: ConsentNoticePage;
    memberGone: ConsentNoticePage;
    /** SRS L126: the adult who approved is no longer the creator or a captain. */
    guardianNotManager: ConsentNoticePage;
  };
  reject: {
    /** notice.reject.consent_text_outdated */
    consentTextOutdated: string;
    /** notice.reject.consent_scopes_invalid (the same text on purpose) */
    consentScopesInvalid: string;
  };
}

const EN: ConsentNoticeStrings = {
  languageName: "English",
  nameQuote: { open: "\"", close: "\"" },
  fallback: { family: "your family", child: "your family's player" },
  list: { pairSeparator: " and ", separator: ", ", finalSeparator: ", and " },
  scopeListNames: {
    analytics_internal: "usage analytics",
    ads_child_directed: "ads made for kids",
    location_family_shared: "location shared with family",
    cross_family_visibility: "being seen by other families",
  },
  consentButton: "I consent — activate this account",
  request: {
    subject: {
      join: "Confirm your consent for {child} to join {family} on RoadTrip Royale",
      memberFlag: "Confirm your consent for {child} to continue in {family} on RoadTrip Royale",
    },
    title: "Confirm your consent",
    lede: {
      join: "You (or another manager of the {family} family) approved a request from the player {child} to join your family in RoadTrip Royale. Because this player indicated they are a child (under 13, or under 14 in Quebec), the law requires your verifiable consent before their account becomes active.",
      memberFlag:
        "You (or another manager of the {family} family) marked the family member {child} in RoadTrip Royale as a child (under 13, or under 14 in Quebec). Their account is already protected; the law requires your verifiable consent for them to continue playing as part of your family.",
    },
    scopesHeading: "What you are agreeing to",
    scopeCore: {
      join: "Family play: required to join a family. We save your child's nickname, cartoon avatar and cosmetics, game activity (plates found, scores, ranks, achievements, the trips they join, and the names they give to trips), the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID the app creates, and account dates and settings, plus a notification token if notifications are on, basic device details, and crash reports. Some of this was already sent to us when your child entered your family's share code (Privacy Policy, section 12.1). Members of your family can see the nickname, avatar, and scores, and people on a trip with your child see that trip; while the trip is in progress, they are always family. Their apps can also read the rest of your child's profile, including the home state or province. Notifications are about your family, your trips, and play reminders, never ads.",
      memberFlag:
        "Family play: required to stay in the family. We save this player's nickname, cartoon avatar and cosmetics, game activity (plates found, scores, ranks, achievements, the trips they join, and the names they give to trips), the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID the app creates, and account dates and settings, plus a notification token if notifications are on, basic device details, and crash reports. The account also keeps what it already holds, such as earlier play and an email address the player signed up with. Until you confirm, the player stays in the family and their play is still sent to us and saved. Members of your family can see the nickname, avatar, and scores, and people on a trip with them see that trip; while the trip is in progress, they are always family. Their apps can also read the rest of this player's profile, including the home state or province. Notifications are about your family, your trips, and play reminders, never ads.",
    },
    notCollected:
      "Apart from what is listed above, we do not collect their real name, photos, contact information, or precise location, and there is no chat or messaging.",
    whoCanSee: {
      label: "Who can see it:",
      body: "only members of your family group, which you control, and the creator and captains of a family your child asks to join while that request is waiting. People who played a trip with your child keep that finished trip. Nothing is public, and children cannot be found or contacted by other users.",
    },
    howUsed: {
      label: "How it is used:",
      body: "to run the game and sync your family's shared trips. It is never used for advertising and never sold.",
    },
    privacyPolicy: {
      label: "Privacy Policy:",
      body: "the full policy, with its section on children, is at",
      url: "https://roadtriproyale.com/privacy",
    },
    linkIntro: "To give your consent, open this link within {hours} hours:",
    linkExpiry: "This link works once and expires in {hours} hours.",
    refusal: {
      join: "If you do not consent, do nothing: the request expires, and our nightly cleanup deletes the temporary account made for this request, usually within a day after the link stops working (it is kept while another request by the same player is waiting). An account the player still has from an earlier family is kept, and we keep a record that the request was made, without any name (see the Privacy Policy). You can withdraw consent at any time: in the app under Family settings while you are the family's creator or a captain, or by contacting us. Withdrawing stops sending their play and profile to us and lets you delete their data.",
      memberFlag:
        "If you do not consent, do nothing: the request expires, and a nightly check after the link stops working (normally the first one) removes this player from the family. Until then their play is still sent to us and saved. Their account is then kept, protected and paused, and deleted 36 months after its last recorded use, or later (see the Privacy Policy, section 9). A player who signed up can delete it sooner in the app, and you can ask us by email to delete it. You can withdraw consent at any time: in the app under Family settings while you are the family's creator or a captain, or by contacting us. Withdrawing stops sending their play and profile to us and lets you delete their data.",
    },
  },
  scopesUnavailable: {
    prefix: "Not available yet (off for every child, nothing collected): ",
    suffix:
      ". If we ever offer one of these, a parent or guardian who is a captain of your family will be asked first.",
  },
  interstitial: {
    pageTitle: "Confirm parental consent",
    title: "One more step",
    intro:
      "You followed a parental-consent link from a RoadTrip Royale email. To confirm your consent and activate the player's account, press the button below.",
    scopesHeading: "By confirming, you agree to:",
    scopeCore:
      "Family play: your child's nickname, cartoon avatar and cosmetics, game activity, the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID, account dates and settings, basic device details, crash reports, and a notification token if notifications are on are saved. Members of your family can see the nickname, avatar, and scores, and people on a trip with your child see that trip; while the trip is in progress, they are always family. Their apps can also read the rest of your child's profile, including the home state or province. Notifications are about your family, your trips, and play reminders, never ads. This is required for your child to play in your family.",
    footer:
      "Nothing happens without the button. If you did not expect this page, you can simply close it.",
  },
  plus: {
    subject: "Your consent for {child} on RoadTrip Royale — and how to withdraw it",
    title: "A record of your consent",
    intro:
      "This is a follow-up to the consent you recently confirmed for the player {child} in the {family} family on RoadTrip Royale. U.S. law (COPPA) requires this second notice so you have a record of that consent and a way to change your mind.",
    scopesHeading: "What you agreed to",
    scopeCore: {
      join: "Family play (required to join a family): we save this player's nickname, cartoon avatar and cosmetics, game activity, the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID, and account dates and settings, plus a notification token if notifications are on, basic device details, and crash reports. Members of your family can see the nickname, avatar, and scores, and people on a trip with them see that trip. Their apps can also read the rest of this player's profile, including the home state or province. Notifications are about your family, your trips, and play reminders.",
      memberFlag:
        "Family play (required to stay in the family): we save this player's nickname, cartoon avatar and cosmetics, game activity, the month and year they turn 13 (14 in Quebec), the home state or province given with the age, an account ID, and account dates and settings, plus a notification token if notifications are on, basic device details, and crash reports. The account also keeps what it already holds, such as earlier play and an email address the player signed up with. Members of your family can see the nickname, avatar, and scores, and people on a trip with them see that trip. Their apps can also read the rest of this player's profile, including the home state or province. Notifications are about your family, your trips, and play reminders.",
    },
    scopesUnavailable: {
      prefix: "Nothing else is turned on: ",
      suffix: " are not available and are off.",
    },
    withdraw: {
      label: "To withdraw consent at any time:",
      body: "open RoadTrip Royale and go to Family settings. This works while you are the family's creator or a captain; you can also contact us at support@roadtriproyale.com. Withdrawing stops sending the player's play and profile to us and lets you delete their data.",
    },
    notYou:
      "If you did not confirm this consent, open Family settings and remove the player from your family — that withdraws the consent and stops sending their play and profile to us.",
  },
  confirmed: {
    title: "Consent confirmed",
    body: {
      join: "Thank you. The player's account is now active in your family. You agreed to Family play: their nickname, cartoon avatar, and game activity are saved and shown to your family, and notifications are about your family, your trips, and play reminders. Nothing else is turned on: usage analytics, ads made for kids, location shared with family, and being seen by other families are not available. You can review this, or withdraw consent, at any time: in Family settings in the RoadTrip Royale app while you are the family's creator or a captain, or by contacting us at support@roadtriproyale.com.",
      memberFlag:
        "Thank you. Their account stays active in your family. You agreed to Family play: their nickname, cartoon avatar, and game activity are saved and shown to your family, and notifications are about your family, your trips, and play reminders. Nothing else is turned on: usage analytics, ads made for kids, location shared with family, and being seen by other families are not available. You can review this, or withdraw consent, at any time: in Family settings in the RoadTrip Royale app while you are the family's creator or a captain, or by contacting us at support@roadtriproyale.com.",
    },
  },
  pages: {
    alreadyConfirmed: {
      title: "Already confirmed",
      body: "This consent was already confirmed — nothing more to do. You can manage it from Family settings in the app while you are the family's creator or a captain, or by contacting us at support@roadtriproyale.com.",
    },
    expired: {
      title: "Link expired",
      body: "This confirmation link has expired and the pending request has been closed. If you still want to add this player, approve their request again in the app and a fresh email will be sent.",
    },
    refused: {
      title: "Link not valid",
      body: "This link is not valid. If you meant to confirm consent, use the most recent email, or approve the request again in the app to receive a fresh one.",
    },
    error: {
      title: "Something went wrong",
      body: "We could not process this confirmation. Please try the link again in a moment.",
    },
  },
  failure: {
    scopeSelectionInvalid: {
      title: "This link can't be completed",
      body: "What this link asked you to agree to has changed, so it can't go through, and trying again won't help. Open RoadTrip Royale and approve the request again; you'll get a fresh email.",
    },
    missingAgeOutMarker: {
      title: "This link can't be completed",
      body: "This player's account was set up before the app started saving a detail this step now needs, so this link can't go through — trying it again won't change that. The fix: have the player delete and reinstall RoadTrip Royale, then re-enter your family's share code. You'll get a new confirmation email, and that link will work.",
    },
    childGone: {
      title: "This player's account no longer exists",
      body: "The player this link was for has deleted their account, or it was removed, so there is nothing left to confirm — trying the link again won't change that. If they still want to join your family, they can set up the app again and send a new request, which will send you a fresh confirmation email.",
    },
    otherFamily: {
      title: "This player already joined a different family",
      body: "Since this link was sent, this player joined a different family, so this request no longer applies — trying it again won't change that. If you still want them in your family, ask them to leave their current family and send a new request to join yours.",
    },
    rowGone: {
      title: "This request is no longer active",
      body: "The original request to join your family is no longer active — it may have been cancelled or withdrawn — so this link can't be completed, and trying it again won't change that. If you still want to add this player, have them send a new request and approve it again; you'll get a fresh confirmation email.",
    },
    memberGone: {
      title: "This player is no longer in your family",
      body: "The player this link was for is no longer part of your family — they may have left or been removed — so there's nothing left to confirm, and trying the link again won't change that. If you still want them in your family, they will need to rejoin, which will send you a new confirmation email.",
    },
    guardianNotManager: {
      title: "You no longer manage this family",
      body: "This link was sent to you as the creator or a captain of this family. You no longer hold that role, so this link can't be completed, and trying it again won't change that. If the family still wants this, its creator or a captain can do the step again in RoadTrip Royale and will get a fresh confirmation email.",
    },
  },
  reject: {
    consentTextOutdated:
      "This version of RoadTrip Royale can't approve a child. Update the app to the latest version and try again.",
    consentScopesInvalid:
      "This version of RoadTrip Royale can't approve a child. Update the app to the latest version and try again.",
  },
};

/** Latin American Spanish (es-419), addressed with "tú", in the app's own vocabulary. */
const ES: ConsentNoticeStrings = {
  languageName: "Español",
  nameQuote: { open: "\"", close: "\"" },
  fallback: { family: "tu familia", child: "el jugador de tu familia" },
  list: { pairSeparator: " y ", separator: ", ", finalSeparator: " y " },
  scopeListNames: {
    analytics_internal: "Analítica de uso",
    ads_child_directed: "Anuncios para niños",
    location_family_shared: "Ubicación compartida con la familia",
    cross_family_visibility: "Visible para otras familias",
  },
  consentButton: "Doy mi consentimiento — activar esta cuenta",
  request: {
    subject: {
      join: "Confirma tu consentimiento para que {child} se una a {family} en RoadTrip Royale",
      memberFlag: "Confirma tu consentimiento para que {child} siga en {family} en RoadTrip Royale",
    },
    title: "Confirma tu consentimiento",
    lede: {
      join: "Tú (u otra persona que administra la familia {family}) aprobaste una solicitud del jugador {child} para unirse a tu familia en RoadTrip Royale. Como este jugador indicó que es un menor (menos de 13 años, o menos de 14 en Quebec), la ley exige tu consentimiento verificable antes de que su cuenta se active.",
      memberFlag:
        "Tú (u otra persona que administra la familia {family}) marcaste al miembro de la familia {child} en RoadTrip Royale como menor (menos de 13 años, o menos de 14 en Quebec). Su cuenta ya está protegida; la ley exige tu consentimiento verificable para que siga jugando como parte de tu familia.",
    },
    scopesHeading: "Lo que estás aceptando",
    scopeCore: {
      join: "Juego en familia: obligatorio para unirse a una familia. Guardamos el apodo de tu hijo, su avatar de caricatura y sus cosméticos, su actividad de juego (placas encontradas, puntajes, rangos, logros, los viajes a los que se une y los nombres que les pone a los viajes), el mes y el año en que cumple 13 años (14 en Quebec), el estado o provincia de residencia indicado junto con la edad, un ID de cuenta que crea la app, y las fechas y la configuración de la cuenta, además de un token de notificaciones si las notificaciones están activadas, datos básicos del dispositivo e informes de fallos. Una parte de esto ya se nos envió cuando tu hijo ingresó el código para compartir de tu familia (Política de Privacidad, sección 12.1). Los miembros de tu familia pueden ver el apodo, el avatar y los puntajes, y las personas que están en un viaje con tu hijo ven ese viaje; mientras el viaje está en curso, siempre son de la familia. Sus apps también pueden leer el resto del perfil de tu hijo, incluido el estado o provincia de residencia. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego, nunca anuncios.",
      memberFlag:
        "Juego en familia: obligatorio para seguir en la familia. Guardamos el apodo de este jugador, su avatar de caricatura y sus cosméticos, su actividad de juego (placas encontradas, puntajes, rangos, logros, los viajes a los que se une y los nombres que les pone a los viajes), el mes y el año en que cumple 13 años (14 en Quebec), el estado o provincia de residencia indicado junto con la edad, un ID de cuenta que crea la app, y las fechas y la configuración de la cuenta, además de un token de notificaciones si las notificaciones están activadas, datos básicos del dispositivo e informes de fallos. La cuenta también conserva lo que ya contiene, como su actividad de juego anterior y un correo electrónico con el que el jugador se registró. Hasta que lo confirmes, el jugador sigue en la familia y su actividad de juego se nos sigue enviando y guardando. Los miembros de tu familia pueden ver el apodo, el avatar y los puntajes, y las personas que están en un viaje con este jugador ven ese viaje; mientras el viaje está en curso, siempre son de la familia. Sus apps también pueden leer el resto del perfil de este jugador, incluido el estado o provincia de residencia. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego, nunca anuncios.",
    },
    notCollected:
      "Aparte de lo indicado arriba, no recopilamos el nombre real, las fotos, la información de contacto ni la ubicación precisa del menor, y no hay chat ni mensajería.",
    whoCanSee: {
      label: "Quién puede verlo:",
      body: "solo los miembros de tu grupo familiar, que tú controlas, y el creador y los capitanes de una familia a la que tu hijo pida unirse, mientras esa solicitud esté pendiente. Las personas que jugaron un viaje con tu hijo conservan ese viaje terminado. Nada es público, y otros usuarios no pueden encontrar ni contactar a los menores.",
    },
    howUsed: {
      label: "Cómo se usa:",
      body: "para hacer funcionar el juego y sincronizar los viajes compartidos de tu familia. Nunca se usa para publicidad y nunca se vende.",
    },
    privacyPolicy: {
      label: "Política de Privacidad:",
      body: "la política completa, con su sección sobre menores, está en",
      url: "https://roadtriproyale.com/es-419/privacy",
    },
    linkIntro: "Para dar tu consentimiento, abre este enlace en un plazo de {hours} horas:",
    linkExpiry: "Este enlace funciona una sola vez y vence en {hours} horas.",
    refusal: {
      join: "Si no das tu consentimiento, no hagas nada: la solicitud vence, y nuestra limpieza nocturna elimina la cuenta temporal creada para esta solicitud, por lo general en el plazo de un día después de que el enlace deje de funcionar (se conserva mientras otra solicitud del mismo jugador esté en espera). Una cuenta que el jugador todavía tenga de una familia anterior se conserva, y guardamos un registro de que se hizo la solicitud, sin ningún nombre (consulta la Política de Privacidad). Puedes retirar tu consentimiento en cualquier momento: en la app, en Configuración de la familia, mientras seas el creador o un capitán de la familia, o contactándonos. Al retirarlo, se deja de enviarnos su actividad de juego y su perfil, y puedes eliminar sus datos.",
      memberFlag:
        "Si no das tu consentimiento, no hagas nada: la solicitud vence, y una revisión nocturna después de que el enlace deje de funcionar (normalmente la primera) quita a este jugador de la familia. Hasta entonces, su actividad de juego se nos sigue enviando y guardando. Después, su cuenta se conserva, protegida y en pausa, y se elimina 36 meses después de su último uso registrado, o más tarde (consulta la Política de Privacidad, sección 9). Un jugador que se registró puede eliminarla antes en la app, y tú puedes pedirnos por correo electrónico que la eliminemos. Puedes retirar tu consentimiento en cualquier momento: en la app, en Configuración de la familia, mientras seas el creador o un capitán de la familia, o contactándonos. Al retirarlo, se deja de enviarnos su actividad de juego y su perfil, y puedes eliminar sus datos.",
    },
  },
  scopesUnavailable: {
    prefix: "Aún no disponibles (desactivadas para todos los menores; no se recopila nada): ",
    suffix:
      ". Si algún día ofrecemos alguna de estas opciones, primero se le preguntará a un padre, una madre o un tutor que sea capitán de tu familia.",
  },
  interstitial: {
    pageTitle: "Confirmar el consentimiento parental",
    title: "Un paso más",
    intro:
      "Abriste un enlace de consentimiento parental de un correo electrónico de RoadTrip Royale. Para confirmar tu consentimiento y activar la cuenta del jugador, presiona el botón de abajo.",
    scopesHeading: "Al confirmar, aceptas lo siguiente:",
    scopeCore:
      "Juego en familia: se guardan el apodo de tu hijo, su avatar de caricatura y sus cosméticos, su actividad de juego, el mes y el año en que cumple 13 años (14 en Quebec), el estado o provincia de residencia indicado junto con la edad, un ID de cuenta, las fechas y la configuración de la cuenta, datos básicos del dispositivo, informes de fallos y un token de notificaciones si las notificaciones están activadas. Los miembros de tu familia pueden ver el apodo, el avatar y los puntajes, y las personas que están en un viaje con tu hijo ven ese viaje; mientras el viaje está en curso, siempre son de la familia. Sus apps también pueden leer el resto del perfil de tu hijo, incluido el estado o provincia de residencia. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego, nunca anuncios. Esto es obligatorio para que tu hijo juegue en tu familia.",
    footer: "No sucede nada hasta que presiones el botón. Si no esperabas esta página, puedes simplemente cerrarla.",
  },
  plus: {
    subject: "Tu consentimiento para {child} en RoadTrip Royale — y cómo retirarlo",
    title: "Un registro de tu consentimiento",
    intro:
      "Este es un seguimiento del consentimiento que confirmaste recientemente para el jugador {child} en la familia {family} en RoadTrip Royale. La ley de EE. UU. (COPPA) exige este segundo aviso para que tengas un registro de ese consentimiento y una forma de cambiar de opinión.",
    scopesHeading: "Lo que aceptaste",
    scopeCore: {
      join: "Juego en familia (obligatorio para unirse a una familia): guardamos el apodo de este jugador, su avatar de caricatura y sus cosméticos, su actividad de juego, el mes y el año en que cumple 13 años (14 en Quebec), el estado o provincia de residencia indicado junto con la edad, un ID de cuenta, y las fechas y la configuración de la cuenta, además de un token de notificaciones si las notificaciones están activadas, datos básicos del dispositivo e informes de fallos. Los miembros de tu familia pueden ver el apodo, el avatar y los puntajes, y las personas que están en un viaje con este jugador ven ese viaje. Sus apps también pueden leer el resto del perfil de este jugador, incluido el estado o provincia de residencia. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego.",
      memberFlag:
        "Juego en familia (obligatorio para seguir en la familia): guardamos el apodo de este jugador, su avatar de caricatura y sus cosméticos, su actividad de juego, el mes y el año en que cumple 13 años (14 en Quebec), el estado o provincia de residencia indicado junto con la edad, un ID de cuenta, y las fechas y la configuración de la cuenta, además de un token de notificaciones si las notificaciones están activadas, datos básicos del dispositivo e informes de fallos. La cuenta también conserva lo que ya contiene, como su actividad de juego anterior y un correo electrónico con el que el jugador se registró. Los miembros de tu familia pueden ver el apodo, el avatar y los puntajes, y las personas que están en un viaje con este jugador ven ese viaje. Sus apps también pueden leer el resto del perfil de este jugador, incluido el estado o provincia de residencia. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego.",
    },
    scopesUnavailable: {
      prefix: "No se activa nada más: ",
      suffix: " no están disponibles y están desactivados.",
    },
    withdraw: {
      label: "Para retirar tu consentimiento en cualquier momento:",
      body: "abre RoadTrip Royale y ve a Configuración de la familia. Esto funciona mientras seas el creador o un capitán de la familia; también puedes escribirnos a support@roadtriproyale.com. Al retirarlo, se deja de enviarnos la actividad de juego y el perfil del jugador, y puedes eliminar sus datos.",
    },
    notYou:
      "Si no confirmaste este consentimiento, abre Configuración de la familia y quita al jugador de tu familia — eso retira el consentimiento y deja de enviarnos su actividad de juego y su perfil.",
  },
  confirmed: {
    title: "Consentimiento confirmado",
    body: {
      join: "Gracias. La cuenta del jugador ya está activa en tu familia. Aceptaste el Juego en familia: su apodo, su avatar de caricatura y su actividad de juego se guardan y se muestran a tu familia, y las notificaciones son sobre tu familia, tus viajes y recordatorios de juego. No se activa nada más: Analítica de uso, Anuncios para niños, Ubicación compartida con la familia y Visible para otras familias no están disponibles. Puedes revisar esto, o retirar tu consentimiento, en cualquier momento: en Configuración de la familia en la app RoadTrip Royale, mientras seas el creador o un capitán de la familia, o escribiéndonos a support@roadtriproyale.com.",
      memberFlag:
        "Gracias. La cuenta del jugador sigue activa en tu familia. Aceptaste el Juego en familia: su apodo, su avatar de caricatura y su actividad de juego se guardan y se muestran a tu familia, y las notificaciones son sobre tu familia, tus viajes y recordatorios de juego. No se activa nada más: Analítica de uso, Anuncios para niños, Ubicación compartida con la familia y Visible para otras familias no están disponibles. Puedes revisar esto, o retirar tu consentimiento, en cualquier momento: en Configuración de la familia en la app RoadTrip Royale, mientras seas el creador o un capitán de la familia, o escribiéndonos a support@roadtriproyale.com.",
    },
  },
  pages: {
    alreadyConfirmed: {
      title: "Ya confirmado",
      body: "Este consentimiento ya se confirmó — no hay nada más que hacer. Puedes administrarlo desde Configuración de la familia en la app, mientras seas el creador o un capitán de la familia, o escribiéndonos a support@roadtriproyale.com.",
    },
    expired: {
      title: "Enlace vencido",
      body: "Este enlace de confirmación venció y la solicitud pendiente se cerró. Si todavía quieres agregar a este jugador, vuelve a aprobar su solicitud en la app y se enviará un correo electrónico nuevo.",
    },
    refused: {
      title: "Enlace no válido",
      body: "Este enlace no es válido. Si querías confirmar el consentimiento, usa el correo electrónico más reciente, o vuelve a aprobar la solicitud en la app para recibir uno nuevo.",
    },
    error: {
      title: "Algo salió mal",
      body: "No pudimos procesar esta confirmación. Vuelve a intentar abrir el enlace en un momento.",
    },
  },
  failure: {
    scopeSelectionInvalid: {
      title: "Este enlace no se puede completar",
      body: "Lo que este enlace te pedía aceptar cambió, así que no se puede completar, y volver a intentarlo no servirá. Abre RoadTrip Royale y vuelve a aprobar la solicitud; recibirás un correo electrónico nuevo.",
    },
    missingAgeOutMarker: {
      title: "Este enlace no se puede completar",
      body: "La cuenta de este jugador se configuró antes de que la app empezara a guardar un dato que este paso ahora necesita, así que este enlace no se puede completar — volver a intentarlo no lo cambiará. La solución: pide al jugador que elimine y vuelva a instalar RoadTrip Royale, y que luego ingrese otra vez el código de compartir de tu familia. Recibirás un nuevo correo electrónico de confirmación, y ese enlace sí funcionará.",
    },
    childGone: {
      title: "La cuenta de este jugador ya no existe",
      body: "El jugador para quien era este enlace eliminó su cuenta, o su cuenta fue eliminada, así que no queda nada por confirmar — volver a intentar el enlace no lo cambiará. Si todavía quiere unirse a tu familia, puede configurar la app de nuevo y enviar una nueva solicitud, y recibirás un nuevo correo electrónico de confirmación.",
    },
    otherFamily: {
      title: "Este jugador ya se unió a otra familia",
      body: "Desde que se envió este enlace, este jugador se unió a otra familia, así que esta solicitud ya no aplica — volver a intentarlo no lo cambiará. Si todavía quieres que esté en tu familia, pídele que salga de su familia actual y envíe una nueva solicitud para unirse a la tuya.",
    },
    rowGone: {
      title: "Esta solicitud ya no está activa",
      body: "La solicitud original para unirse a tu familia ya no está activa — es posible que se haya cancelado o retirado — así que este enlace no se puede completar, y volver a intentarlo no lo cambiará. Si todavía quieres agregar a este jugador, pídele que envíe una nueva solicitud y vuelve a aprobarla; recibirás un nuevo correo electrónico de confirmación.",
    },
    memberGone: {
      title: "Este jugador ya no está en tu familia",
      body: "El jugador para quien era este enlace ya no forma parte de tu familia — es posible que haya salido o que lo hayan quitado — así que no queda nada por confirmar, y volver a intentar el enlace no lo cambiará. Si todavía quieres que esté en tu familia, tendrá que volver a unirse, y recibirás un nuevo correo electrónico de confirmación.",
    },
    guardianNotManager: {
      title: "Ya no administras esta familia",
      body: "Este enlace se te envió como creador o capitán de esta familia. Ya no tienes ese rol, así que este enlace no se puede completar, y volver a intentarlo no lo cambiará. Si la familia todavía lo quiere, su creador o un capitán puede repetir el paso en RoadTrip Royale y recibirá un nuevo correo electrónico de confirmación.",
    },
  },
  reject: {
    consentTextOutdated:
      "Esta versión de RoadTrip Royale no puede aprobar a un menor. Actualiza la app a la versión más reciente y vuelve a intentarlo.",
    consentScopesInvalid:
      "Esta versión de RoadTrip Royale no puede aprobar a un menor. Actualiza la app a la versión más reciente y vuelve a intentarlo.",
  },
};

/** Canadian French (fr-CA), addressed with "vous", "courriel", in the app's own vocabulary. */
const FR: ConsentNoticeStrings = {
  languageName: "Français",
  nameQuote: { open: "« ", close: " »" },
  fallback: { family: "votre famille", child: "le joueur de votre famille" },
  list: { pairSeparator: " et ", separator: ", ", finalSeparator: " et " },
  scopeListNames: {
    analytics_internal: "Analytique d'utilisation",
    ads_child_directed: "Publicités pour enfants",
    location_family_shared: "Localisation partagée avec la famille",
    cross_family_visibility: "Visible par d'autres familles",
  },
  consentButton: "Je donne mon consentement — activer ce compte",
  request: {
    subject: {
      join: "Confirmez votre consentement pour que {child} rejoigne {family} sur RoadTrip Royale",
      memberFlag: "Confirmez votre consentement pour que {child} reste dans {family} sur RoadTrip Royale",
    },
    title: "Confirmez votre consentement",
    lede: {
      join: "Vous (ou une autre personne qui gère la famille {family}) avez approuvé une demande du joueur {child} pour rejoindre votre famille sur RoadTrip Royale. Comme ce joueur a indiqué être un enfant (moins de 13 ans, ou moins de 14 ans au Québec), la loi exige votre consentement vérifiable avant que son compte devienne actif.",
      memberFlag:
        "Vous (ou une autre personne qui gère la famille {family}) avez indiqué que le membre de la famille {child} sur RoadTrip Royale est un enfant (moins de 13 ans, ou moins de 14 ans au Québec). Son compte est déjà protégé; la loi exige votre consentement vérifiable pour qu'il continue à jouer au sein de votre famille.",
    },
    scopesHeading: "Ce que vous acceptez",
    scopeCore: {
      join: "Jeu en famille : obligatoire pour rejoindre une famille. Nous sauvegardons le surnom de votre enfant, son avatar de style dessin animé et ses objets cosmétiques, son activité de jeu (plaques trouvées, scores, rangs, succès, voyages auxquels il participe et noms qu'il donne aux voyages), le mois et l'année où il aura 13 ans (14 ans au Québec), l'État ou la province de résidence indiqué avec l'âge, un identifiant de compte créé par l'app, les dates et les réglages du compte, ainsi qu'un jeton de notifications si les notifications sont activées, des renseignements de base sur l'appareil et des rapports de plantage. Une partie de ces renseignements nous a déjà été envoyée lorsque votre enfant a entré le code de partage de votre famille (Politique de Confidentialité, section 12.1). Les membres de votre famille peuvent voir le surnom, l'avatar et les scores, et les personnes en voyage avec votre enfant voient ce voyage; pendant que le voyage est en cours, ce sont toujours des membres de la famille. Leurs apps peuvent aussi lire le reste du profil de votre enfant, y compris l'État ou la province de résidence. Les notifications portent sur votre famille, vos voyages et des rappels de jeu, jamais sur des publicités.",
      memberFlag:
        "Jeu en famille : obligatoire pour rester dans la famille. Nous sauvegardons le surnom de ce joueur, son avatar de style dessin animé et ses objets cosmétiques, son activité de jeu (plaques trouvées, scores, rangs, succès, voyages auxquels il participe et noms qu'il donne aux voyages), le mois et l'année où il aura 13 ans (14 ans au Québec), l'État ou la province de résidence indiqué avec l'âge, un identifiant de compte créé par l'app, les dates et les réglages du compte, ainsi qu'un jeton de notifications si les notifications sont activées, des renseignements de base sur l'appareil et des rapports de plantage. Le compte garde aussi ce qu'il contient déjà, comme son activité de jeu antérieure et une adresse courriel avec laquelle le joueur s'est inscrit. Jusqu'à votre confirmation, le joueur reste dans la famille et son activité de jeu continue de nous être envoyée et d'être sauvegardée. Les membres de votre famille peuvent voir le surnom, l'avatar et les scores, et les personnes en voyage avec ce joueur voient ce voyage; pendant que le voyage est en cours, ce sont toujours des membres de la famille. Leurs apps peuvent aussi lire le reste du profil de ce joueur, y compris l'État ou la province de résidence. Les notifications portent sur votre famille, vos voyages et des rappels de jeu, jamais sur des publicités.",
    },
    notCollected:
      "En dehors de ce qui est indiqué ci-dessus, nous ne recueillons pas son vrai nom, ses photos, ses coordonnées ni sa localisation précise, et il n'y a ni clavardage ni messagerie.",
    whoCanSee: {
      label: "Qui peut le voir :",
      body: "seulement les membres de votre groupe familial, que vous contrôlez, ainsi que le créateur et les capitaines d'une famille que votre enfant demande à rejoindre pendant que cette demande est en attente. Les personnes qui ont participé à un voyage avec votre enfant gardent ce voyage terminé. Rien n'est public, et les enfants ne peuvent pas être trouvés ni joints par d'autres utilisateurs.",
    },
    howUsed: {
      label: "Utilisation :",
      body: "pour faire fonctionner le jeu et synchroniser les voyages partagés de votre famille. Ces renseignements ne sont jamais utilisés à des fins publicitaires ni vendus.",
    },
    privacyPolicy: {
      label: "Politique de Confidentialité :",
      body: "la politique complète, avec sa section sur les enfants, se trouve à",
      url: "https://roadtriproyale.com/fr-CA/privacy",
    },
    linkIntro: "Pour donner votre consentement, ouvrez ce lien d'ici {hours} heures :",
    linkExpiry: "Ce lien ne fonctionne qu'une fois et expire dans {hours} heures.",
    refusal: {
      join: "Si vous ne consentez pas, ne faites rien : la demande expire, et notre nettoyage de nuit supprime le compte temporaire créé pour cette demande, habituellement dans la journée qui suit l'expiration du lien (il est conservé tant qu'une autre demande du même joueur est en attente). Un compte que le joueur a encore d'une famille précédente est conservé, et nous gardons un registre indiquant que la demande a été faite, sans aucun nom (voir la Politique de Confidentialité). Vous pouvez retirer votre consentement en tout temps : dans l'app, sous Réglages de la famille, tant que vous êtes le créateur ou un capitaine de la famille, ou en communiquant avec nous. Le retrait arrête l'envoi de son activité de jeu et de son profil à nos serveurs, et vous permet de supprimer ses données.",
      memberFlag:
        "Si vous ne consentez pas, ne faites rien : la demande expire, et lors d'une vérification de nuit après l'expiration du lien (normalement la première), ce joueur est retiré de la famille. D'ici là, son activité de jeu continue de nous être envoyée et d'être sauvegardée. Son compte est ensuite conservé, protégé et en pause, et il est supprimé 36 mois après sa dernière utilisation enregistrée, ou plus tard (voir la Politique de Confidentialité, section 9). Un joueur inscrit peut le supprimer plus tôt dans l'app, et vous pouvez nous demander par courriel de le supprimer. Vous pouvez retirer votre consentement en tout temps : dans l'app, sous Réglages de la famille, tant que vous êtes le créateur ou un capitaine de la famille, ou en communiquant avec nous. Le retrait arrête l'envoi de son activité de jeu et de son profil à nos serveurs, et vous permet de supprimer ses données.",
    },
  },
  scopesUnavailable: {
    prefix: "Pas encore offertes (désactivées pour tous les enfants; rien n'est recueilli) : ",
    suffix:
      ". Si nous offrons un jour l'une de ces options, nous le demanderons d'abord à un parent ou tuteur qui est capitaine de votre famille.",
  },
  interstitial: {
    pageTitle: "Confirmer le consentement parental",
    title: "Encore une étape",
    intro:
      "Vous avez suivi un lien de consentement parental provenant d'un courriel de RoadTrip Royale. Pour confirmer votre consentement et activer le compte du joueur, appuyez sur le bouton ci-dessous.",
    scopesHeading: "En confirmant, vous acceptez ce qui suit :",
    scopeCore:
      "Jeu en famille : le surnom de votre enfant, son avatar de style dessin animé et ses objets cosmétiques, son activité de jeu, le mois et l'année où il aura 13 ans (14 ans au Québec), l'État ou la province de résidence indiqué avec l'âge, un identifiant de compte, les dates et les réglages du compte, des renseignements de base sur l'appareil, des rapports de plantage et un jeton de notifications si les notifications sont activées sont sauvegardés. Les membres de votre famille peuvent voir le surnom, l'avatar et les scores, et les personnes en voyage avec votre enfant voient ce voyage; pendant que le voyage est en cours, ce sont toujours des membres de la famille. Leurs apps peuvent aussi lire le reste du profil de votre enfant, y compris l'État ou la province de résidence. Les notifications portent sur votre famille, vos voyages et des rappels de jeu, jamais sur des publicités. Ceci est obligatoire pour que votre enfant joue dans votre famille.",
    footer:
      "Rien ne se passe tant que vous n'appuyez pas sur le bouton. Si vous ne vous attendiez pas à cette page, vous pouvez simplement la fermer.",
  },
  plus: {
    subject: "Votre consentement pour {child} sur RoadTrip Royale — et comment le retirer",
    title: "Une trace écrite de votre consentement",
    intro:
      "Ceci fait suite au consentement que vous avez récemment confirmé pour le joueur {child} dans la famille {family} sur RoadTrip Royale. La loi des États-Unis (COPPA) exige ce deuxième avis afin que vous ayez une trace écrite de ce consentement et un moyen de changer d'avis.",
    scopesHeading: "Ce que vous avez accepté",
    scopeCore: {
      join: "Jeu en famille (obligatoire pour rejoindre une famille) : nous sauvegardons le surnom de ce joueur, son avatar de style dessin animé et ses objets cosmétiques, son activité de jeu, le mois et l'année où il aura 13 ans (14 ans au Québec), l'État ou la province de résidence indiqué avec l'âge, un identifiant de compte, les dates et les réglages du compte, ainsi qu'un jeton de notifications si les notifications sont activées, des renseignements de base sur l'appareil et des rapports de plantage. Les membres de votre famille peuvent voir le surnom, l'avatar et les scores, et les personnes en voyage avec ce joueur voient ce voyage. Leurs apps peuvent aussi lire le reste du profil de ce joueur, y compris l'État ou la province de résidence. Les notifications portent sur votre famille, vos voyages et des rappels de jeu.",
      memberFlag:
        "Jeu en famille (obligatoire pour rester dans la famille) : nous sauvegardons le surnom de ce joueur, son avatar de style dessin animé et ses objets cosmétiques, son activité de jeu, le mois et l'année où il aura 13 ans (14 ans au Québec), l'État ou la province de résidence indiqué avec l'âge, un identifiant de compte, les dates et les réglages du compte, ainsi qu'un jeton de notifications si les notifications sont activées, des renseignements de base sur l'appareil et des rapports de plantage. Le compte garde aussi ce qu'il contient déjà, comme son activité de jeu antérieure et une adresse courriel avec laquelle le joueur s'est inscrit. Les membres de votre famille peuvent voir le surnom, l'avatar et les scores, et les personnes en voyage avec ce joueur voient ce voyage. Leurs apps peuvent aussi lire le reste du profil de ce joueur, y compris l'État ou la province de résidence. Les notifications portent sur votre famille, vos voyages et des rappels de jeu.",
    },
    scopesUnavailable: {
      prefix: "Rien d'autre n'est activé : ",
      suffix: " ne sont pas disponibles et sont désactivés.",
    },
    withdraw: {
      label: "Pour retirer votre consentement en tout temps :",
      body: "ouvrez RoadTrip Royale et allez dans Réglages de la famille. Cela fonctionne tant que vous êtes le créateur ou un capitaine de la famille; vous pouvez aussi nous écrire à support@roadtriproyale.com. Le retrait arrête l'envoi de l'activité de jeu et du profil du joueur à nos serveurs, et vous permet de supprimer ses données.",
    },
    notYou:
      "Si vous n'avez pas confirmé ce consentement, ouvrez Réglages de la famille et retirez le joueur de votre famille — cela retire le consentement et arrête l'envoi de son activité de jeu et de son profil à nos serveurs.",
  },
  confirmed: {
    title: "Consentement confirmé",
    body: {
      join: "Merci. Le compte du joueur est maintenant actif dans votre famille. Vous avez accepté le Jeu en famille : son surnom, son avatar de style dessin animé et son activité de jeu sont sauvegardés et montrés à votre famille, et les notifications portent sur votre famille, vos voyages et des rappels de jeu. Rien d'autre n'est activé : Analytique d'utilisation, Publicités pour enfants, Localisation partagée avec la famille et Visible par d'autres familles ne sont pas disponibles. Vous pouvez consulter ceci, ou retirer votre consentement, en tout temps : dans Réglages de la famille dans l'app RoadTrip Royale, tant que vous êtes le créateur ou un capitaine de la famille, ou en nous écrivant à support@roadtriproyale.com.",
      memberFlag:
        "Merci. Le compte du joueur reste actif dans votre famille. Vous avez accepté le Jeu en famille : son surnom, son avatar de style dessin animé et son activité de jeu sont sauvegardés et montrés à votre famille, et les notifications portent sur votre famille, vos voyages et des rappels de jeu. Rien d'autre n'est activé : Analytique d'utilisation, Publicités pour enfants, Localisation partagée avec la famille et Visible par d'autres familles ne sont pas disponibles. Vous pouvez consulter ceci, ou retirer votre consentement, en tout temps : dans Réglages de la famille dans l'app RoadTrip Royale, tant que vous êtes le créateur ou un capitaine de la famille, ou en nous écrivant à support@roadtriproyale.com.",
    },
  },
  pages: {
    alreadyConfirmed: {
      title: "Déjà confirmé",
      body: "Ce consentement a déjà été confirmé — il n'y a rien d'autre à faire. Vous pouvez le gérer dans Réglages de la famille dans l'app, tant que vous êtes le créateur ou un capitaine de la famille, ou en nous écrivant à support@roadtriproyale.com.",
    },
    expired: {
      title: "Lien expiré",
      body: "Ce lien de confirmation a expiré et la demande en attente a été fermée. Si vous voulez toujours ajouter ce joueur, approuvez de nouveau sa demande dans l'app et un nouveau courriel sera envoyé.",
    },
    refused: {
      title: "Lien non valide",
      body: "Ce lien n'est pas valide. Si vous vouliez confirmer votre consentement, utilisez le courriel le plus récent, ou approuvez de nouveau la demande dans l'app pour en recevoir un nouveau.",
    },
    error: {
      title: "Une erreur s'est produite",
      body: "Nous n'avons pas pu traiter cette confirmation. Veuillez rouvrir le lien dans un moment.",
    },
  },
  failure: {
    scopeSelectionInvalid: {
      title: "Ce lien ne peut pas aboutir",
      body: "Ce que ce lien vous demandait d'accepter a changé, alors il ne peut pas aboutir, et réessayer ne servira à rien. Ouvrez RoadTrip Royale et approuvez de nouveau la demande; vous recevrez un nouveau courriel.",
    },
    missingAgeOutMarker: {
      title: "Ce lien ne peut pas aboutir",
      body: "Le compte de ce joueur a été configuré avant que l'app commence à enregistrer un renseignement dont cette étape a maintenant besoin, alors ce lien ne peut pas aboutir — réessayer n'y changera rien. La solution : demandez au joueur de supprimer puis de réinstaller RoadTrip Royale, puis d'entrer de nouveau le code de partage de votre famille. Vous recevrez un nouveau courriel de confirmation, et le lien qu'il contient fonctionnera.",
    },
    childGone: {
      title: "Le compte de ce joueur n'existe plus",
      body: "Le joueur à qui ce lien était destiné a supprimé son compte, ou celui-ci a été retiré, alors il n'y a plus rien à confirmer — réessayer le lien n'y changera rien. S'il veut toujours rejoindre votre famille, il peut configurer l'app de nouveau et envoyer une nouvelle demande; vous recevrez alors un nouveau courriel de confirmation.",
    },
    otherFamily: {
      title: "Ce joueur a déjà rejoint une autre famille",
      body: "Depuis l'envoi de ce lien, ce joueur a rejoint une autre famille, alors cette demande ne s'applique plus — réessayer n'y changera rien. Si vous voulez toujours qu'il fasse partie de votre famille, demandez-lui de quitter sa famille actuelle et d'envoyer une nouvelle demande pour rejoindre la vôtre.",
    },
    rowGone: {
      title: "Cette demande n'est plus active",
      body: "La demande initiale pour rejoindre votre famille n'est plus active — elle a peut-être été annulée ou retirée — alors ce lien ne peut pas aboutir, et réessayer n'y changera rien. Si vous voulez toujours ajouter ce joueur, demandez-lui d'envoyer une nouvelle demande et approuvez-la de nouveau; vous recevrez un nouveau courriel de confirmation.",
    },
    memberGone: {
      title: "Ce joueur ne fait plus partie de votre famille",
      body: "Le joueur à qui ce lien était destiné ne fait plus partie de votre famille — il est peut-être parti ou a été retiré — alors il n'y a plus rien à confirmer, et réessayer le lien n'y changera rien. Si vous voulez toujours qu'il fasse partie de votre famille, il devra la rejoindre de nouveau; vous recevrez alors un nouveau courriel de confirmation.",
    },
    guardianNotManager: {
      title: "Vous ne gérez plus cette famille",
      body: "Ce lien vous a été envoyé en tant que créateur ou capitaine de cette famille. Vous n'avez plus ce rôle, alors ce lien ne peut pas aboutir, et réessayer n'y changera rien. Si la famille le souhaite toujours, son créateur ou un capitaine peut refaire l'étape dans RoadTrip Royale et recevra un nouveau courriel de confirmation.",
    },
  },
  reject: {
    consentTextOutdated:
      "Cette version de RoadTrip Royale ne peut pas approuver un enfant. Mettez l'app à jour vers la dernière version et réessayez.",
    consentScopesInvalid:
      "Cette version de RoadTrip Royale ne peut pas approuver un enfant. Mettez l'app à jour vers la dernière version et réessayez.",
  },
};

export const CONSENT_NOTICE_STRINGS: Readonly<Record<ConsentNoticeLanguage, ConsentNoticeStrings>> = {
  en: EN,
  es: ES,
  fr: FR,
};

export function consentNoticeStrings(language: ConsentNoticeLanguage = "en"): ConsentNoticeStrings {
  return CONSENT_NOTICE_STRINGS[language];
}

/** Joins list items with a language's grammar: "A", "A and B", "A, B, and C". */
export function formatConsentNoticeList(
  items: readonly string[],
  grammar: ConsentNoticeListGrammar
): string {
  if (items.length <= 1) return items.join("");
  if (items.length === 2) return `${items[0]}${grammar.pairSeparator}${items[1]}`;
  return `${items.slice(0, -1).join(grammar.separator)}${grammar.finalSeparator}${items[items.length - 1]}`;
}

/**
 * The HttpsError messages both child-consent entry points refuse with
 * (childAccountCore `checkConsentCapture`). Builds without the details.reason mapping
 * show the raw message, so it reads as an instruction to the captain. English on
 * purpose: those older builds also predate noticeLanguage, and current builds show their
 * own localized update_required copy from details.reason instead of this message. The
 * es / fr entries exist so every table carries every key.
 */
export const CONSENT_TEXT_OUTDATED_MESSAGE = EN.reject.consentTextOutdated;
export const CONSENT_SCOPES_INVALID_MESSAGE = EN.reject.consentScopesInvalid;

/** The exact input CONSENT_NOTICE_TEXT_HASH is the SHA-256 hex digest of. */
export function consentNoticeTextHashInput(): string {
  return JSON.stringify(CONSENT_NOTICE_STRINGS);
}
