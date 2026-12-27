/**
 * Hushållet del 4: a port of the app's "is this the same ingredient?" for
 * `mergeOwnPantryIntoHousehold`, which must join a pantry row to the household
 * row the app's check-off would add to.
 *
 * The sources are `IngredientIdentity` (lib/services/ingredients/
 * ingredient_identity.dart), `FreeFromMarks` and `ProductMarks` beside it, the word lists it reads (`PreparationWords`,
 * `GroceryBrands`, `SwedishPluralization.normalizeToSingular`,
 * `SwedishCharacterNormalizer`) and `UnitDefinitions.canonical`. A change to
 * any of them changes which rows the merge joins, so change this file with
 * it; `pantry-identity.test.ts` holds vectors produced by the Dart code and
 * compares the word lists here with the Dart sources.
 */

const PRODUCT_STATES = new Set([
  "rökt", "rökta", "rökte",
  "torkad", "torkat", "torkade", "frystorkad", "frystorkat", "frystorkade",
  "krossad", "krossat", "krossade", "passerad", "passerat", "passerade",
  "rimmad", "rimmat", "rimmade",
  "saltad", "saltat", "saltade",
  "sötad", "sötat", "sötade",
  "osötad", "osötat", "osötade",
  "marinerad", "marinerat", "marinerade",
  "kokt", "kokta",
  "stekt", "stekta",
  "grillad", "grillat", "grillade",
  "rostad", "rostat", "rostade",
  "bakad", "bakat", "bakade",
  "malen", "malet", "malda",
]);

const COLOUR_STEMS = new Map<string, string>([
  ["gul", "gul"], ["gula", "gul"], ["gult", "gul"],
  ["röd", "röd"], ["röda", "röd"], ["rött", "röd"],
  ["vit", "vit"], ["vita", "vit"], ["vitt", "vit"],
  ["grön", "grön"], ["gröna", "grön"], ["grönt", "grön"],
  ["svart", "svart"], ["svarta", "svart"],
  ["brun", "brun"], ["bruna", "brun"], ["brunt", "brun"],
  ["orange", "orange"], ["orangea", "orange"],
  ["rosa", "rosa"],
  ["ljus", "ljus"], ["ljusa", "ljus"], ["ljust", "ljus"],
  ["mörk", "mörk"], ["mörka", "mörk"], ["mörkt", "mörk"],
]);

const SAME_PRODUCT = new Map<string, string>([
  ["gullok", "lok"], ["matlok", "lok"], ["svartpeppar", "peppar"],
]);

const NOT_JOINED = new Set(["vitlök"]);

/** `PreparationWords.all`. */
const REMOVABLE_WORDS = new Set([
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
  // sizeDescriptors
  "stor", "stort", "stora", "liten", "litet", "små",
  "mellanstort", "mellanstor", "mellanstora", "extra stor", "extra stort", "mini",
  // typeDescriptors
  "mjölig", "mjöliga", "fast", "fasta",
  "bra", "god", "goda", "gott", "fin", "fint", "fina",
  // colorDescriptors
  "gul", "gula", "gult", "röd", "röda", "rött", "vit", "vita", "vitt",
  "grön", "gröna", "grönt", "svart", "svarta", "brun", "bruna", "brunt",
  "orange", "orangea", "rosa", "ljus", "ljusa", "ljust", "mörk", "mörka", "mörkt",
  // alternativeConjunctions
  "eller", "alternativt",
]);

const BRANDS = [
  "abba", "alpro", "arla", "barilla", "blå band", "bonne", "carlshamn", "coop",
  "dan sukker", "eldorado", "felix", "findus", "garant", "gevalia", "heinz",
  "ica basic", "ica", "idun", "ingelsta", "kavli", "knorr", "kockens",
  "kronfågel", "kungsörnen", "lantmännen", "lindahls", "marabou", "mutti",
  "norrmejerier", "pågen", "risenta", "saltå kvarn", "santa maria", "scan",
  "skånemejerier", "uncle bens", "valio", "zeta", "zoégas", "änglamark",
];

/** `SwedishCharacterNormalizer.normalize`. */
export function foldSwedish(input: string): string {
  return input.toLowerCase().replace(/å/g, "a").replace(/ä/g, "a").replace(/ö/g, "o");
}

// Longest first, so "ica basic" is taken whole before "ica".
const NORMALIZED_BRANDS = BRANDS.map(foldSwedish).sort((a, b) => b.length - a.length);

/** `GroceryBrands.strip`. */
function stripBrand(name: string): string | null {
  for (const brand of NORMALIZED_BRANDS) {
    if (name.startsWith(`${brand} `)) {
      const rest = name.substring(brand.length + 1).trim();
      return rest === "" ? null : rest;
    }
    if (name.endsWith(` ${brand}`)) {
      const rest = name.substring(0, name.length - brand.length - 1).trim();
      return rest === "" ? null : rest;
    }
  }
  return null;
}

/** `SwedishPluralization.irregularPlurals`, in its order. */
const IRREGULAR_PLURALS: ReadonlyArray<[string, string]> = [
  ["dl mjölk", "dl mjölk"], ["l mjölk", "l mjölk"], ["ml mjölk", "ml mjölk"],
  ["cl mjölk", "cl mjölk"], ["dl grädde", "dl grädde"], ["l grädde", "l grädde"],
  ["dl vatten", "dl vatten"], ["l vatten", "l vatten"], ["ml vatten", "ml vatten"],
  ["dl buljong", "dl buljong"], ["l buljong", "l buljong"], ["dl vin", "dl vin"],
  ["cl vin", "cl vin"],
  ["msk olja", "msk olja"], ["tsk salt", "tsk salt"], ["krm salt", "krm salt"],
  ["tsk peppar", "tsk peppar"], ["krm peppar", "krm peppar"], ["msk smör", "msk smör"],
  ["tsk socker", "tsk socker"], ["msk socker", "msk socker"],
  ["tsk vaniljsocker", "tsk vaniljsocker"], ["krm kanel", "krm kanel"],
  ["tsk kanel", "tsk kanel"],
  ["g mjöl", "g mjöl"], ["kg mjöl", "kg mjöl"], ["g socker", "g socker"],
  ["kg socker", "kg socker"], ["g salt", "g salt"], ["g ris", "g ris"], ["kg ris", "kg ris"],
  ["ägg", "ägg"], ["fisk", "fisk"], ["kött", "kött"], ["mjöl", "mjöl"],
  ["socker", "socker"], ["ris", "ris"], ["pasta", "pasta"], ["bröd", "bröd"],
  ["smör", "smör"], ["grädde", "grädde"], ["mjölk", "mjölk"], ["vatten", "vatten"],
  ["lök", "lökar"], ["potatis", "potatisar"], ["tomat", "tomater"], ["morot", "morötter"],
  ["gurka", "gurkor"], ["paprika", "paprikor"], ["citron", "citroner"],
  ["lime", "limefrukter"], ["vitlök", "vitlökar"], ["champinjon", "champinjoner"],
  ["svamp", "svampar"], ["äpple", "äpplen"], ["päron", "päron"], ["banan", "bananer"],
  ["apelsin", "apelsiner"], ["kiwi", "kiwis"], ["avokado", "avokados"], ["korv", "korvar"],
  ["räka", "räkor"], ["mandel", "mandlar"], ["böna", "bönor"], ["ärta", "ärtor"],
  ["hallon", "hallon"], ["lingon", "lingon"], ["blåbär", "blåbär"],
  ["broccoli", "broccoli"], ["spenat", "spenat"], ["persilja", "persilja"],
  ["fläder", "fläder"], ["lager", "lager"], ["peppar", "peppar"], ["salt", "salt"],
  ["ingefära", "ingefära"],
  ["vaniljsocker", "vaniljsocker"], ["strösocker", "strösocker"],
  ["florsocker", "florsocker"], ["farinsocker", "farinsocker"],
  ["muscovadosocker", "muscovadosocker"], ["pärlsocker", "pärlsocker"],
  ["bakpulver", "bakpulver"], ["kakao", "kakao"],
  ["lasagneplatt", "lasagneplattor"], ["lasagneplattor", "lasagneplattor"],
  ["krossa", "krossade"], ["krossad", "krossade"], ["krossade", "krossade"],
  ["burk krossade tomater", "burkar krossade tomater"],
  ["flicka", "flickor"], ["flaska", "flaskor"],
];

const IRREGULAR = new Map(IRREGULAR_PLURALS);
const REVERSE_PLURALS = (() => {
  const map = new Map<string, string>();
  for (const [singular, plural] of IRREGULAR_PLURALS) {
    if (singular !== plural) map.set(plural.toLowerCase(), singular);
  }
  return map;
})();

/** `SwedishPluralization.normalizeToSingular`. */
function normalizeToSingular(name: string): string {
  const lower = name.toLowerCase().trim();
  const reverse = REVERSE_PLURALS.get(lower);
  if (reverse !== undefined) return reverse;
  if (IRREGULAR.has(lower)) return lower;
  if (lower.endsWith("ar") && lower.length > 3) {
    return name.substring(0, name.length - 2);
  }
  if (lower.endsWith("or") && lower.length > 3) {
    const withoutOr = name.substring(0, name.length - 2);
    const withA = `${withoutOr}a`;
    if (IRREGULAR.get(withA.toLowerCase()) === lower) return withA;
    return withoutOr;
  }
  if (lower.endsWith("er") && lower.length > 3) {
    return name.substring(0, name.length - 2);
  }
  if (lower.endsWith("ingar") && lower.length > 6) {
    return `${name.substring(0, name.length - 5)}ing`;
  }
  if (lower.endsWith("ningar") && lower.length > 7) {
    return `${name.substring(0, name.length - 6)}ning`;
  }
  return name;
}

function joinColours(words: string[]): string[] {
  const joined: string[] = [];
  for (let i = 0; i < words.length; i++) {
    const stem = COLOUR_STEMS.get(words[i]);
    if (stem === undefined) {
      joined.push(words[i]);
    } else if (i + 1 < words.length && !NOT_JOINED.has(`${stem}${words[i + 1]}`)) {
      joined.push(`${stem}${words[++i]}`);
    }
  }
  return joined.length === 0 ? words : joined;
}

// FreeFromMarks (BUT-2631).
const MARK_WORDS = new Map<string, string>([
  ["vegan", "vegansk"], ["vegansk", "vegansk"], ["veganskt", "vegansk"], ["veganska", "vegansk"],
  ["vegetarisk", "vegetarisk"], ["vegetariskt", "vegetarisk"], ["vegetariska", "vegetarisk"],
  ["vegetabilisk", "vegetabilisk"], ["vegetabiliskt", "vegetabilisk"],
  ["vegetabiliska", "vegetabilisk"], ["vego", "vego"], ["lf", "laktosfri"], ["gf", "glutenfri"],
  ["df", "mejerifri"], ["mf", "mjölkfri"], ["ef", "äggfri"], ["nf", "nötfri"], ["vl", "låglaktos"],
  ["ve", "vegansk"], ["vgn", "vegansk"], ["v", "v"], ["vg", "vg"], ["alpro", "alpro"],
  ["valio", "valio"], ["oatly", "oatly"], ["planti", "planti"], ["violife", "violife"],
  ["naturli", "naturli"], ["låglaktos", "låglaktos"], ["laktosreducerad", "laktosreducerad"],
  ["laktosreducerat", "laktosreducerad"], ["laktosreducerade", "laktosreducerad"],
  ["laktosbefriad", "laktosfri"], ["laktosbefriat", "laktosfri"], ["laktosbefriade", "laktosfri"],
]);

const LETTER_MARKS = new Map<string, string>([
  ["l", "laktosfri"], ["g", "glutenfri"], ["m", "mjölkfri"], ["v", "v"],
]);

const NOT_LETTER_CODES = new Set(["ml", "mg", "vl", "vg", "v"]);

const PLANT_BRANDS = new Set(["alpro", "oatly", "planti", "violife", "naturli"]);

const ANY_SORT = new Set(["valfri", "valfritt", "valfria"]);

const PURPOSE = new Set(["till", "för"]);

const SAYS_WHICH = new Set([
  "gluten", "laktos", "mjölk", "mjölkprotein", "mejeri", "ägg", "nöt", "nötter", "jordnöt",
  "jordnötter", "hasselnötter", "valnötter", "vete", "råg", "korn", "sesam", "fisk", "skaldjur",
  "selleri", "senap", "lupin", "quorn", "tofu", "soy", "oat", "almond", "coconut", "lactose",
  "milk", "dairy", "egg", "eggs", "nut", "nuts", "peanut", "peanuts", "wheat",
]);

const ENGLISH_FREE_OF = new Map<string, string>([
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
  "(?<![a-zåäöéü0-9])(?:([a-zåäöéü]{2,}(?:fritt|fria|fri))-(?=[a-zåäöéü]{2})|" +
  "([a-zåäöéü]{2,}(?:fritt|fria|fri|baserade|baserad|baserat)|" +
  `${[...MARK_WORDS.keys()].join("|")})[,;/&+.](?=[a-zåäöéü])|` +
  "(lf|gf|df|mf|nf|vgn)-?(?=[a-zåäöéü]{3})|(vegan|vl|vg|ve|ef|v)-(?=[a-zåäöéü]{3}))", "g");
const BEFORE_MARK = new RegExp(
  "(?<=[a-zåäöéü])[,;/&+.-](?=(?:[a-zåäöéü]{2,}(?:fritt|fria|fri|baserade|baserad|baserat)|" +
  `${[...MARK_WORDS.keys()].join("|")})(?![a-zà-öø-ÿ0-9_]))`, "g");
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
  if (NOT_LETTER_CODES.has(code) || new Set(code).size < code.length) return false;
  const before = text.substring(0, start);
  const after = text.substring(start + code.length);
  if (SAYS_AMOUNT.test(before.slice(-24)) || /^-?(?:storlek|size)/.test(after) ||
    /(?:innehåll|contains)[^()[\]]*$/.test(before)) return false;
  if ((code === "l" || code === "m") && (EGG_BEFORE.test(before) ||
    (/^(?:[0-9]+ )?(?:st )?$/.test(before) && /^[ -]ägg(?![a-zåäöéü])/.test(after)))) return false;
  if (code !== "m") return true;
  if (/(?<![a-zåäöéü])m\. ?$/.test(before)) return false;
  if (before.trim() === "" || M_ENDS_PART.test(after)) return true;
  return REMOVABLE_WORDS.has(/^ ([a-zåäöéü]+)/.exec(after)?.[1] ?? "");
}

function lettersSpelled(text: string): string {
  const spell = (letters: string) => [...letters].map((c) => LETTER_MARKS.get(c)).join(" ");
  return text.replace(LETTER_FREE, (_, letter: string) => spell(letter))
    .replace(LETTER_CODE, (code: string, _, start: number, whole: string) =>
      isLetterMark(code, whole, start) ? spell(code) : code);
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
function freeFromMarks(name: string): { words: string[]; marks: string[] } {
  const text = lettersSpelled(name.toLowerCase().replace(/\s+/g, " ").trim()
    .replace(/(?<![a-zåäöéü])minus l(?![a-zåäöéü])/g, "laktosfri"))
    .replace(WITHOUT_ENGLISH, (_, of: string) => swedishFree(of))
    .replace(/(?<![a-zåäöéü])(?:fritt|fria|fri) från ([a-zåäöéü]+)/g, "$1fri")
    .replace(/(?<![a-zåäöéü])utan (gluten|laktos|mjölkprotein|mjölk|mejeriprodukter|mejeri|ägg|jordnötter|nötter|mandel|soja|vete|sesam|fisk|skaldjur)(?![a-zåäöéü])/g, "$1fri")
    .replace(/(?<![a-zåäöéü])(gluten|laktos|mjölkprotein|mjölk|mejeri|ägg|jordnöt|nöt|soja|vete|råg|korn|sesam|senap|selleri|lupin|fisk|skaldjur)[ -](?:fritt|fria|fri)(?![a-zåäöéü])/g, "$1fri")
    .replace(ENGLISH_FREE, (_, spaced?: string, joined?: string) =>
      swedishFree(spaced ?? joined ?? ""))
    .replace(/(?<![a-zåäöéü])plant[ -]?based-?/g, "växtbaserad ")
    .replace(/(?<![a-zåäöéü])(?:ej|inte|icke) ([a-zåäöéü]+(?:fritt|fria|fri))(?![a-zåäöéü])/g, "ej$1")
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
  if (words.some((w) => PLANT.test(w))) {
    for (const brand of PLANT_BRANDS) marks.delete(brand);
  }
  return { words, marks: [...marks].sort() };
}

// ProductMarks (BUT-2637): words written together count as marks too.

const ALLERGEN = "gluten|laktos|mjölkprotein|mjölk|mejeri|ägg|jordnöts?|nöts?|mandel|soja|" +
  "vete|råg|korn|havre|sesam|senap|selleri|lupin|fisk|skaldjurs?";
const ENGLISH = "lactose|milk|dairy|egg|nut|soy|wheat";
const AND = "(?:och|eller|samt|and|or)";
const LISTABLE = `${ALLERGEN}|${ENGLISH}|nötter|jordnötter|socker|jäst`;
const IS_FREE = "(?:fritt|fria|fri|free)(?![a-zåäöéü])";
const LISTED_WORD = `(?:${LISTABLE}|mejeriprodukter)`;

const JOINED_KIND = new RegExp(
  "(?<![a-zåäöéü])(vegansk|vegan|vego|växtbaserad|växt(?!hus|od)|låglaktos|" +
  "laktosreducerad|laktosbefriad)-?(?=[a-zåäöéü]{3}|(?<=växt) )" +
  "(?!sk[at]?(?![a-zåäöéü])|baserad|baserat)", "g");
const JOINED_FREE = new RegExp(
  `(?<![a-zåäöéü])(${ALLERGEN})-?(?:fritt|fria|fri)-?(?=[a-zåäöéü]{3})` +
  "(?!t?t(?:er|yr)|tes(?![a-zåäöéü])|kadell|kass)", "g");
const JOINED_ENGLISH = /(?<![a-zåäöéü])(lactose|gluten|milk|dairy|egg|nut|soy|wheat)-?free/g;
const HYPHENATED = /(?<![a-zåäöéü])(lf|gf|alpro|valio|oatly|planti|violife|naturli)-/g;
const SHARED_ENDING = new RegExp(
  `(?<![a-zåäöéü])((?:(?:[a-zåäöéü]+-|(?:${LISTABLE})(?![a-zåäöéü]))` +
  `[ ,/&+]*(?:${AND} )?)+)(?=[a-zåäöéü]{2,}?[ -]?${IS_FREE})`, "g");
const SPREADS = /-(?![a-zåäöéü])|\/|gluten|laktos|lactose/;
const SHARING = new RegExp(
  `(?<![a-zåäöéü])(${LISTABLE})(?![a-zåäöéü])-?[ ,/&+]*(?:${AND} )?`, "g");
const LISTED = new RegExp(
  "(?<![a-zåäöéü])(?:(?:fritt|fria|fri) från|free from|utan|without) " +
  `(?:(?:salt|fett)(?:,? ${AND} |, ))?` +
  `(${LISTED_WORD}(?:(?:,? ${AND} |, ?| ?[/&+] ?)${LISTED_WORD})*)(?![a-zåäöéü])`, "g");
const ENGLISH_WORD = new RegExp(`^(?:${ENGLISH})$`);
const AND_WORD = new RegExp(`^${AND}$`);
const PLANT_DAIRY = new RegExp(
  "(?<![a-zåäöéü])(ärt|ris|potatis|hampa|lin|quinoa)" +
  "-?(?=grädd|mjölk|dryck|yoghurt|fraiche|kvarg|ost(?![a-zåäöéü]))", "g");
const PLANT_BRAND = /(?<![a-zåäöéü])(alpro|oatly|planti|violife|naturli)(?![a-zåäöéü])/;
const PLANT_PRODUCT = new RegExp(
  "^(?:soja|havre|mandel|kokos|cashew|hampa|växt|ärt|ris).*" +
  "(?:mjölk|dryck|yoghurt|gurt|grädde?|fraiche|kvarg|ost|glass|smör)$");

const freeOf = (word: string) => ENGLISH_WORD.test(word) ? `${word} free ` : `${word}fri `;

function spelled(name: string): string {
  return name.toLowerCase()
    .replace(LISTED, (_, list: string) => (list.match(/[a-zåäöéü]+/g) ?? [])
      .filter((w) => !AND_WORD.test(w)).map(freeOf).join(""))
    .replace(SHARED_ENDING, (list: string) => SPREADS.test(list)
      ? list.replace(SHARING, (_, word: string) => freeOf(word)) : list)
    .replace(JOINED_KIND, (_, kind: string) => `${kind === "växt" ? "växtbaserad" : kind} `)
    .replace(JOINED_FREE, "$1fri ")
    .replace(JOINED_ENGLISH, "$1 free ")
    .replace(HYPHENATED, "$1 ");
}

const CUTS = new Set(["benfri", "skinnfri", "kärnfri", "stenfri"]);

/** `ProductMarks.of(name).marks`, joined by `ProductMarks.join`. */
export function productMarks(name: string): string {
  const { words, marks } = freeFromMarks(spelled(name));
  const all = new Set(marks.filter((m) => !CUTS.has(m)));
  const lower = name.toLowerCase();
  const brand = PLANT_BRAND.exec(lower)?.[1];
  if (brand !== undefined && !words.some((w) => PLANT_PRODUCT.test(w))) all.add(brand);
  for (const match of lower.matchAll(PLANT_DAIRY)) all.add(match[1]);
  return [...all].sort().join(" ");
}

/** `IngredientIdentity.nameKey`. */
export function nameKey(name: string): string {
  const { words, marks } = freeFromMarks(name);
  const product = productKey(words);
  if (marks.length === 0) return product;
  return foldSwedish([...marks, ...(product === "" ? [] : [product])].join(" "));
}

function productKey(words: string[]): string {
  const kept = words.filter((w) =>
    PRODUCT_STATES.has(w) || COLOUR_STEMS.has(w) || !REMOVABLE_WORDS.has(w));
  let base = kept.length === 0 ? [...words] : kept;
  if (base.length === 0) return "";
  const folded = foldSwedish(base.join(" "));
  const unbranded = stripBrand(folded);
  if (unbranded !== null) {
    const brandWords = base.length - unbranded.split(" ").length;
    base = folded.endsWith(unbranded)
      ? base.slice(brandWords)
      : base.slice(0, base.length - brandWords);
  }
  base[base.length - 1] = normalizeToSingular(base[base.length - 1]);
  base = joinColours(base);
  const key = foldSwedish(base.join(" "));
  return SAME_PRODUCT.get(key) ?? key;
}

/** `IngredientIdentity.sameItem`. */
export function sameItem(
  name: string,
  id: string | null,
  otherName: string,
  otherId: string | null,
): boolean {
  const sameId = id !== null && id === otherId &&
    freeFromMarks(name).marks.join(" ") === freeFromMarks(otherName).marks.join(" ") &&
    productMarks(name) === productMarks(otherName);
  return sameId || nameKey(name) === nameKey(otherName);
}

const UNIT_SHORT_FORMS = new Map<string, string>([
  ["matsked", "msk"], ["matskedar", "msk"], ["tesked", "tsk"], ["teskedar", "tsk"],
  ["kryddmått", "krm"], ["gram", "g"], ["kilo", "kg"], ["liter", "l"],
  ["deciliter", "dl"], ["milliliter", "ml"], ["styck", "st"], ["stycken", "st"],
  ["förpackning", "förp"], ["förpackningar", "förp"], ["paket", "pkt"],
  ["påsar", "påse"], ["flaskor", "flaska"], ["burkar", "burk"], ["bitar", "bit"],
  ["klyftor", "klyfta"], ["tub", "tube"], ["cups", "cup"], ["tablespoon", "tbsp"],
  ["tablespoons", "tbsp"], ["teaspoon", "tsp"], ["teaspoons", "tsp"], ["lbs", "lb"],
  ["pound", "lb"], ["pounds", "lb"], ["ounce", "oz"], ["ounces", "oz"],
  ["floz", "fl oz"], ["pints", "pint"], ["quarts", "quart"], ["gallons", "gallon"],
]);

/** The word lists above, for the test that compares them with the Dart ones. */
export const LISTS = {
  PRODUCT_STATES: PRODUCT_STATES as ReadonlySet<string>,
  COLOUR_STEMS: COLOUR_STEMS as ReadonlyMap<string, string>,
  SAME_PRODUCT: SAME_PRODUCT as ReadonlyMap<string, string>,
  MARK_WORDS: MARK_WORDS as ReadonlyMap<string, string>,
  LETTER_MARKS: LETTER_MARKS as ReadonlyMap<string, string>,
  NOT_LETTER_CODES: NOT_LETTER_CODES as ReadonlySet<string>,
  ANY_SORT: ANY_SORT as ReadonlySet<string>,
  PLANT_BRANDS: PLANT_BRANDS as ReadonlySet<string>,
  PURPOSE: PURPOSE as ReadonlySet<string>,
  SAYS_WHICH: SAYS_WHICH as ReadonlySet<string>,
  ENGLISH_FREE_OF: ENGLISH_FREE_OF as ReadonlyMap<string, string>,
  NOT_JOINED: NOT_JOINED as ReadonlySet<string>,
  REMOVABLE_WORDS: REMOVABLE_WORDS as ReadonlySet<string>,
  BRANDS: BRANDS as readonly string[],
  IRREGULAR_PLURALS,
  UNIT_SHORT_FORMS: UNIT_SHORT_FORMS as ReadonlyMap<string, string>,
};

/** `UnitDefinitions.canonical`. */
export function canonicalUnit(unit: string): string {
  const lower = unit.toLowerCase().trim();
  return UNIT_SHORT_FORMS.get(lower) ?? lower;
}
