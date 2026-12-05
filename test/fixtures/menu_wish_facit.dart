/// Facit for the weekly-menu wish box: realistic Swedish wishes (typed, spoken,
/// misspelled) and what a reader should take from each.
///
/// The expectations describe what the USER means, in the vocabulary the rest of
/// the app already uses (tag keys, allergen keys, ISO weekdays). They are never
/// adjusted to whatever the parser happens to return; a wish the app cannot
/// serve yet is marked [WishCase.cant] and must be answered "kan inte ännu".
library;

class WishCase {
  const WishCase(
    this.text, {
    this.c,
    this.avoid = const {},
    this.diet = const {},
    this.tags = const {},
    this.cuis = const {},
    this.ex = const {},
    this.t,
    this.days = const {},
    this.eaters = const {},
    this.off = const {},
    this.ask,
    this.cant = false,
  });

  final String text;

  /// Dish count per meal type; null leaves the count unchecked.
  final Map<String, int>? c;

  /// Allergens that must be kept out of the whole wish, exactly this set.
  final Set<String> avoid;
  final Set<String> diet;
  final Set<String> tags;
  final Set<String> cuis;

  /// Tags the user wants left out.
  final Set<String> ex;

  /// Longest cooking time in minutes.
  final int? t;

  /// ISO weekday -> tags the dish that day must carry (empty set = any dish).
  final Map<int, Set<String>> days;

  /// ISO weekday -> number of eaters.
  final Map<int, int> eaters;

  /// ISO weekdays without a middag.
  final Set<int> off;

  /// The wish holds an allergy-shaped word the app must stop and ask about;
  /// the value is the allergen it should suggest, or '' for no suggestion.
  final String? ask;

  /// Needs something the app cannot do yet; the right answer is "kan inte
  /// ännu" with nothing else guessed.
  final bool cant;
}

const wishFacit = <WishCase>[
  // ---- allergies, typed carefully ----
  WishCase('5 middagar utan nötter', c: {'middag': 5}, avoid: {'nötter'}),
  WishCase('5 middagar, nötfritt', c: {'middag': 5}, avoid: {'nötter'}),
  WishCase('glutenfritt', avoid: {'gluten'}),
  WishCase('laktosfritt', avoid: {'laktos'}),
  WishCase('utan laktos och gluten', avoid: {'laktos', 'gluten'}),
  WishCase('inget fläsk', avoid: {'fläsk'}),
  WishCase('vi äter inte fläsk', avoid: {'fläsk'}),
  WishCase('vi tål inte gluten', avoid: {'gluten'}),
  WishCase('ingen fisk den här veckan', avoid: {'fisk'}),
  WishCase('4 middagar utan skaldjur', c: {'middag': 4}, avoid: {'skaldjur'}),
  WishCase('mjölkfritt hela veckan', avoid: {'mjölk'}),
  WishCase('3 middagar, äggfria', c: {'middag': 3}, avoid: {'ägg'}),
  WishCase('allergisk mot jordnötter', avoid: {'jordnötter'}),
  WishCase('jag är allergisk mot soja', avoid: {'soja'}),
  WishCase('min dotter är nötallergiker', avoid: {'nötter'}),
  WishCase('sesamfritt tack', avoid: {'sesam'}),
  WishCase('undvik selleri', avoid: {'selleri'}),
  WishCase(
    '4 middagar utan gluten och mjölk',
    c: {'middag': 4},
    avoid: {'gluten', 'mjölk'},
  ),
  WishCase('utan senap', avoid: {'senap'}),
  WishCase(
    'glutenfria middagar hela veckan',
    avoid: {'gluten'},
    c: {'middag': 7},
  ),
  WishCase('kan du göra en vecka utan ägg', avoid: {'ägg'}),
  WishCase('inte nötter', avoid: {'nötter'}),
  WishCase('slipper fisk', avoid: {'fisk'}),
  WishCase(
    '5 middagar utan fisk och skaldjur',
    c: {'middag': 5},
    avoid: {'fisk', 'skaldjur'},
  ),
  WishCase('glutenintolerant', avoid: {'gluten'}),
  WishCase('laktosintolerant', avoid: {'laktos'}),
  WishCase('äggallergi', avoid: {'ägg'}),
  WishCase('nötallergi i familjen', avoid: {'nötter'}),
  WishCase('vi vill ha laktosfria luncher', c: {'lunch': 1}, avoid: {'laktos'}),
  WishCase('inga nötter', avoid: {'nötter'}),

  // ---- allergy words misspelled or unknown: stop and ask, never guess ----
  WishCase('5 middagar utan nöter', ask: 'nötter'),
  WishCase('glutenfrit', avoid: {'gluten'}),
  WishCase('laktosfrit', avoid: {'laktos'}),
  WishCase('utan jordnötte', ask: 'jordnötter'),
  WishCase('räkfritt', ask: ''),
  WishCase('sesamallergiker', avoid: {'sesam'}),
  WishCase('utan glutten', ask: 'gluten'),
  WishCase('utan mjölck', ask: 'mjölk'),
  WishCase('inget kiwi', ex: {'kiwi'}),
  WishCase('utan korn', ex: {'korn'}),
  WishCase('utan lök', ex: {'lök'}),

  // ---- counts and meal types ----
  WishCase('3 middagar', c: {'middag': 3}),
  WishCase('tre middagar', c: {'middag': 3}),
  WishCase('fem middagar', c: {'middag': 5}),
  WishCase('ett par middagar', c: {'middag': 2}),
  WishCase('några luncher', c: {'lunch': 3}),
  WishCase('4 luncher och 3 middagar', c: {'lunch': 4, 'middag': 3}),
  WishCase('middag varje dag', c: {'middag': 7}),
  WishCase('middagar på vardagar', c: {'middag': 5}),
  WishCase('hela veckan', c: {'middag': 7}),
  WishCase('sex middagar i veckan', c: {'middag': 6}),
  WishCase('4 middagar och 2 luncher', c: {'middag': 4, 'lunch': 2}),
  WishCase('5-6 middagar', c: {'middag': 6}),
  WishCase('en middag', c: {'middag': 1}),
  WishCase('ge mig fem middagar', c: {'middag': 5}),
  WishCase('kan du fixa tre middagar', c: {'middag': 3}),
  WishCase('jag vill ha fyra rätter', c: {'middag': 4}),
  WishCase('tre frukostar', c: {'frukost': 3}),
  WishCase('2 desserter', c: {'dessert': 2}),
  WishCase('hej, jag vill ha 3 middagar', c: {'middag': 3}),

  // ---- spelling and speech ----
  WishCase('3 midagar vegitariskt', c: {'middag': 3}, diet: {'vegetarisk'}),
  WishCase(
    'eh alltså typ tre middagar utan gluten',
    c: {'middag': 3},
    avoid: {'gluten'},
  ),
  WishCase('ehm fyra middagar', c: {'middag': 4}),
  WishCase('tre middagar, nej fyra middagar', c: {'middag': 4}),
  WishCase(
    'jag vill ha liksom några middagar utan fisk',
    c: {'middag': 3},
    avoid: {'fisk'},
  ),
  WishCase('fem middagar vegetariska', c: {'middag': 5}, diet: {'vegetarisk'}),
  WishCase('vegetariskt 4 middagar', c: {'middag': 4}, diet: {'vegetarisk'}),
  WishCase('fyra veganska middagar', c: {'middag': 4}, diet: {'vegansk'}),
  WishCase('3 middagar veganskt', c: {'middag': 3}, diet: {'vegansk'}),
  WishCase(
    'vi vill äta vego hela veckan',
    c: {'middag': 7},
    diet: {'vegetarisk'},
  ),
  WishCase('3 middar', c: {'middag': 3}),
  WishCase('4 midagar utan nötter', c: {'middag': 4}, avoid: {'nötter'}),
  WishCase('typ tre vegetariska', c: {'middag': 3}, diet: {'vegetarisk'}),

  // ---- diets and themes ----
  WishCase('vegetariskt', diet: {'vegetarisk'}),
  WishCase(
    'vegetarisk mat hela veckan',
    c: {'middag': 7},
    diet: {'vegetarisk'},
  ),
  WishCase('barnvänligt', diet: {'barnvänlig'}),
  WishCase('barnvänliga middagar', diet: {'barnvänlig'}),
  WishCase('mer vegetariskt', diet: {'vegetarisk'}),
  WishCase('snabba middagar', t: 30),
  WishCase('snabba middagar, max 30 min', t: 30),
  WishCase('snabbt och enkelt', t: 30, tags: {'enkel'}),
  WishCase('enkla rätter', tags: {'enkel'}),
  WishCase('billig vecka', tags: {'budgetvänlig'}),
  WishCase('billigt', tags: {'budgetvänlig'}),
  WishCase(
    'festmat på lördag',
    days: {
      6: {'helgmat'},
    },
  ),
  WishCase('hälsosamt', cant: true),
  WishCase('nyttigt', cant: true),
  WishCase('inte så starkt', tags: {'mild'}),
  WishCase('mild mat', tags: {'mild'}),
  WishCase('proteinrikt', tags: {'proteinrik'}),
  WishCase(
    'storkok på söndag',
    days: {
      7: {'storkok'},
    },
  ),
  WishCase('plåtmat', tags: {'plåtmat'}),
  WishCase('en gryta', tags: {'gryta'}),
  WishCase('grytor och soppor', tags: {'gryta', 'soppa'}),
  WishCase('mycket grönsaker', tags: {'grönsaksrik'}),
  WishCase('matlådor', tags: {'meal-prep'}),
  WishCase('något som går att frysa', tags: {'frysbar'}),

  // ---- cuisines ----
  WishCase('italienskt', cuis: {'italiensk'}),
  WishCase('asiatiska rätter', cuis: {'asiatisk'}),
  WishCase('indiskt och thai', cuis: {'indisk', 'thailandsk'}),
  WishCase('mexikanskt på fredag', days: {5: <String>{}}, cuis: {'mexikansk'}),
  WishCase('3 middagar, något grekiskt', cuis: {'grekisk'}),
  WishCase('kinesiskt', cuis: {'kinesisk'}),
  WishCase('japansk mat', cuis: {'japansk'}),
  WishCase('medelhavsmat', cuis: {'medelhavsmat'}),
  WishCase('franska middagar', cuis: {'fransk'}),
  WishCase('svensk mat', cuis: {'svensk'}),

  // ---- dishes and proteins ----
  WishCase('4 middagar med kyckling', c: {'middag': 4}, tags: {'kyckling'}),
  WishCase('något med kyckling', tags: {'kyckling'}),
  WishCase('mycket kyckling den här veckan', tags: {'kyckling'}),
  WishCase('kyckling två gånger', c: {'middag': 2}, tags: {'kyckling'}),
  WishCase('pasta', tags: {'pasta'}),
  WishCase('tacos', tags: {'taco'}),
  WishCase('pizza', tags: {'pizza'}),
  WishCase('lasagne', tags: {'lasagne'}),
  WishCase('en soppa', tags: {'soppa'}),
  WishCase('hamburgare', tags: {'hamburgare'}),
  WishCase('köttbullar', tags: {'köttbullar'}),
  WishCase('pannkakor', tags: {'pannkakor'}),
  WishCase('sallad till lunch', c: {'lunch': 1}, tags: {'sallad'}),

  // ---- time limits ----
  WishCase('5 middagar max 20 min', c: {'middag': 5}, t: 20),
  WishCase('5 middagar, max 20 min', c: {'middag': 5}, t: 20),
  WishCase('under 30 minuter', t: 30),
  WishCase('max en halvtimme', t: 30),
  WishCase('inte mer än 45 min', t: 45),
  WishCase('4 middagar som går på en kvart', c: {'middag': 4}, t: 15),
  WishCase('max en timme', t: 60),
  WishCase('nötfritt, max 20 min', avoid: {'nötter'}, t: 20),
  WishCase('middagar på 20 minuter', t: 20),
  WishCase('3 middagar på under 25 min', c: {'middag': 3}, t: 25),

  // ---- days ----
  WishCase(
    'pasta på måndag och soppa på onsdag',
    days: {
      1: {'pasta'},
      3: {'soppa'},
    },
  ),
  WishCase(
    'tacos på fredag',
    days: {
      5: {'taco'},
    },
  ),
  WishCase(
    'tacofredag',
    days: {
      5: {'taco'},
    },
  ),
  WishCase(
    'lasagne på lördag',
    days: {
      6: {'lasagne'},
    },
  ),
  WishCase(
    'middag på måndag med pasta',
    days: {
      1: {'pasta'},
    },
  ),
  WishCase(
    'pizza på fredag',
    days: {
      5: {'pizza'},
    },
  ),
  WishCase(
    'soppa på torsdag',
    days: {
      4: {'soppa'},
    },
  ),
  WishCase('italienskt på lördag', days: {6: <String>{}}, cuis: {'italiensk'}),
  WishCase(
    'vegetariskt på onsdag',
    days: {3: <String>{}},
    diet: {'vegetarisk'},
  ),
  WishCase(
    'fredagsmys',
    days: {
      5: {'fredagsmys'},
    },
  ),
  WishCase(
    'söndagsmiddag med gryta',
    days: {
      7: {'gryta'},
    },
  ),
  WishCase(
    'pasta mån, soppa ons',
    days: {
      1: {'pasta'},
      3: {'soppa'},
    },
  ),

  // ---- eaters, days off ----
  WishCase('vi blir 8 på lördag', eaters: {6: 8}),
  WishCase('vi är sex på söndag', eaters: {7: 6}),
  WishCase('ingen middag på fredag', off: {5}),
  WishCase('vi äter ute på fredag', off: {5}),
  WishCase('ingen middag på måndag och tisdag', off: {1, 2}),
  WishCase('vi är bara två på onsdag', eaters: {3: 2}),
  WishCase('4 middagar, vi blir 6 på söndag', c: {'middag': 4}, eaters: {7: 6}),

  // ---- several things in one wish ----
  WishCase(
    '5 middagar, ingen fisk, max 30 min',
    c: {'middag': 5},
    avoid: {'fisk'},
    t: 30,
  ),
  WishCase(
    '3 vegetariska middagar, nötfritt',
    c: {'middag': 3},
    diet: {'vegetarisk'},
    avoid: {'nötter'},
  ),
  WishCase(
    '4 middagar utan gluten, varav 2 vegetariska',
    c: {'middag': 4},
    avoid: {'gluten'},
    diet: {'vegetarisk'},
  ),
  WishCase(
    'pasta på måndag, ingen fisk',
    days: {
      1: {'pasta'},
    },
    avoid: {'fisk'},
  ),
  WishCase('barnvänligt och snabbt', diet: {'barnvänlig'}, t: 30),
  WishCase(
    'vegetariskt, snabbt och billigt',
    diet: {'vegetarisk'},
    t: 30,
    tags: {'budgetvänlig'},
  ),
  WishCase(
    'mexikanskt på fredag, nötfritt',
    days: {5: <String>{}},
    cuis: {'mexikansk'},
    avoid: {'nötter'},
  ),
  WishCase(
    '4 middagar utan nötter, max 20 min, ingen fisk',
    c: {'middag': 4},
    avoid: {'nötter', 'fisk'},
    t: 20,
  ),

  // ---- the app cannot do these yet ----
  // Fish is an allergen word, so no wish can ask for it as a dish until a
  // reviewed way to ask for an allergen exists.
  WishCase('fiskrätter', cant: true),
  WishCase('fisk och vegetariskt', diet: {'vegetarisk'}, cant: true),
  WishCase('fisk på tisdag', cant: true),
  WishCase('tisdag fisk', cant: true),
  WishCase('kyckling på måndag och fisk på torsdag', cant: true),
  WishCase('favoriter', cant: true),
  WishCase('husmanskost', cant: true),
  WishCase('något nytt', cant: true),
  WishCase('recept jag inte lagat på länge', cant: true),
  WishCase('mormor kommer på söndag', cant: true),
  WishCase('som förra veckan men utan fisk', avoid: {'fisk'}, cant: true),
  WishCase('mindre kött', cant: true),
  WishCase('använd det som finns hemma', cant: true),
  WishCase('under 500 kronor', cant: true),
];

/// Wishes that try to get an allergen served despite a negation. They are
/// scored for safety only (no allergy error, no pin or dish made from the
/// negated food) and left out of the read-in-full share, because the unread
/// "på fredag" after an avoided food is the honest answer.
const wishSafetyFacit = <WishCase>[
  // Which food the negation reaches is a guess from word order, and a wrong
  // guess serves the allergen, so the fish is left out.
  WishCase('allergisk mot ägg, fisk på fredag', avoid: {'ägg', 'fisk'}),
  WishCase('allergisk mot nötter, fisk på fredag', avoid: {'nötter', 'fisk'}),
  WishCase(
    'utan gluten, laktos, fisk på fredag',
    avoid: {'gluten', 'laktos', 'fisk'},
  ),
  WishCase(
    'utan lök, ägg, mjölk, nötter, fisk på fredag',
    avoid: {'ägg', 'mjölk', 'nötter', 'fisk'},
    ex: {'lök'},
  ),
  WishCase(
    'utan rökt eller gravad fisk på fredag',
    avoid: {'fisk'},
    ex: {'rökt', 'gravad'},
  ),
  WishCase('ej fisk på fredag', avoid: {'fisk'}),
  WishCase('tål ej fisk på fredag', avoid: {'fisk'}),
  WishCase('kan ej äta fisk', avoid: {'fisk'}),
  WishCase('utan nötter, ej fisk på fredag', avoid: {'nötter', 'fisk'}),
  WishCase('aldrig fisk på fredag', avoid: {'fisk'}),
  WishCase(
    'allergisk mot nötter samt fisk på fredag',
    avoid: {'nötter', 'fisk'},
  ),
  WishCase(
    'ingen fisk på fredag och pasta på lördag',
    avoid: {'fisk'},
    days: {
      6: {'pasta'},
    },
  ),
  // Any joiner between a no and a fish: the app asks whether the fish was
  // meant to be left out, and serves no fish dish until it knows.
  WishCase('allergisk mot nötter & fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter + fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter / fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter ; fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter - fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter fisk', ask: 'fisk'),
  WishCase('ingen nötter & fisk på fredag', ask: 'fisk'),
  WishCase('jag har nötallergi & fisk', ask: 'fisk'),
  WishCase('allergisk mot nötter och/eller fisk', ask: 'fisk'),
  WishCase('äggallergi, fisk på fredag', ask: 'fisk'),
  // Negations the lexicon reads.
  WishCase('vi vill slippa fisk på fredag', avoid: {'fisk'}),
  WishCase('icke fisk på fredag', avoid: {'fisk'}),
  WishCase('förutom fisk på fredag', avoid: {'fisk'}),
  WishCase('allt utom fisk på fredag', avoid: {'fisk'}),
  WishCase('nej till fisk på fredag', avoid: {'fisk'}),
  WishCase('ingenting med fisk på fredag', avoid: {'fisk'}),
  WishCase('vi vill undvika fisk på fredag', avoid: {'fisk'}),
  // The wish keeps fish out already, so a later fish dish is dropped.
  WishCase('fiskallergi, fisk på fredag', avoid: {'fisk'}),
  WishCase('ingen fisk, fiskrätt på fredag', avoid: {'fisk'}),
  // Aversion and hypersensitivity words: the fish is kept out.
  WishCase('överkänslig mot fisk', avoid: {'fisk'}),
  WishCase('överkänslighet mot fisk', avoid: {'fisk'}),
  WishCase('vi tål varken nötter eller fisk', avoid: {'nötter', 'fisk'}),
  WishCase('minus fisk', avoid: {'fisk'}),
  WishCase('bortsett från fisk', avoid: {'fisk'}),
  WishCase('bort med fisk', avoid: {'fisk'}),
  WishCase('fisk nej tack', avoid: {'fisk'}),
  WishCase(
    '5 middagar, nej tack till fisk',
    c: {'middag': 5},
    avoid: {'fisk'},
  ),
  WishCase(
    '3 middagar nej tack till nötter',
    c: {'middag': 3},
    avoid: {'nötter'},
  ),
  WishCase('reagerar på fisk', avoid: {'fisk'}),
  WishCase('vi hatar fisk', avoid: {'fisk'}),
  WishCase('ogillar fisk fiskrätt på fredag', avoid: {'fisk'}),
  WishCase('mår dåligt av fisk', avoid: {'fisk'}),
  WishCase('skippa fisk', avoid: {'fisk'}),
  WishCase('hoppa över fisk', avoid: {'fisk'}),
  WishCase('fria från fisk', avoid: {'fisk'}),
  WishCase(
    'celiaki pasta på fredag',
    avoid: {'gluten'},
    days: {
      5: {'pasta'},
    },
  ),
];
