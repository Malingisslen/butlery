/**
 * Hushållet del 4: a port of the app's "is this the same ingredient?" for
 * `mergeOwnPantryIntoHousehold`, which must join a pantry row to the household
 * row the app's check-off would add to.
 *
 * The sources are `IngredientIdentity` (lib/services/ingredients/
 * ingredient_identity.dart), `FreeFromMarks` beside it, the word lists it reads (`PreparationWords`,
 * `GroceryBrands`, `SwedishPluralization.normalizeToSingular`,
 * `SwedishCharacterNormalizer`) and `UnitDefinitions.canonical`. A change to
 * any of them changes which rows the merge joins, so change this file with
 * it; `pantry-identity.test.ts` holds vectors produced by the Dart code and
 * compares the word lists here with the Dart sources.
 */

const PRODUCT_STATES = new Set([
  "rökt", "rökta", "rökte",
  "torkad", "torkat", "torkade",
  "frystorkad", "frystorkat", "frystorkade",
  "krossad", "krossat", "krossade",
  "passerad", "passerat", "passerade",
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
  ["gullok", "lok"],
  ["matlok", "lok"],
  ["svartpeppar", "peppar"],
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
  ["vegan", "vegansk"],
  ["vegansk", "vegansk"],
  ["veganskt", "vegansk"],
  ["veganska", "vegansk"],
  ["vegetarisk", "vegetarisk"],
  ["vegetariskt", "vegetarisk"],
  ["vegetariska", "vegetarisk"],
  ["vegetabilisk", "vegetabilisk"],
  ["vegetabiliskt", "vegetabilisk"],
  ["vegetabiliska", "vegetabilisk"],
  ["vego", "vego"],
  ["lf", "laktosfri"],
  ["gf", "glutenfri"],
  ["alpro", "alpro"],
  ["valio", "valio"],
]);

const ANY_SORT = new Set(["valfri", "valfritt", "valfria"]);

const PURPOSE = new Set(["till", "för"]);

const SAYS_WHICH = new Set([
  "gluten",
  "laktos",
  "låglaktos",
  "laktosreducerad",
  "mjölk",
  "mjölkprotein",
  "mejeri",
  "ägg",
  "nöt",
  "nötter",
  "jordnöt",
  "jordnötter",
  "hasselnötter",
  "valnötter",
  "vete",
  "råg",
  "korn",
  "sesam",
  "fisk",
  "skaldjur",
  "selleri",
  "senap",
  "lupin",
  "quorn",
  "tofu",
  "oatly",
  "planti",
  "violife",
  "naturli",
  "soy",
  "oat",
  "almond",
  "coconut",
]);

const ENGLISH_FREE_OF = new Map<string, string>([
  ["lactose", "laktos"],
  ["dairy", "mejeri"],
  ["milk", "mjölk"],
  ["egg", "ägg"],
  ["nut", "nöt"],
  ["soy", "soja"],
  ["sugar", "socker"],
]);

const PLANT = /^(?:soja|havre|mandel|kokos|cashew|hampa|vego|växt|ärt(?!stor)|ris(?:$|dryck|mjöl|grädd|yoghurt|nudl|pasta))/;
const EDGES = /^[^a-zåäöéü0-9]+|[^a-zåäöéü0-9]+$/g;
const PARENTHETICAL = /\([^)]*\)/g;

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
  const text = name.toLowerCase().replace(/\s+/g, " ").trim()
    .replace(/(?<![a-zåäöéü])(?:fritt|fria|fri) från ([a-zåäöéü]+)/g, "$1fri")
    .replace(/(?<![a-zåäöéü])utan (gluten|laktos|mjölkprotein|mjölk|mejeriprodukter|mejeri|ägg|jordnötter|nötter|mandel|soja|vete|sesam|fisk|skaldjur)(?![a-zåäöéü])/g, "$1fri")
    .replace(/(?<![a-zåäöéü])(gluten|laktos|mjölkprotein|mjölk|mejeri|ägg|jordnöt|nöt|soja|vete)[ -](?:fritt|fria|fri)(?![a-zåäöéü])/g, "$1fri")
    .replace(/([a-z]+)[ -]free(?![a-zåäöéü])/g,
      (_, of: string) => `${ENGLISH_FREE_OF.get(of) ?? of}fri`)
    .replace(/(?<![a-zåäöéü])minus l(?![a-zåäöéü])/g, "laktosfri")
    .replace(/(?<![a-zåäöéü])plant[ -]?based/g, "växtbaserad")
    .replace(/(?<![a-zåäöéü])(?:ej|inte|icke) ([a-zåäöéü]+(?:fritt|fria|fri))(?![a-zåäöéü])/g, "ej$1");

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
  if (words.some((w) => PLANT.test(w))) marks.delete("alpro");
  return { words, marks: [...marks].sort() };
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
    freeFromMarks(name).marks.join(" ") === freeFromMarks(otherName).marks.join(" ");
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
  ANY_SORT: ANY_SORT as ReadonlySet<string>,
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
