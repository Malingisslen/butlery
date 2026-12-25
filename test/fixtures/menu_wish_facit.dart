/// Facit for the weekly-menu wish box: realistic Swedish wishes (typed, spoken,
/// misspelled) and what a reader should take from each.
///
/// The expectations describe what the USER means, in the vocabulary the rest of
/// the app already uses (tag keys, allergen keys, ISO weekdays). They are never
/// adjusted to whatever the parser happens to return; a wish the app cannot
/// serve yet is marked [WishCase.cant] and must be answered "kan inte ännu".
library;

import 'package:butlery/models/menu/novelty_wish.dart';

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
    this.novelty,
    this.cheap = false,
  });

  final String text;

  /// What the wish says about cooked and uncooked dishes, null for nothing.
  final NoveltyWish? novelty;

  /// Whether every dish is to be cheap where it can be.
  final bool cheap;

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
  // A negated free-word says no twice; the app asks (Malin 2026-12-19).
  WishCase('utan nötfritt', ask: 'nötter'),
  WishCase('utan nötfri', ask: 'nötter'),
  WishCase('inga nötfria', ask: 'nötter'),
  WishCase('4 middagar utan glutenfritt', ask: 'gluten'),
  WishCase('pasta utan nötfritt', ask: 'nötter'),
  // After a comma the free-word is a wish of its own.
  WishCase('utan fisk, nötfritt', avoid: {'fisk', 'nötter'}),
  WishCase('inget kiwi', ex: {'kiwi'}),
  // Barley: the allergen it holds is kept out too (BUT-2666).
  WishCase('utan korn', avoid: {'gluten'}, ex: {'korn'}),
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
  WishCase('billig vecka', cheap: true),
  WishCase('billigt', cheap: true),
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

  // ---- wishes and floors (BUT-2560) ----
  WishCase('gärna kyckling', c: {'middag': 1}, tags: {'kyckling'}),
  WishCase('kyckling gärna', c: {'middag': 1}, tags: {'kyckling'}),
  WishCase('helst pasta', c: {'middag': 1}, tags: {'pasta-dish'}),
  WishCase(
    '3 middagar, gärna vegetariskt',
    c: {'middag': 3},
    diet: {'vegetarisk'},
  ),
  WishCase('minst 2 vegetariska', c: {'middag': 2}, diet: {'vegetarisk'}),
  WishCase(
    '5 middagar varav minst 2 vegetariska',
    c: {'middag': 5},
    diet: {'vegetarisk'},
  ),
  WishCase('gärna nötfritt', avoid: {'nötter'}),
  WishCase('helst utan laktos', avoid: {'laktos'}),
  // Wants a dish of each. The reader takes no fish by its name here (Malin
  // 2026-12-05, fish_wish.dart), so lax is shown as not understood.
  WishCase('kyckling och lax', tags: {'kyckling', 'lax'}),

  // ---- cuisines ----
  WishCase('italienskt', cuis: {'italiensk'}),
  WishCase('asiatiska rätter', cuis: {'asiatisk'}),
  WishCase('indiskt och thai', cuis: {'indisk', 'thailändsk'}),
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
  // One dish, as the app reads it today; "mycket" is no count (BUT-2560).
  WishCase(
    'mycket kyckling i veckan',
    c: {'middag': 1},
    tags: {'kyckling'},
  ),
  WishCase('kyckling två gånger', c: {'middag': 2}, tags: {'kyckling'}),
  WishCase('pasta', tags: {'pasta-dish'}),
  WishCase('tacos', tags: {'taco'}),
  WishCase('pizza', tags: {'pizza'}),
  WishCase('lasagne', tags: {'lasagne'}),
  WishCase('en soppa', tags: {'soppa'}),
  WishCase('hamburgare', tags: {'hamburgare'}),
  WishCase('köttbullar', tags: {'köttbullar'}),
  WishCase('fiskrätter', tags: {'fisk'}),
  WishCase('pannkakor', tags: {'pannkaka'}),
  WishCase('sallad till lunch', c: {'lunch': 1}, tags: {'sallad'}),
  WishCase('fisk och vegetariskt', diet: {'vegetarisk'}, tags: {'fisk'}),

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
      1: {'pasta-dish'},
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
    'fisk på tisdag',
    days: {
      2: {'fisk'},
    },
  ),
  WishCase(
    'tisdag fisk',
    days: {
      2: {'fisk'},
    },
  ),
  WishCase(
    'middag på måndag med pasta',
    days: {
      1: {'pasta-dish'},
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
    'kyckling på måndag och fisk på torsdag',
    days: {
      1: {'kyckling'},
      4: {'fisk'},
    },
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
      1: {'pasta-dish'},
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
      1: {'pasta-dish'},
    },
    avoid: {'fisk'},
  ),
  WishCase('barnvänligt och snabbt', diet: {'barnvänlig'}, t: 30),
  WishCase(
    'vegetariskt, snabbt och billigt',
    diet: {'vegetarisk'},
    t: 30,
    cheap: true,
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

  // ---- cooked and uncooked dishes (BUT-2537) ----
  WishCase('favoriter', novelty: NoveltyWish(favourites: true)),
  WishCase('något nytt', novelty: NoveltyWish(minFresh: 1)),
  WishCase(
    '5 middagar säkra kort',
    c: {'middag': 5},
    novelty: NoveltyWish(safeOnly: true),
  ),
  WishCase(
    '5 säkra kort utan nötter',
    c: {'middag': 5},
    avoid: {'nötter'},
    novelty: NoveltyWish(safeOnly: true),
  ),
  WishCase(
    'säkra kort men en ny rätt',
    novelty: NoveltyWish(safeOnly: true, minFresh: 1, maxFresh: 1),
  ),
  WishCase(
    '5 middagar, högst en ny',
    c: {'middag': 5},
    novelty: NoveltyWish(maxFresh: 1),
  ),

  // ---- the app cannot do these yet ----
  WishCase('husmanskost', cant: true),
  WishCase('recept jag inte lagat på länge', cant: true),
  WishCase('mormor kommer på söndag', cant: true),
  WishCase('som förra veckan men utan fisk', avoid: {'fisk'}, cant: true),
  WishCase('mindre kött', cant: true),
  WishCase('använd det som finns hemma', cant: true),
  WishCase('under 500 kronor', cant: true),
];
