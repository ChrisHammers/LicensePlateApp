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
 * without a version bump.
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
      join: "You (or another manager of the {family} family) approved a request from the player {child} to join your family in RoadTrip Royale. Because this player indicated they are under 13, U.S. law (COPPA) requires your verifiable consent before their account becomes active.",
      memberFlag:
        "You (or another manager of the {family} family) marked the family member {child} in RoadTrip Royale as under 13. Their account is already protected; U.S. law (COPPA) requires your verifiable consent for them to continue playing as part of your family.",
    },
    scopesHeading: "What you are agreeing to",
    scopeCore: {
      join: "Family play: required to join a family. We save your child's nickname, cartoon avatar, game activity (plates found, scores, ranks, achievements, and the trips they join), the month and year they turn 13, and an account ID the app creates, plus a notification token if notifications are on, basic device details, and crash reports. Members of your family see the nickname, avatar, and scores, and people on a trip with your child (always family) see that trip. Notifications are about your family, your trips, and play reminders, never ads.",
      memberFlag:
        "Family play: required to stay in the family. We save this player's nickname, cartoon avatar, game activity (plates found, scores, ranks, achievements, and the trips they join), the month and year they turn 13, and an account ID the app creates, plus a notification token if notifications are on, basic device details, and crash reports. Members of your family see the nickname, avatar, and scores, and people on a trip with them (always family) see that trip. Notifications are about your family, your trips, and play reminders, never ads.",
    },
    notCollected:
      "We do not collect their real name, photos, contact information, or precise location, and there is no chat or messaging.",
    whoCanSee: {
      label: "Who can see it:",
      body: "only members of your family group, which you control, and the creator and captains of a family your child asks to join while that request is waiting. Nothing is public, and children cannot be found or contacted by other users.",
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
      join: "If you do not consent, do nothing: the request expires and the player's pending account information is deleted. You can withdraw consent at any time from Family settings in the app, which stops collection and lets you delete their data.",
      memberFlag:
        "If you do not consent, do nothing: the request expires and this player is removed from the family. Their account is kept, protected and paused, and they can rejoin later with your consent. You can withdraw consent at any time from Family settings in the app, which stops collection and lets you delete their data.",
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
      "Family play: your child's nickname, cartoon avatar, game activity, the month and year they turn 13, an account ID, basic device details, crash reports, and a notification token if notifications are on are saved and shared with your family. Notifications are about your family, your trips, and play reminders, never ads. This is required for your child to play in your family.",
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
      join: "Family play (required to join a family): we save this player's nickname, cartoon avatar, game activity, the month and year they turn 13, and an account ID, plus a notification token if notifications are on, basic device details, and crash reports. Members of your family see the nickname, avatar, and scores, and people on a trip with them see that trip. Notifications are about your family, your trips, and play reminders.",
      memberFlag:
        "Family play (required to stay in the family): we save this player's nickname, cartoon avatar, game activity, the month and year they turn 13, and an account ID, plus a notification token if notifications are on, basic device details, and crash reports. Members of your family see the nickname, avatar, and scores, and people on a trip with them see that trip. Notifications are about your family, your trips, and play reminders.",
    },
    scopesUnavailable: {
      prefix: "Nothing else is turned on: ",
      suffix: " are not available and are off.",
    },
    withdraw: {
      label: "To withdraw consent at any time:",
      body: "open RoadTrip Royale and go to Family settings. Withdrawing stops collection and lets you delete the player's data.",
    },
    notYou:
      "If you did not confirm this consent, open Family settings and remove the player from your family — that withdraws the consent and stops collection immediately.",
  },
  confirmed: {
    title: "Consent confirmed",
    body: {
      join: "Thank you. The player's account is now active in your family. You agreed to Family play: their nickname, cartoon avatar, and game activity are saved and shown to your family, and notifications are about your family, your trips, and play reminders. Nothing else is turned on: usage analytics, ads made for kids, location shared with family, and being seen by other families are not available. You can review this, or withdraw consent, at any time from Family settings in the RoadTrip Royale app.",
      memberFlag:
        "Thank you. Their account stays active in your family. You agreed to Family play: their nickname, cartoon avatar, and game activity are saved and shown to your family, and notifications are about your family, your trips, and play reminders. Nothing else is turned on: usage analytics, ads made for kids, location shared with family, and being seen by other families are not available. You can review this, or withdraw consent, at any time from Family settings in the RoadTrip Royale app.",
    },
  },
  pages: {
    alreadyConfirmed: {
      title: "Already confirmed",
      body: "This consent was already confirmed — nothing more to do. You can manage it from Family settings in the app.",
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
      join: "Tú (u otra persona que administra la familia {family}) aprobaste una solicitud del jugador {child} para unirse a tu familia en RoadTrip Royale. Como este jugador indicó que tiene menos de 13 años, la ley de EE. UU. (COPPA) exige tu consentimiento verificable antes de que su cuenta se active.",
      memberFlag:
        "Tú (u otra persona que administra la familia {family}) marcaste al miembro de la familia {child} en RoadTrip Royale como menor de 13 años. Su cuenta ya está protegida; la ley de EE. UU. (COPPA) exige tu consentimiento verificable para que siga jugando como parte de tu familia.",
    },
    scopesHeading: "Lo que estás aceptando",
    scopeCore: {
      join: "Juego en familia: obligatorio para unirse a una familia. Guardamos el apodo de tu hijo, su avatar de caricatura, su actividad de juego (placas encontradas, puntajes, rangos, logros y los viajes a los que se une), el mes y el año en que cumple 13 años y un ID de cuenta que crea la app, además de un token de notificaciones si las notificaciones están activadas, datos básicos del dispositivo e informes de fallos. Los miembros de tu familia ven el apodo, el avatar y los puntajes, y las personas que están en un viaje con tu hijo (siempre de la familia) ven ese viaje. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego, nunca anuncios.",
      memberFlag:
        "Juego en familia: obligatorio para seguir en la familia. Guardamos el apodo de este jugador, su avatar de caricatura, su actividad de juego (placas encontradas, puntajes, rangos, logros y los viajes a los que se une), el mes y el año en que cumple 13 años y un ID de cuenta que crea la app, además de un token de notificaciones si las notificaciones están activadas, datos básicos del dispositivo e informes de fallos. Los miembros de tu familia ven el apodo, el avatar y los puntajes, y las personas que están en un viaje con este jugador (siempre de la familia) ven ese viaje. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego, nunca anuncios.",
    },
    notCollected:
      "No recopilamos el nombre real, las fotos, la información de contacto ni la ubicación precisa del menor, y no hay chat ni mensajería.",
    whoCanSee: {
      label: "Quién puede verlo:",
      body: "solo los miembros de tu grupo familiar, que tú controlas, y el creador y los capitanes de una familia a la que tu hijo pida unirse, mientras esa solicitud esté pendiente. Nada es público, y otros usuarios no pueden encontrar ni contactar a los menores.",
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
      join: "Si no das tu consentimiento, no hagas nada: la solicitud vence y se elimina la información pendiente de la cuenta del jugador. Puedes retirar tu consentimiento en cualquier momento desde Configuración de la familia en la app, lo que detiene la recopilación y te permite eliminar sus datos.",
      memberFlag:
        "Si no das tu consentimiento, no hagas nada: la solicitud vence y este jugador sale de la familia. Su cuenta se conserva, protegida y en pausa, y puede volver a unirse más adelante con tu consentimiento. Puedes retirar tu consentimiento en cualquier momento desde Configuración de la familia en la app, lo que detiene la recopilación y te permite eliminar sus datos.",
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
      "Juego en familia: el apodo de tu hijo, su avatar de caricatura, su actividad de juego, el mes y el año en que cumple 13 años, un ID de cuenta, datos básicos del dispositivo, informes de fallos y un token de notificaciones si las notificaciones están activadas se guardan y se comparten con tu familia. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego, nunca anuncios. Esto es obligatorio para que tu hijo juegue en tu familia.",
    footer: "No sucede nada hasta que presiones el botón. Si no esperabas esta página, puedes simplemente cerrarla.",
  },
  plus: {
    subject: "Tu consentimiento para {child} en RoadTrip Royale — y cómo retirarlo",
    title: "Un registro de tu consentimiento",
    intro:
      "Este es un seguimiento del consentimiento que confirmaste recientemente para el jugador {child} en la familia {family} en RoadTrip Royale. La ley de EE. UU. (COPPA) exige este segundo aviso para que tengas un registro de ese consentimiento y una forma de cambiar de opinión.",
    scopesHeading: "Lo que aceptaste",
    scopeCore: {
      join: "Juego en familia (obligatorio para unirse a una familia): guardamos el apodo de este jugador, su avatar de caricatura, su actividad de juego, el mes y el año en que cumple 13 años y un ID de cuenta, además de un token de notificaciones si las notificaciones están activadas, datos básicos del dispositivo e informes de fallos. Los miembros de tu familia ven el apodo, el avatar y los puntajes, y las personas que están en un viaje con este jugador ven ese viaje. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego.",
      memberFlag:
        "Juego en familia (obligatorio para seguir en la familia): guardamos el apodo de este jugador, su avatar de caricatura, su actividad de juego, el mes y el año en que cumple 13 años y un ID de cuenta, además de un token de notificaciones si las notificaciones están activadas, datos básicos del dispositivo e informes de fallos. Los miembros de tu familia ven el apodo, el avatar y los puntajes, y las personas que están en un viaje con este jugador ven ese viaje. Las notificaciones son sobre tu familia, tus viajes y recordatorios de juego.",
    },
    scopesUnavailable: {
      prefix: "No se activa nada más: ",
      suffix: " no están disponibles y están desactivados.",
    },
    withdraw: {
      label: "Para retirar tu consentimiento en cualquier momento:",
      body: "abre RoadTrip Royale y ve a Configuración de la familia. Al retirarlo, se detiene la recopilación y puedes eliminar los datos del jugador.",
    },
    notYou:
      "Si no confirmaste este consentimiento, abre Configuración de la familia y quita al jugador de tu familia — eso retira el consentimiento y detiene la recopilación de inmediato.",
  },
  confirmed: {
    title: "Consentimiento confirmado",
    body: {
      join: "Gracias. La cuenta del jugador ya está activa en tu familia. Aceptaste el Juego en familia: su apodo, su avatar de caricatura y su actividad de juego se guardan y se muestran a tu familia, y las notificaciones son sobre tu familia, tus viajes y recordatorios de juego. No se activa nada más: Analítica de uso, Anuncios para niños, Ubicación compartida con la familia y Visible para otras familias no están disponibles. Puedes revisar esto, o retirar tu consentimiento, en cualquier momento desde Configuración de la familia en la app RoadTrip Royale.",
      memberFlag:
        "Gracias. La cuenta del jugador sigue activa en tu familia. Aceptaste el Juego en familia: su apodo, su avatar de caricatura y su actividad de juego se guardan y se muestran a tu familia, y las notificaciones son sobre tu familia, tus viajes y recordatorios de juego. No se activa nada más: Analítica de uso, Anuncios para niños, Ubicación compartida con la familia y Visible para otras familias no están disponibles. Puedes revisar esto, o retirar tu consentimiento, en cualquier momento desde Configuración de la familia en la app RoadTrip Royale.",
    },
  },
  pages: {
    alreadyConfirmed: {
      title: "Ya confirmado",
      body: "Este consentimiento ya se confirmó — no hay nada más que hacer. Puedes administrarlo desde Configuración de la familia en la app.",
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
      join: "Vous (ou une autre personne qui gère la famille {family}) avez approuvé une demande du joueur {child} pour rejoindre votre famille sur RoadTrip Royale. Comme ce joueur a indiqué avoir moins de 13 ans, la loi des États-Unis (COPPA) exige votre consentement vérifiable avant que son compte devienne actif.",
      memberFlag:
        "Vous (ou une autre personne qui gère la famille {family}) avez indiqué que le membre de la famille {child} sur RoadTrip Royale a moins de 13 ans. Son compte est déjà protégé; la loi des États-Unis (COPPA) exige votre consentement vérifiable pour qu'il continue à jouer au sein de votre famille.",
    },
    scopesHeading: "Ce que vous acceptez",
    scopeCore: {
      join: "Jeu en famille : obligatoire pour rejoindre une famille. Nous sauvegardons le surnom de votre enfant, son avatar de style dessin animé, son activité de jeu (plaques trouvées, scores, rangs, succès et voyages auxquels il participe), le mois et l'année où il aura 13 ans et un identifiant de compte créé par l'app, ainsi qu'un jeton de notifications si les notifications sont activées, des renseignements de base sur l'appareil et des rapports de plantage. Les membres de votre famille voient le surnom, l'avatar et les scores, et les personnes en voyage avec votre enfant (toujours de la famille) voient ce voyage. Les notifications portent sur votre famille, vos voyages et des rappels de jeu, jamais sur des publicités.",
      memberFlag:
        "Jeu en famille : obligatoire pour rester dans la famille. Nous sauvegardons le surnom de ce joueur, son avatar de style dessin animé, son activité de jeu (plaques trouvées, scores, rangs, succès et voyages auxquels il participe), le mois et l'année où il aura 13 ans et un identifiant de compte créé par l'app, ainsi qu'un jeton de notifications si les notifications sont activées, des renseignements de base sur l'appareil et des rapports de plantage. Les membres de votre famille voient le surnom, l'avatar et les scores, et les personnes en voyage avec ce joueur (toujours de la famille) voient ce voyage. Les notifications portent sur votre famille, vos voyages et des rappels de jeu, jamais sur des publicités.",
    },
    notCollected:
      "Nous ne recueillons pas son vrai nom, ses photos, ses coordonnées ni sa localisation précise, et il n'y a ni clavardage ni messagerie.",
    whoCanSee: {
      label: "Qui peut le voir :",
      body: "seulement les membres de votre groupe familial, que vous contrôlez, ainsi que le créateur et les capitaines d'une famille que votre enfant demande à rejoindre pendant que cette demande est en attente. Rien n'est public, et les enfants ne peuvent pas être trouvés ni joints par d'autres utilisateurs.",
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
      join: "Si vous ne consentez pas, ne faites rien : la demande expire et les renseignements du compte en attente du joueur sont supprimés. Vous pouvez retirer votre consentement en tout temps dans Réglages de la famille dans l'app, ce qui arrête la collecte et vous permet de supprimer ses données.",
      memberFlag:
        "Si vous ne consentez pas, ne faites rien : la demande expire et ce joueur est retiré de la famille. Son compte est conservé, protégé et en pause, et il pourra rejoindre la famille plus tard avec votre consentement. Vous pouvez retirer votre consentement en tout temps dans Réglages de la famille dans l'app, ce qui arrête la collecte et vous permet de supprimer ses données.",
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
      "Jeu en famille : le surnom de votre enfant, son avatar de style dessin animé, son activité de jeu, le mois et l'année où il aura 13 ans, un identifiant de compte, des renseignements de base sur l'appareil, des rapports de plantage et un jeton de notifications si les notifications sont activées sont sauvegardés et partagés avec votre famille. Les notifications portent sur votre famille, vos voyages et des rappels de jeu, jamais sur des publicités. Ceci est obligatoire pour que votre enfant joue dans votre famille.",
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
      join: "Jeu en famille (obligatoire pour rejoindre une famille) : nous sauvegardons le surnom de ce joueur, son avatar de style dessin animé, son activité de jeu, le mois et l'année où il aura 13 ans et un identifiant de compte, ainsi qu'un jeton de notifications si les notifications sont activées, des renseignements de base sur l'appareil et des rapports de plantage. Les membres de votre famille voient le surnom, l'avatar et les scores, et les personnes en voyage avec ce joueur voient ce voyage. Les notifications portent sur votre famille, vos voyages et des rappels de jeu.",
      memberFlag:
        "Jeu en famille (obligatoire pour rester dans la famille) : nous sauvegardons le surnom de ce joueur, son avatar de style dessin animé, son activité de jeu, le mois et l'année où il aura 13 ans et un identifiant de compte, ainsi qu'un jeton de notifications si les notifications sont activées, des renseignements de base sur l'appareil et des rapports de plantage. Les membres de votre famille voient le surnom, l'avatar et les scores, et les personnes en voyage avec ce joueur voient ce voyage. Les notifications portent sur votre famille, vos voyages et des rappels de jeu.",
    },
    scopesUnavailable: {
      prefix: "Rien d'autre n'est activé : ",
      suffix: " ne sont pas disponibles et sont désactivés.",
    },
    withdraw: {
      label: "Pour retirer votre consentement en tout temps :",
      body: "ouvrez RoadTrip Royale et allez dans Réglages de la famille. Le retrait arrête la collecte et vous permet de supprimer les données du joueur.",
    },
    notYou:
      "Si vous n'avez pas confirmé ce consentement, ouvrez Réglages de la famille et retirez le joueur de votre famille — cela retire le consentement et arrête la collecte immédiatement.",
  },
  confirmed: {
    title: "Consentement confirmé",
    body: {
      join: "Merci. Le compte du joueur est maintenant actif dans votre famille. Vous avez accepté le Jeu en famille : son surnom, son avatar de style dessin animé et son activité de jeu sont sauvegardés et montrés à votre famille, et les notifications portent sur votre famille, vos voyages et des rappels de jeu. Rien d'autre n'est activé : Analytique d'utilisation, Publicités pour enfants, Localisation partagée avec la famille et Visible par d'autres familles ne sont pas disponibles. Vous pouvez consulter ceci, ou retirer votre consentement, en tout temps dans Réglages de la famille dans l'app RoadTrip Royale.",
      memberFlag:
        "Merci. Le compte du joueur reste actif dans votre famille. Vous avez accepté le Jeu en famille : son surnom, son avatar de style dessin animé et son activité de jeu sont sauvegardés et montrés à votre famille, et les notifications portent sur votre famille, vos voyages et des rappels de jeu. Rien d'autre n'est activé : Analytique d'utilisation, Publicités pour enfants, Localisation partagée avec la famille et Visible par d'autres familles ne sont pas disponibles. Vous pouvez consulter ceci, ou retirer votre consentement, en tout temps dans Réglages de la famille dans l'app RoadTrip Royale.",
    },
  },
  pages: {
    alreadyConfirmed: {
      title: "Déjà confirmé",
      body: "Ce consentement a déjà été confirmé — il n'y a rien d'autre à faire. Vous pouvez le gérer dans Réglages de la famille dans l'app.",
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
