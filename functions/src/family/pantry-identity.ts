/**
 * Hushållet del 4: a port of the app's "is this the same ingredient?" for
 * `mergeOwnPantryIntoHousehold`, which must join a pantry row to the household
 * row the app's check-off would add to.
 *
 * The sources are `IngredientIdentity` (lib/services/ingredients/
 * ingredient_identity.dart), `FreeFromMarks` (ported in `free-from-marks.ts`) and `ProductMarks` beside it, the word lists it reads (`PreparationWords`,
 * `GroceryBrands`, `SwedishPluralization.normalizeToSingular`,
 * `SwedishCharacterNormalizer`) and `UnitDefinitions.canonical`. A change to
 * any of them changes which rows the merge joins, so change this file with
 * it; `pantry-identity.test.ts` holds vectors produced by the Dart code and
 * compares the word lists here with the Dart sources.
 */

import {
  ANY_SORT, ENGLISH_FREE_OF, JOINED_FOODS, LETTER_FREE_FROM, MARK_WORDS, NOT_LETTER_CODES,
  PLANT_BRANDS, PURPOSE, REMOVABLE_WORDS, SAID_AFTER_M, SAYS_WHICH, freeFromMarks,
} from "./free-from-marks";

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
  "smoked", "dried", "crushed", "salted", "unsalted", "sweetened", "unsweetened",
  "marinated", "cooked", "boiled", "fried", "grilled", "roasted", "baked", "ground",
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
  ["sticks", "stick"], ["cloves", "clove"], ["cans", "can"], ["tins", "tin"],
  ["pinches", "pinch"], ["packages", "package"], ["packets", "packet"], ["packs", "pack"],
  ["bags", "bag"], ["jars", "jar"], ["bottles", "bottle"], ["bunches", "bunch"],
  ["cubes", "cube"], ["stalks", "stalk"], ["heads", "head"], ["handfuls", "handful"],
  ["servings", "serving"],
]);

/** The word lists above, for the test that compares them with the Dart ones. */
export const LISTS = {
  PRODUCT_STATES: PRODUCT_STATES as ReadonlySet<string>,
  COLOUR_STEMS: COLOUR_STEMS as ReadonlyMap<string, string>,
  SAME_PRODUCT: SAME_PRODUCT as ReadonlyMap<string, string>,
  MARK_WORDS: MARK_WORDS as ReadonlyMap<string, string>,
  LETTER_FREE_FROM: LETTER_FREE_FROM as ReadonlyMap<string, string>,
  NOT_LETTER_CODES: NOT_LETTER_CODES as ReadonlySet<string>,
  JOINED_FOODS: JOINED_FOODS as ReadonlySet<string>,
  SAID_AFTER_M: SAID_AFTER_M as ReadonlySet<string>,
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
