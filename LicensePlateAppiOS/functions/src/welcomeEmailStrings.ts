/**
 * L59 (pc01): every word of the welcome e-mail, in English, Latin American Spanish
 * (es-419, "tú") and Canadian French (fr-CA, "vous", "courriel").
 *
 * The four "How it works" rows, the tagline, the safety lines and the section heading are
 * the app's own onboarding strings (Localizable.strings: onboarding.intro.*, "Spot license
 * plates, conquer the map, and rule the open road!", "Keep Road Trips Fun — And Safe",
 * "Let a passenger handle the app.", "How It Works") in each language, so the e-mail claims
 * nothing the app does not already say about itself.
 *
 * The languages are the consent notices' (consentNoticeStrings.ts); a welcome e-mail
 * uses the same lenient resolver: exactly "es" or "fr" selects that language, anything
 * else is English.
 *
 * Templates carry a `{name}` placeholder that the builder fills (welcomeEmailCore.ts).
 * Every sentence below appears in both the HTML part and the plain-text part.
 */

import {
  CONSENT_NOTICE_LANGUAGES,
  resolveConsentNoticeLanguage,
  type ConsentNoticeLanguage,
} from "./consentNoticeStrings";

/** The languages a welcome e-mail is written in: the consent notices' three. */
export const WELCOME_EMAIL_LANGUAGES = CONSENT_NOTICE_LANGUAGES;

export type WelcomeEmailLanguage = ConsentNoticeLanguage;

/** Lenient: "es" / "fr" select that language; absent, unknown or malformed is English. */
export function resolveWelcomeEmailLanguage(value: unknown): WelcomeEmailLanguage {
  return resolveConsentNoticeLanguage(value);
}

/** The public app icon shown at the top of the e-mail (published website, 1024 px PNG). */
export const WELCOME_EMAIL_ICON_URL = "https://roadtriproyale.com/images/app-icon.png";

/**
 * The website's copy of the welcome e-mail, one page per language (owner, 2026-12-12: the
 * addresses are final). The same words, never the player's name: no query string, no "#",
 * no tracking parameter, so a link carries no user data.
 */
export const WELCOME_EMAIL_PAGE_URL_EN = "https://roadtriproyale.com/welcome-email";
export const WELCOME_EMAIL_PAGE_URL_ES = "https://roadtriproyale.com/es-419/welcome-email";
export const WELCOME_EMAIL_PAGE_URL_FR = "https://roadtriproyale.com/fr-CA/welcome-email";

/** One language button: its label is the language's own name, the same in every e-mail. */
export interface WelcomeEmailPageLink {
  language: WelcomeEmailLanguage;
  /** `lang` / `hreflang` of the label and the page. */
  htmlLang: string;
  label: string;
  url: string;
}

/** The three language buttons, in this order in every e-mail. */
export const WELCOME_EMAIL_PAGE_LINKS: readonly WelcomeEmailPageLink[] = [
  { language: "en", htmlLang: "en", label: "English", url: WELCOME_EMAIL_PAGE_URL_EN },
  { language: "es", htmlLang: "es-419", label: "Español", url: WELCOME_EMAIL_PAGE_URL_ES },
  { language: "fr", htmlLang: "fr-CA", label: "Français", url: WELCOME_EMAIL_PAGE_URL_FR },
];

/**
 * L73: the address of the "Open the app, start a trip" button, one per e-mail language.
 * A universal link: on a phone with the app it opens the app on the Create Trip screen;
 * anywhere else the website's page there offers a button to roadtrip-royale://start-trip.
 * The same address for every player: no query string, no "#", no user data.
 */
export const WELCOME_EMAIL_START_TRIP_URLS: Readonly<Record<WelcomeEmailLanguage, string>> = {
  en: "https://roadtriproyale.com/start-trip",
  es: "https://roadtriproyale.com/es-419/start-trip",
  fr: "https://roadtriproyale.com/fr-CA/start-trip",
};

/** One "How it works" row: the app's onboarding card title and its line. */
export interface WelcomeEmailFeature {
  /** Decorative only; hidden from screen readers and left out of the text part. */
  emoji: string;
  title: string;
  body: string;
}

export interface WelcomeEmailStrings {
  /** The value of `<html lang>`. */
  htmlLang: string;
  subject: string;
  iconAlt: string;
  /** The word on the license-plate badge under the icon (short, upper case). */
  plateWord: string;
  /** The app's own tagline (onboarding welcome screen). */
  tagline: string;
  greeting: {
    /** Template: {name}. */
    named: string;
    anonymous: string;
  };
  lede: string;
  featuresHeading: string;
  features: readonly WelcomeEmailFeature[];
  /** The text of the start-trip button (WELCOME_EMAIL_START_TRIP_URLS), also its accessible name. */
  callToAction: string;
  safety: { title: string; body: string };
  signOff: string;
  team: string;
  /** The line above the three language buttons (WELCOME_EMAIL_PAGE_LINKS). */
  pageLinksLeadIn: string;
  footer: string;
  /** The published website's home page in this language (no user data in it). */
  websiteUrl: string;
}

const EN: WelcomeEmailStrings = {
  htmlLang: "en",
  subject: "Welcome to RoadTrip Royale!",
  iconAlt: "RoadTrip Royale app icon",
  plateWord: "WELCOME",
  tagline: "Spot license plates, conquer the map, and rule the open road!",
  greeting: { named: "Hi {name}!", anonymous: "Hi there!" },
  lede: "Welcome to RoadTrip Royale. Your account is ready, and the open road is waiting.",
  featuresHeading: "How It Works",
  features: [
    {
      emoji: "\u{1F3A4}",
      title: "Spot plates",
      body: "Find license plates and log them with your voice or tapping.",
    },
    { emoji: "\u{1F5FA}\u{FE0F}", title: "Map & trips", body: "Mark finds from every road trip" },
    {
      emoji: "\u{1F30E}",
      title: "Conquer regions",
      body: "Track progress across US, Canada, and Mexico",
    },
    {
      emoji: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}",
      title: "Friends & family",
      body: "Compete or collaborate with people you travel with",
    },
  ],
  callToAction: "Open the app, start a trip, and hit the road!",
  safety: {
    title: "Keep Road Trips Fun — And Safe",
    body: "Let a passenger handle the app.",
  },
  signOff: "See you on the road!",
  team: "— The RoadTrip Royale team",
  pageLinksLeadIn: "Read this welcome on our website:",
  footer: "You are receiving this email because you created a RoadTrip Royale account.",
  websiteUrl: "https://roadtriproyale.com",
};

const ES: WelcomeEmailStrings = {
  htmlLang: "es-419",
  subject: "¡Te damos la bienvenida a RoadTrip Royale!",
  iconAlt: "Ícono de la app RoadTrip Royale",
  plateWord: "BIENVENIDA",
  tagline: "¡Encuentra placas, conquista el mapa y domina la carretera!",
  greeting: { named: "¡Hola, {name}!", anonymous: "¡Hola!" },
  lede: "Te damos la bienvenida a RoadTrip Royale. Tu cuenta está lista y la carretera te espera.",
  featuresHeading: "Cómo Funciona",
  features: [
    {
      emoji: "\u{1F3A4}",
      title: "Encuentra placas",
      body: "Encuentra placas y regístralas con tu voz o tocando.",
    },
    {
      emoji: "\u{1F5FA}\u{FE0F}",
      title: "Mapa y viajes",
      body: "Marca hallazgos de cada viaje por carretera",
    },
    {
      emoji: "\u{1F30E}",
      title: "Conquista regiones",
      body: "Rastrea el progreso en EE. UU., Canadá y México",
    },
    {
      emoji: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}",
      title: "Amigos y familia",
      body: "Compite o colabora con quienes viajan contigo",
    },
  ],
  callToAction: "Abre la app, inicia un viaje y ¡a la carretera!",
  safety: {
    title: "Mantén los viajes divertidos — y seguros",
    body: "Deja que un pasajero maneje la app.",
  },
  signOff: "¡Nos vemos en la carretera!",
  team: "— El equipo de RoadTrip Royale",
  pageLinksLeadIn: "Lee esta bienvenida en nuestro sitio web:",
  footer: "Recibes este correo porque creaste una cuenta de RoadTrip Royale.",
  websiteUrl: "https://roadtriproyale.com/es-419",
};

const FR: WelcomeEmailStrings = {
  htmlLang: "fr-CA",
  subject: "Bienvenue dans RoadTrip Royale !",
  iconAlt: "Icône de l'app RoadTrip Royale",
  plateWord: "BIENVENUE",
  tagline: "Repérez les plaques, conquérez la carte et dominez la route !",
  // A no-break space before "!" keeps it on the name's line.
  greeting: { named: "Bonjour {name}\u00A0!", anonymous: "Bonjour\u00A0!" },
  lede: "Bienvenue dans RoadTrip Royale. Votre compte est prêt et la route vous attend.",
  featuresHeading: "Comment ça Marche",
  features: [
    {
      emoji: "\u{1F3A4}",
      title: "Repérez les plaques",
      body: "Trouvez des plaques et enregistrez-les avec votre voix ou en touchant.",
    },
    {
      emoji: "\u{1F5FA}\u{FE0F}",
      title: "Carte et voyages",
      body: "Marquez les trouvailles de chaque road trip",
    },
    {
      emoji: "\u{1F30E}",
      title: "Conquérir les régions",
      body: "Suivez la progression aux États-Unis, au Canada et au Mexique",
    },
    {
      emoji: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}",
      title: "Amis et famille",
      body: "Compétition ou collaboration avec vos compagnons de route",
    },
  ],
  callToAction: "Ouvrez l'app, démarrez un voyage et prenez la route !",
  safety: {
    title: "Gardez les road trips amusants — et sécuritaires",
    body: "Laissez un passager utiliser l'app.",
  },
  signOff: "On se voit sur la route !",
  team: "— L'équipe RoadTrip Royale",
  pageLinksLeadIn: "Lisez ce message de bienvenue sur notre site Web :",
  footer: "Vous recevez ce courriel parce que vous avez créé un compte RoadTrip Royale.",
  websiteUrl: "https://roadtriproyale.com/fr-CA",
};

export const WELCOME_EMAIL_STRINGS: Readonly<Record<WelcomeEmailLanguage, WelcomeEmailStrings>> = {
  en: EN,
  es: ES,
  fr: FR,
};

export function welcomeEmailStrings(language: WelcomeEmailLanguage = "en"): WelcomeEmailStrings {
  return WELCOME_EMAIL_STRINGS[language];
}
