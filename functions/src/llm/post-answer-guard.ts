/**
 * Holds the model's answer for a text under a video or a post to what the text
 * says (BUT-2609). The prompt forbids invented steps, and the model wrote them
 * anyway when a text listed the ingredients only.
 */

import type { ExtractedRecipe } from "./gemini-client";

const WORD = /\p{L}+/gu;

function wordsOf(text: string): string[] {
  return text.toLowerCase().match(WORD) ?? [];
}

const SWEDISH_WORDS = new Set([
  "och", "med", "till", "ett", "av", "som", "är", "för", "det", "tills", "vid",
  "på", "i", "gör", "så", "msk", "tsk", "krm", "efter", "eller", "ca", "den",
]);
const ENGLISH_WORDS = new Set([
  "and", "the", "with", "to", "of", "for", "until", "a", "your", "it", "cup",
  "cups", "tbsp", "tsp", "oz", "lb", "lbs", "or", "on", "this",
]);

// German, Danish, Norwegian and Finnish share letters and small words with
// Swedish.
const OTHER_WORDS = new Set([
  "und", "mit", "die", "der", "das", "ein", "eine", "dann", "og", "til", "ikke", "af",
  "ja", "tai", "rkl", "tl", "kunnes", "sekä",
]);
const ONLY_SWEDISH_WORDS = new Set(["och", "att", "är", "till", "för", "ett"]);

type Language = "sv" | "en" | undefined;

function languageOf(words: string[]): Language {
  const sv = words.filter((w) => SWEDISH_WORDS.has(w) || /[åäö]/.test(w)).length;
  const en = words.filter((w) => ENGLISH_WORDS.has(w)).length;
  const other = words.filter((w) => OTHER_WORDS.has(w)).length;
  const onlySv = words.filter((w) => ONLY_SWEDISH_WORDS.has(w)).length;
  if (sv === en || (other > onlySv && other > en)) return undefined;
  return sv > en ? "sv" : "en";
}

const STOP_WORDS = new Set([
  ...SWEDISH_WORDS, ...ENGLISH_WORDS,
  "dem", "de", "en", "allt", "sedan", "har", "att", "din", "samt", "ner", "ned",
  "upp", "sen", "när", "om", "in", "an", "them", "then", "all", "be", "into",
  "låt", "låta", "let", "min", "minut", "minuter", "minute", "minutes", "tim",
  "timme", "timmar", "hour", "hours",
]);

const COOKING_VERBS = new Set([
  "add", "bake", "beat", "blend", "boil", "bring", "brown", "chop", "combine",
  "cook", "cover", "drain", "fold", "fry", "grill", "heat", "knead", "marinate",
  "melt", "mix", "place", "pour", "preheat", "put", "reduce", "roast", "saute",
  "sauté", "sear", "season", "simmer", "slice", "spread", "sprinkle", "stir",
  "toss", "whisk",
  "baka", "blanda", "bryn", "fräs", "grilla", "grädda", "hacka", "häll", "koka",
  "knåda", "lägg", "mixa", "rör", "sjud", "skär", "stek", "strö", "tillsätt",
  "vispa", "värm", "vänd",
]);

/** "Koka" in the text covers "kokas", and "blandning" does not cover "bland". */
function sameWord(a: string, b: string): boolean {
  if (a === b) return true;
  const [short, long] = a.length <= b.length ? [a, b] : [b, a];
  if (short.length < 3 || long.length - short.length > 3) return false;
  const stem = short.length > 4 ? short.slice(0, -1) : short;
  return long.startsWith(stem);
}

/**
 * The steps whose words the text says. A food does not count as evidence: an
 * invented step names the ingredients too.
 */
function stepsInText(recipe: ExtractedRecipe, text: string): string[] {
  const foods = new Set(
    recipe.ingredients.flatMap((i) =>
      wordsOf(`${i.name} ${i.preparation ?? ""} ${i.section ?? ""}`)
    )
  );
  const names = new Set(recipe.ingredients.flatMap((i) => wordsOf(i.name)));
  const isFood = (word: string): boolean =>
    [...names].some((n) => sameWord(n, word));
  const textWords = wordsOf(text);
  const said = new Set(textWords.filter((w) => !foods.has(w)));

  const textLanguage = languageOf(textWords);
  // The app asks for its user's language, so the steps of a foreign text come
  // back translated and share no words with it. Then the question is only
  // whether the text can hold steps at all.
  if (textLanguage === undefined) {
    return textWords.filter((w) => !foods.has(w)).length >= MIN_PROSE_WORDS
      ? recipe.instructions
      : [];
  }
  const stepLanguage = languageOf(recipe.instructions.flatMap(wordsOf));
  if (stepLanguage !== undefined && textLanguage !== stepLanguage) {
    return [...said].some((w) => COOKING_VERBS.has(w)) ? recipe.instructions : [];
  }

  return recipe.instructions.filter((step) => {
    const own = wordsOf(step).filter(
      (w) => w.length >= 3 && !STOP_WORDS.has(w) && !isFood(w)
    );
    const found = own.filter((w) => [...said].some((s) => sameWord(s, w)));
    return own.length > 0 && found.length * 2 >= own.length;
  });
}

const MIN_PROSE_WORDS = 12;

const NUMBER = "((?<!\\d)\\d{1,4}(?:[.,]\\d{1,2})?(?:\\s?[-–]\\s?\\d{1,4}(?:[.,]\\d{1,2})?)?)";

// "Tid: 25 min", "klart på 20 minuter", "Ready in 30 min", "⏱️ 1,5 h". A time
// inside a step ("koka 15 min") is the step's, not the recipe's.
const RECIPE_TIME = new RegExp(
  "(?:(?<!\\p{L})(?:\\p{L}*tid|tar|klar\\p{L}*\\s+på|redo\\s+på|färdig\\p{L}*\\s+på|" +
    "middag\\s+på|på\\s+(?:bara|under)|förberedelse\\p{L}*|tillagning|" +
    "(?:prep|cook|total)(?:ing)?(?:\\s+time)?|time|ready\\s+in|(?:in|under)\\s+(?:just|only)|takes)" +
    "|[⏱⏰⏲⌛⏳🕐-🕧])" +
    `[^\\p{L}\\d]{0,20}(?:(?:ca|cirka|bara|under|about|only|just)\\.?\\s*)?${NUMBER}\\s*` +
    "(?:(min)|(?:h(?!\\p{L})|tim|hour|hr)\\p{L}{0,3}\\.?(?:\\s?(?:och\\s|and\\s)?(\\d{1,2})\\s?min)?)",
  "giu"
);

function numbersIn(text: string): number[] {
  return (text.match(/\d+(?:[.,]\d+)?/g) ?? []).map((n) => Number(n.replace(",", ".")));
}

function statedMinutes(text: string): Set<number> {
  const stated = new Set<number>();
  for (const [, amount, min, minutesAfter] of text.matchAll(RECIPE_TIME)) {
    const ends = numbersIn(amount).map((n) =>
      min ? n : n * 60 + Number(minutesAfter ?? 0)
    );
    for (const n of ends) stated.add(Math.round(n));
    if (ends.length === 2) stated.add(Math.round((ends[0] + ends[1]) / 2));
  }
  return stated;
}

const NUMBER_WORDS = [
  ["en", "one"], ["två", "two"], ["tre", "three"], ["fyra", "four"],
  ["fem", "five"], ["sex", "six"], ["sju", "seven"], ["åtta", "eight"],
];
const COUNT = `(?:${NUMBER}|(${NUMBER_WORDS.flat().join("|")}))`;

const PORTIONS_AFTER = new RegExp(
  `(?<!\\p{L})${COUNT}\\s*(?:\\p{L}+\\s+)?(?:port\\p{L}*|pers(?:on\\p{L}*)?|bitar|serv\\p{L}*|people)(?!\\p{L})`,
  "giu"
);
const PORTIONS_BEFORE = new RegExp(
  "(?<!\\p{L})(?:port\\p{L}*|serv(?:es|ings?)|makes|yields?|räcker\\s+till|antal)" +
    `\\s*:?\\s*(?:(?:ca|cirka|about)\\.?\\s*)?${COUNT}`,
  "giu"
);

function statedPortions(text: string): Set<number> {
  const stated = new Set<number>();
  for (const pattern of [PORTIONS_AFTER, PORTIONS_BEFORE]) {
    for (const [, digits, word] of text.matchAll(pattern)) {
      if (word) {
        const at = NUMBER_WORDS.findIndex((w) => w.includes(word.toLowerCase()));
        stated.add(at + 1);
        continue;
      }
      const ends = numbersIn(digits);
      for (const n of ends) stated.add(n);
      if (ends.length === 2) stated.add(Math.round((ends[0] + ends[1]) / 2));
    }
  }
  return stated;
}

function onlyIfStated(value: number | null, stated: Set<number>): number | null {
  return value !== null && stated.has(value) ? value : null;
}

const NOT_FOODS = new Set([
  "dl", "cl", "ml", "gram", "burk", "burkar", "paket", "förp", "påse", "kruka",
  "klyfta", "klyftor", "nypa", "knippe", "färsk", "färska", "riven", "rivna",
  "hackad", "hackade", "gul", "gula", "röd", "röda", "stor", "stora", "liten",
  "små", "torkad", "torkade", "fresh", "dried", "large", "small", "chopped",
  "grated", "red", "yellow", "white", "can", "pack",
]);

/** "Vitlök" in "vitlöksklyftor", and "tomarpuré" for "tomatpuré". */
function namesSameFood(a: string, b: string): boolean {
  if (sameWord(a, b)) return true;
  const [short, long] = a.length <= b.length ? [a, b] : [b, a];
  return short.length >= 4 && (long.startsWith(short) || long.endsWith(short));
}

const SEPARATOR = /[,\n\t•·|/]|\s[-–]\s|\s{2,}/g;
const TAG_WITHOUT_AMOUNT = /(?<![\d½¼¾⅓⅔⅛]\s?\p{L}{0,8}\s?)#[\p{L}\p{N}_]+/gu;
// "30 min", "4 portioner" and "200°C" are no amounts of anything to eat.
const AMOUNT =
  /(?<![\d.,/])(?:\d+(?:[.,/]\d+)?|[½¼¾⅓⅔⅛])(?![\d.,/]*\s*(?:min|tim|h(?!\p{L})|hour|port|pers|serv|bitar|grad|°|%|kr(?!\p{L})|:-))/giu;

/**
 * Whether [text] can be where the ingredients come from. The model writes a
 * whole list from a dish's name when a post holds no recipe.
 *
 * All or nothing: one ingredient whose name the text lacks may be a corrected
 * spelling, and dropping it could drop an allergen.
 */
function ingredientsAreFromText(recipe: ExtractedRecipe, rawText: string): boolean {
  // Hashtags name the dish and its foods in posts without a recipe too. After
  // an amount ("2 msk #sojasås") the tag is the ingredient.
  const text = rawText.replace(TAG_WITHOUT_AMOUNT, " ");
  const textWords = [...new Set(wordsOf(text))].filter(
    (w) => w.length >= 3 && !STOP_WORDS.has(w) && !NOT_FOODS.has(w)
  );
  const foods = recipe.ingredients.map((i) =>
    wordsOf(i.name).filter((w) => w.length >= 3 && !STOP_WORDS.has(w) && !NOT_FOODS.has(w))
  );
  const comparable = foods.filter((words) => words.length > 0);
  const named = comparable.filter((words) =>
    words.some((w) => textWords.some((t) => namesSameFood(w, t)))
  );
  if (named.length * 2 >= comparable.length) return true;
  // The answer to a foreign text is translated and shares no names with it, so
  // there the text only has to look like a list as long as the answer's half.
  const textLanguage = languageOf(wordsOf(text));
  const answerLanguage = languageOf(recipe.ingredients.flatMap((i) => wordsOf(i.name)));
  const amounts = (text.match(AMOUNT) ?? []).length;
  // "Käse" and "på" pass for Swedish, so that guess refuses nothing by itself:
  // it only asks for amounts, where commas are enough in another language.
  const listed = textLanguage === "sv" && answerLanguage === "sv"
    ? amounts
    : Math.max(amounts, (text.trim().match(SEPARATOR) ?? []).length);
  return listed * 2 >= recipe.ingredients.length;
}

/** Bold letters and "a" with loose dots as the letters they stand for. */
function plainLetters(text: string): string {
  return text
    .normalize("NFC")
    .replace(/[\u{1D400}-\u{1D7FF}\uFF01-\uFF5E]/gu, (c) => c.normalize("NFKC"));
}

/**
 * [recipe] without the steps, times, portions and description [postText]
 * lacks, or null when the text holds no recipe and the model made one up.
 */
export function keepWhatTextSays(
  recipe: ExtractedRecipe,
  postText: string
): ExtractedRecipe | null {
  const plain = plainLetters(postText);
  if (!ingredientsAreFromText(recipe, plain)) return null;
  // Long runs of blanks make the patterns above quadratic.
  const text = plain.replace(/\s+/g, " ");
  const minutes = statedMinutes(text);
  return {
    ...recipe,
    description: null,
    portions: onlyIfStated(recipe.portions, statedPortions(text)),
    prepTimeMinutes: onlyIfStated(recipe.prepTimeMinutes, minutes),
    cookTimeMinutes: onlyIfStated(recipe.cookTimeMinutes, minutes),
    instructions: stepsInText(recipe, text),
  };
}
