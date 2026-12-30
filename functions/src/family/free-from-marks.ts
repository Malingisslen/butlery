/**
 * A port of the app's `FreeFromMarks` (lib/services/ingredients/
 * free_from_marks.dart) for `pantry-identity.ts`. Change both;
 * `pantry-identity.test.ts` compares them.
 */

/** `PreparationWords.all`. */
export const REMOVABLE_WORDS = new Set([
  // preparationStates
  "hackad", "hackade", "hackat", "finhackad", "finhackade", "finhackat",
  "grovhackad", "grovhackade", "grovhackat",
  "skivad", "skivat", "skivade", "strimlad", "strimlat", "strimlade",
  "riven", "rivet", "rivna", "finriven", "finrivet", "finrivna",
  "grovriven", "grovrivet", "grovrivna", "nyriven", "nyrivet", "nyrivna",
  "stött", "stötta", "malen", "malet", "malda", "nymalen", "nymalet", "nymalda",
  "pressad", "pressat", "pressade", "krossad", "krossat", "krossade",
  "tärnad", "tärnat", "tärnade",
  "kokt", "kokta", "stekt", "stekta", "grillad", "grillat", "grillade",
  "rostad", "rostat", "rostade", "bakad", "bakat", "bakade",
  "rimmat", "rimmad", "rimmade", "rökt", "rökta", "rökte",
  "saltad", "saltat", "saltade",
  "färsk", "färskt", "färska", "fryst", "frysta", "kall", "kallt", "kalla",
  "varm", "varmt", "varma", "ljummen", "ljummet", "ljumna",
  "urvattnad", "urvattnade", "urvattnat", "avrunnen", "avrunnet", "avrunna",
  "tinad", "tinat", "tinade", "blancherad", "blancherat", "blancherade",
  "marinerad", "marinerat", "marinerade",
  "halverad", "halverat", "halverade", "upphackad", "upphackat", "upphackade",
  "skalad", "skalat", "skalade", "strödd", "strött", "strödda",
  "torkad", "torkat", "torkade", "smulad", "smulat", "smulade",
  "passerad", "passerat", "passerade",
  "osötad", "osötat", "osötade", "sötad", "sötat", "sötade",
  "rå", "rått", "råa",
  "urkramad", "urkramat", "urkramade",
  "urkärnad", "urkärnat", "urkärnade",
  "mosad", "mosat", "mosade",
  "frystorkad", "frystorkat", "frystorkade",
  "rumstempererad", "rumstempererat", "rumstempererade",
  "tunt", "grovt",
  "chopped", "finely", "coarsely", "roughly", "diced", "minced", "sliced",
  "thinly", "julienned", "shredded", "grated", "pressed", "mashed",
  "fresh", "freshly", "frozen", "cold", "warm", "lukewarm",
  "thawed", "defrosted", "blanched", "halved", "quartered", "crumbled",
  "strained", "pureed", "puréed", "raw", "pitted", "seeded", "deseeded",
  "trimmed", "cubed", "beaten", "whisked", "melted", "softened", "sifted",
  "toasted", "divided", "boneless", "skinless",
  // sizeDescriptors
  "stor", "stort", "stora", "liten", "litet", "små",
  "mellanstort", "mellanstor", "mellanstora", "extra stor", "extra stort", "mini",
  "large", "small", "medium",
  // typeDescriptors
  "mjölig", "mjöliga", "fast", "fasta",
  "bra", "god", "goda", "gott", "fin", "fint", "fina",
  // colorDescriptors
  "gul", "gula", "gult", "röd", "röda", "rött", "vit", "vita", "vitt",
  "grön", "gröna", "grönt", "svart", "svarta", "brun", "bruna", "brunt",
  "orange", "orangea", "rosa", "ljus", "ljusa", "ljust", "mörk", "mörka", "mörkt",
  // alternativeConjunctions
  "eller", "alternativt", "or",
]);

export const MARK_WORDS = new Map<string, string>([
  ["vegan", "vegansk"], ["vegansk", "vegansk"], ["veganskt", "vegansk"], ["veganska", "vegansk"],
  ["vegetarisk", "vegetarisk"], ["vegetariskt", "vegetarisk"], ["vegetariska", "vegetarisk"],
  ["vegetabilisk", "vegetabilisk"], ["vegetabiliskt", "vegetabilisk"],
  ["vegetabiliska", "vegetabilisk"], ["vego", "vego"], ["gf", "glutenfri"],
  ["df", "mejerifri"], ["ef", "äggfri"], ["lf", "lf"], ["mf", "mf"], ["nf", "nf"],
  ["ejlf", "ejlf"], ["ejmf", "ejmf"], ["ejnf", "ejnf"], ["vl", "låglaktos"],
  ["ve", "vegansk"], ["vgn", "vegansk"], ["v", "v"], ["vg", "vg"], ["alpro", "alpro"],
  ["valio", "valio"], ["oatly", "oatly"], ["planti", "planti"], ["violife", "violife"],
  ["naturli", "naturli"], ["låglaktos", "låglaktos"], ["laktosreducerad", "laktosreducerad"],
  ["laktosreducerat", "laktosreducerad"], ["laktosreducerade", "laktosreducerad"],
  ["laktosbefriad", "laktosfri"], ["laktosbefriat", "laktosfri"], ["laktosbefriade", "laktosfri"],
  ["lmärkt", "lmärkt"], ["gmärkt", "gmärkt"], ["mmärkt", "mmärkt"],
  ["lbokstav", "lbokstav"], ["gbokstav", "gbokstav"], ["mbokstav", "mbokstav"],
  ["ejlbokstav", "ejlbokstav"], ["ejgbokstav", "ejgbokstav"], ["ejmbokstav", "ejmbokstav"],
  ["lfri", "lfri"], ["gfri", "gfri"], ["mfri", "mfri"],
]);

export const LETTER_FREE_FROM = new Map<string, string>([
  ["l", "laktosfri"], ["g", "glutenfri"], ["m", "mjölkfri"],
]);

export const NOT_LETTER_CODES = new Set(["ml", "mg", "vl", "vg", "v"]);

export const JOINED_FOODS = new Set([
  "mjölk", "mellanmjölk", "lättmjölk", "standardmjölk", "filmjölk", "grädd", "vispgrädd",
  "matlagningsgrädd", "kefir", "kvarg", "keso", "yoghurt", "smör", "margarin", "glass", "creme",
  "crème", "créme", "pasta", "spaghetti", "makaron", "nudl", "mjöl", "vetemjöl", "majsmjöl",
  "rismjöl", "bröd", "knäckebröd", "ströbröd", "kex", "müsli", "pizza", "tortilla", "soja",
  "havre", "buljong", "korv", "ketchup", "senap", "majonnäs", "choklad", "sås",
]);

export const SAID_AFTER_M = new Set([
  "ekologisk", "ekologiskt", "ekologiska", "eko", "krav", "kravmärkt", "kravmärkta", "svensk",
  "svenskt", "svenska", "naturell", "naturellt", "naturella",
]);

export const PLANT_BRANDS = new Set(["alpro", "oatly", "planti", "violife", "naturli"]);

export const ANY_SORT = new Set(["valfri", "valfritt", "valfria"]);

export const PURPOSE = new Set(["till", "för"]);

export const SAYS_WHICH = new Set([
  "gluten", "laktos", "mjölk", "mjölkprotein", "mejeri", "ägg", "nöt", "nötter", "jordnöt",
  "jordnötter", "hasselnötter", "valnötter", "vete", "råg", "korn", "sesam", "fisk", "skaldjur",
  "selleri", "senap", "lupin", "quorn", "tofu", "soy", "oat", "almond", "coconut", "lactose",
  "milk", "dairy", "egg", "eggs", "nut", "nuts", "peanut", "peanuts", "wheat",
]);

export const ENGLISH_FREE_OF = new Map<string, string>([
  ["lactose", "laktos"], ["dairy", "mejeri"], ["milk", "mjölk"], ["egg", "ägg"],
  ["nut", "nöt"], ["soy", "soja"], ["sugar", "socker"],
]);

const PLANT = /^(?:soja|havre|mandel|kokos|cashew|hampa|vego|växt|ärt(?!stor)|ris(?:$|dryck|mjöl|grädd|yoghurt|nudl|pasta))/;
const EDGES = /^[^a-zåäöéü0-9]+|[^a-zåäöéü0-9]+$/g;
const PARENTHETICAL = /\([^)]*\)/g;

// BUT-2760: letters for what a food is free from, "grädde (L)".
const ENGLISH_FOOD = "lactose|gluten|dairy|milk|egg|peanut|nut|soy|wheat";
const ENGLISH_FREE = new RegExp(
  `(?:([a-z]+)[ -]|(?<![a-zåäöéü])(${ENGLISH_FOOD}))free(?![a-zåäöéü])`, "g");
const WITHOUT_ENGLISH = new RegExp(
  `(?<![a-zåäöéü])(?:non|no|without|free from|free of)[ -]?(${ENGLISH_FOOD})s?(?![a-zåäöéü])`, "g");
const MARK_AHEAD = new RegExp(
  "(?<![a-zåäöéü0-9])(?:([a-zåäöéü]{2,}(?:fritt|fria|fri)|(?:ej)?(?:[lgm]bokstav|[lmn]f))-(?=[a-zåäöéü]{2})|" +
  "([a-zåäöéü]{2,}(?:fritt|fria|fri|baserade|baserad|baserat)|" +
  `${[...MARK_WORDS.keys()].join("|")})[,;/&+.](?=[a-zåäöéü])|` +
  "(lf|gf|df|mf|nf|vgn)-?(?=[a-zåäöéü]{3})|(vegan|vl|vg|ve|ef|v)-(?=[a-zåäöéü]{3}))", "g");
const BEFORE_MARK = new RegExp(
  "(?<=[a-zåäöéü])[,;/&+.-](?=(?:[a-zåäöéü]{2,}(?:fritt|fria|fri|baserade|baserad|baserat)|" +
  `${[...MARK_WORDS.keys()].join("|")})(?![a-zà-öø-ÿ0-9_]))`, "g");
const LETTER_JOINED = new RegExp(
  `(?<![a-zà-öø-ÿ0-9_'’-])([lgm])(?=(?:${[...JOINED_FOODS].join("|")}))`, "g");
const LETTER_GLUED = new RegExp("(?<![a-zåäöéü0-9])([lgm])[.–—]?(?:fritt|fria|fri|free)" +
  `(?:-?(?=${[...JOINED_FOODS].join("|")})|(?![a-zåäöéü]))`, "g");
const LETTER_FREE = /(?<![a-zåäöéü0-9])([lgm])[ -](?:fritt|fria|fri|free)(?![a-zåäöéü])/g;
const LETTER_CODE = /(?<![a-zà-öø-ÿ0-9_'’])([lgmv]{1,4})(?![a-zà-öø-ÿ0-9_'’])/g;
const SAYS_AMOUNT = new RegExp("(?:[0-9½¼¾⅓⅔⅛⅜⅝⅞](?: ?[a-zåäö]{1,4}/)?|" +
  "(?<![a-zåäöéü])(?:en|ett|två|tre|fyra|fem|halv|halvt|halva|hel|par|" +
  "några|ca|cirka|kr|per|strl|stl|storlek|size)[.:/]?|(?<![a-zåäöéü])[eo][.]|" +
  "(?:strl|stl|storlek|size)[.:]? ?(?:[sml](?: ?[/-] ?| eller ))+)[ (\\[-]*$");
const EGG_BEFORE = new RegExp("^(?:[0-9]+ )?(?:st )?" +
  "(?:(?:ekologiska|frigående|stora|svenska|färska) )*" +
  "(?:ägg|äggen|äggul(?:a|or)|äggvit(?:a|or)|eggs?)" +
  "[ ,(\\[]+(?:[sml](?: ?[/-] ?|, ?| eller ))*$");
const M_ENDS_PART = /^\.? *(?:$|[,;/&+)\](\[*}-]|och |and |[lgv](?![a-zåäöéü0-9]))/;

function isLetterMark(code: string, text: string, start: number): boolean {
  const before = text.substring(0, start);
  const after = text.substring(start + code.length);
  const isMarkMg = code === "mg" &&
    !/^\.? ?(?:per(?![a-zåäöéü])|\/ ?(?:[0-9]|(?:k?g|[dcm]?l|dag|dygn|st)(?![a-zåäöéü])))/.test(after);
  if ((NOT_LETTER_CODES.has(code) && !isMarkMg) || new Set(code).size < code.length) return false;
  if (SAYS_AMOUNT.test(before.slice(-24)) || /^-?(?:storlek|size)/.test(after) ||
    /(?:innehåll|contains)[^()[\]]*$/.test(before)) return false;
  if ((code === "l" || code === "m") && (EGG_BEFORE.test(before) ||
    (/^(?:[0-9]+ )?(?:st )?$/.test(before) && /^[ -]ägg(?![a-zåäöéü])/.test(after)))) return false;
  return true;
}

const M_NO_FOOD = /^[0-9.,/ -]*(?:(?:kg|[dcmh]?[gl]|st|[mt]sk|burk|förp|paket|pkt)\.? )?$/;

/** "med", the letter, or a mark that can be either: `FreeFromMarks._loneM`. */
function loneM(before: string, after: string): string {
  if (/(?<![a-zåäöéü])m\. ?$/.test(before)) return "m";
  if (M_NO_FOOD.test(before) || M_ENDS_PART.test(after)) return "mbokstav";
  const said = after.split(/[;)\]]/)[0].trim().split(" ");
  if (said.every((w) => SAID_AFTER_M.has(w) || REMOVABLE_WORDS.has(w))) return "mbokstav";
  return REMOVABLE_WORDS.has(/^ ([a-zåäöéü]+)/.exec(after)?.[1] ?? "") ? "mmärkt" : "m";
}

/** A letter by itself is neither the ordinary product nor the free one: "(l)" can be litres. */
function lettersSpelled(text: string): string {
  return text.replace(/(?<![a-zåäöéü0-9.])([lmn])\.f(?![a-zåäöéü])\.?/g, "$1f")
    .replace(LETTER_GLUED, "$1fri ").replace(LETTER_JOINED, "$1märkt ")
    .replace(LETTER_FREE, (_, letter: string) => LETTER_FREE_FROM.get(letter) ?? "")
    .replace(LETTER_CODE, (code: string, _, start: number, whole: string) =>
      !isLetterMark(code, whole, start) ? code
        : code === "m" ? loneM(whole.substring(0, start), whole.substring(start + 1))
          : [...code].map((c) => c === "v" ? c : `${c}bokstav`).join(" "));
}

const swedishFree = (of: string) => `${ENGLISH_FREE_OF.get(of) ?? of}fri`;

function markOf(word: string): string | null {
  if (ANY_SORT.has(word)) return null;
  const free = /^([a-zåäöéü]{2,}?)-?(?:fritt|fria|fri)$/.exec(word);
  if (free !== null) return `${free[1]}fri`;
  const based = /^([a-zåäöéü]{2,}?)-?(?:baserade|baserad|baserat)$/.exec(word);
  if (based !== null) return based[1] === "plant" ? "växtbaserad" : `${based[1]}baserad`;
  return MARK_WORDS.get(word) ?? null;
}

/** `FreeFromMarks.of`. */
export function freeFromMarks(name: string): { words: string[]; marks: string[] } {
  const text = lettersSpelled(name.toLowerCase().replace(/\s+/g, " ").trim()
    .replace(/(?<![a-zåäöéü])minus l(?![a-zåäöéü])/g, "laktosfri"))
    .replace(WITHOUT_ENGLISH, (_, of: string) => swedishFree(of))
    .replace(/(?<![a-zåäöéü])(?:fritt|fria|fri) från ([a-zåäöéü]+)/g, "$1fri")
    .replace(/(?<![a-zåäöéü])utan (gluten|laktos|mjölkprotein|mjölk|mejeriprodukter|mejeri|ägg|jordnötter|nötter|mandel|soja|vete|sesam|fisk|skaldjur)(?![a-zåäöéü])/g, "$1fri")
    .replace(/(?<![a-zåäöéü])(gluten|laktos|mjölkprotein|mjölk|mejeri|ägg|jordnöt|nöt|soja|vete|råg|korn|sesam|senap|selleri|lupin|fisk|skaldjur)[ -](?:fritt|fria|fri)(?![a-zåäöéü])/g, "$1fri")
    .replace(ENGLISH_FREE, (_, spaced?: string, joined?: string) =>
      swedishFree(spaced ?? joined ?? ""))
    .replace(/(?<![a-zåäöéü])plant[ -]?based-?/g, "växtbaserad ")
    .replace(/(?<![a-zåäöéü])(?:ej|inte|icke) ([a-zåäöéü]+(?:fritt|fria|fri)|[lgm]bokstav|[defglmn]f)(?![a-zåäöéü])/g,
      (_, of: string) => `ej${MARK_WORDS.get(of) ?? of}`)
    .replace(MARK_AHEAD, (_, ...m: (string | undefined)[]) => `${m[0] ?? m[1] ?? m[2] ?? m[3]} `)
    .replace(BEFORE_MARK, " ");

  const marks = new Set<string>();
  for (const parenthesis of text.match(PARENTHETICAL) ?? []) {
    const inside = parenthesis.split(/[^a-zåäöéü]+/);
    for (const [i, word] of inside.entries()) {
      const isPurpose = i > 0 && PURPOSE.has(inside[i - 1]);
      const mark = markOf(word);
      if (mark !== null) marks.add(mark);
      else if (!isPurpose && (SAYS_WHICH.has(word) || PLANT.test(word))) marks.add(word);
    }
  }

  let words: string[] = [];
  for (const word of text.replace(PARENTHETICAL, " ").trim().split(/\s+/)) {
    if (word === "") continue;
    const mark = markOf(word.replace(EDGES, ""));
    if (mark === null) words.push(word);
    else marks.add(mark);
  }
  if (marks.size > 0) {
    words = words.filter((w) => w.replace(EDGES, "") !== "").map((w) => w.replace(/[,;:]+$/, ""));
  }
  if (marks.has("laktosfri")) marks.delete("valio");
  for (const [letter, free] of LETTER_FREE_FROM) {
    if (!marks.has(free)) continue;
    marks.delete(`${letter}bokstav`);
    marks.delete(`${letter}f`);
  }
  if (words.some((w) => PLANT.test(w))) {
    for (const brand of PLANT_BRANDS) marks.delete(brand);
  }
  return { words, marks: [...marks].sort() };
}
