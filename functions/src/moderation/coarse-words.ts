/**
 * The app's word filter for shared recipes, run by the server for a recipe
 * that anyone with a link can read (BUT-681).
 *
 * The lists and the folding are the app's, `content_filter_words.dart` and
 * `ContentFilterService`, and `coarse-words.test.ts` reads those files and
 * fails when they differ: change the app's list first, then this one. Only the
 * coarse words are here, as in the app's `ensureCleanForSharing`.
 */

/** Words the app lets through on a shared recipe ("till slut", "fan oven"). */
export const MILD_WORDS: readonly string[] = [
  "fan", "javla", "javlar", "javel", "helvete", "satans", "forbannad", "blansen", "skit",
  "karring", "shit", "bastard", "wanker", "slut", "bitch",
];

/** The app's `swedishProfanity`. */
export const SWEDISH_WORDS: readonly string[] = [
  "fan", "javla", "javlar", "helvete", "skit", "fitta", "kuk", "hora", "bog", "knulla", "satans",
  "forbannad", "horunge", "cp", "mongo", "blansen", "svartskalle", "subba", "rovhal",
  "idiotjavel", "aphjarna", "dumskalle", "fittstim", "hynda", "fanskap", "javel", "mongoloid",
  "karring",
];

/** The app's `englishProfanity`. */
export const ENGLISH_WORDS: readonly string[] = [
  "fuck", "fucking", "shit", "bitch", "asshole", "bastard", "dick", "pussy", "cunt", "nigger",
  "faggot", "retard", "whore", "slut", "motherfucker", "cocksucker", "twat", "wanker", "kike",
  "spic", "chink", "gook", "paki", "tranny", "dyke", "pedo", "pedophile", "rapist",
];

/** The app's `_diacriticMap`. */
export const DIACRITICS: Readonly<Record<string, string>> = {
  "ä": "a", "å": "a", "á": "a", "à": "a", "â": "a", "ö": "o", "ó": "o", "ò": "o", "ô": "o", "é": "e",
  "è": "e", "ê": "e", "ü": "u", "ú": "u", "ù": "u", "í": "i", "ì": "i", "ñ": "n", "ç": "c",
};

/** The app's `_leetMap`. */
export const LEET: Readonly<Record<string, string>> = {
  "4": "a", "3": "e", "1": "i", "0": "o", "5": "s", "7": "t",
};

function fold(text: string): string {
  let out = "";
  for (const c of text.toLowerCase()) out += DIACRITICS[c] ?? LEET[c] ?? c;
  return out;
}

/** Each letter may repeat ("fuuuck"); the word must stand alone. */
const COARSE = new RegExp(
  `\\b(?:${[...SWEDISH_WORDS, ...ENGLISH_WORDS]
    .filter((w) => !MILD_WORDS.includes(w))
    .map((w) => [...w].map((c) => `${c}+`).join(""))
    .join("|")})\\b`,
);

/** Whether [text] holds a word the app refuses on a shared recipe. */
export function hasCoarseWord(text: string): boolean {
  return COARSE.test(fold(text));
}
