// claude:large-file-ok — answer-key data, one case per line; splitting it would only scatter the table.
/// Hand-written recipe lines (not cookbook text) and what the nutrition
/// calculator must make of each. One or more per way a line can be written
/// that the reader had to learn, and several that must NOT count.
library;

import 'package:butlery/services/nutrition/nutrition_calculator.dart';

class ExpectedLine {
  final NutritionLineStatus status;
  final int? foodId;
  final double? grams;
  final bool optional;

  /// Checked only when set.
  final bool? minor;
  const ExpectedLine(
    this.status, {
    this.foodId,
    this.grams,
    this.optional = false,
    this.minor,
  });
}

class LineCase {
  final String line;
  final List<ExpectedLine> expected;

  /// Set when the app already split the line into amount, unit and name, so
  /// the reader's decision to trust that split is what is under test.
  final StructuredLine? structured;
  const LineCase(this.line, this.expected, {this.structured});
}

class StructuredLine {
  final num amount;
  final String? unit;
  final String name;
  const StructuredLine(this.amount, this.unit, this.name);
}

const _c = NutritionLineStatus.counted;
const _skip = NutritionLineStatus.skipped;
const _noMatch = NutritionLineStatus.noMatch;
const _noAmount = NutritionLineStatus.noAmount;
const _notIncl = NutritionLineStatus.notIncluded;
const _est = NutritionLineStatus.estimated;

/// Food ids are Livsmedelsverket's; grams worked out by hand from the unit
/// weights in `naring_matchning.json` (msk = 15 ml, tsk = 5 ml, krm = 1 ml).
const List<LineCase> nutritionLineFacit = [
  // "A + B" is two lines, both counted.
  LineCase('1½ msk potatismjöl + 2 msk vatten', [
    ExpectedLine(_c, foodId: 1946, grams: 15.75),
    ExpectedLine(_c, foodId: 1953, grams: 30),
  ]),
  LineCase('½ dl lättmajonnäs + ½ dl gräddfil', [
    ExpectedLine(_c, foodId: 53, grams: 47.5),
    ExpectedLine(_c, foodId: 1713, grams: 50),
  ]),
  LineCase('2 dl + 2 msk parmesan', [
    ExpectedLine(_c, foodId: 103, grams: 80),
    ExpectedLine(_c, foodId: 103, grams: 12),
  ]),
  // A label before a colon is not part of the ingredient.
  LineCase('Till salladen: 500 g kokt potatis', [
    ExpectedLine(_c, foodId: 5153, grams: 500),
  ]),
  // An amount inside the name.
  LineCase('(350 g) krusbär', [ExpectedLine(_c, foodId: 566, grams: 350)]),
  LineCase('(350 g) pancetta', [ExpectedLine(_noMatch)]),
  LineCase('medelstora nektariner (300 g)', [
    ExpectedLine(_c, foodId: 576, grams: 300),
  ]),
  LineCase('ansjovisfiléer à 125 g', [
    ExpectedLine(_c, foodId: 1265, grams: 125),
  ]),
  LineCase('2 burkar kidneybönor à 400 g', [
    ExpectedLine(_c, foodId: 877, grams: 800),
  ]),
  LineCase('drygt 9 dl vetemjöl', [ExpectedLine(_c, foodId: 1941, grams: 540)]),
  LineCase('ca 2 dl mjölk', [ExpectedLine(_c, foodId: 123, grams: 206)]),
  // Amount words.
  LineCase('knippa gräslök', [ExpectedLine(_c, foodId: 378, grams: 20)]),
  LineCase('1 knippa persilja', [ExpectedLine(_c, foodId: 352, grams: 50)]),
  LineCase('2 knippor persilja', [ExpectedLine(_c, foodId: 352, grams: 100)]),
  LineCase('saften av ½ citron', [ExpectedLine(_skip)]),
  LineCase('saften av 1/2 citron', [ExpectedLine(_skip)]),
  LineCase('saft av 2 färska citroner', [ExpectedLine(_skip)]),
  LineCase('ungefär 2 dl mjölk', [ExpectedLine(_c, foodId: 123, grams: 206)]),
  // The raw text says 3 dl but the split says 2 dl: the split wins, so a
  // line the app already parsed is not re-read from its text.
  LineCase(
    '3 dl mjölk',
    [ExpectedLine(_c, foodId: 123, grams: 206)],
    structured: StructuredLine(2, 'dl', 'mjölk'),
  ),
  // A container the recipe weighs: its stated weight is the amount.
  // A can holds the canned food.
  LineCase('1 burk tomater (400 g)', [
    ExpectedLine(_c, foodId: 422, grams: 400),
  ]),
  LineCase('2 burkar krossade tomater (à 400 g)', [
    ExpectedLine(_c, foodId: 422, grams: 800),
  ]),
  // The label weight includes the liquid poured off.
  LineCase('1 burk kikärtor (400 g), avrunna', [
    ExpectedLine(_c, foodId: 3815, grams: 240),
  ]),
  LineCase('1 burk kikärtor (230 g), avrunna', [
    ExpectedLine(_c, foodId: 3815, grams: 138),
  ]),
  LineCase('1 burk majs (300 g), avrunnen', [
    ExpectedLine(_c, foodId: 400, grams: 180),
  ]),
  // What follows the comma describes the food; "tärnat" names none.
  LineCase('100 g valnötter, grovt hackade', [
    ExpectedLine(_c, foodId: 1576, grams: 100),
  ]),
  LineCase('150 g bacon, tärnat', [
    ExpectedLine(_c, foodId: 1003, grams: 150),
  ]),
  LineCase('1 burk krossad ananas, ca 400 g helst inlagd i juice', [
    ExpectedLine(_c, foodId: 550, grams: 400),
  ]),
  // Two containers with one weight is ambiguous, so it is not guessed.
  LineCase('2 burkar tomater (400 g)', [
    ExpectedLine(_noAmount, foodId: 364),
  ]),
  // The food is what comes before "i", not the liquid it sits in.
  LineCase('1 burk drakfrukt i vatten (225 g)', [ExpectedLine(_noMatch)]),
  // Rows keyed on the whole name keep winning over the split at "i" / "på".
  LineCase('200 g kikärtor på burk', [
    ExpectedLine(_c, foodId: 3815, grams: 200),
  ]),
  LineCase('100 g tonfisk i olja', [
    ExpectedLine(_c, foodId: 1275, grams: 100),
  ]),
  // A range counts its midpoint.
  LineCase('1 1/2–2 dl vispgrädde', [
    ExpectedLine(_c, foodId: 1715, grams: 175),
  ]),
  LineCase('2 ½–3 dl siktat dinkelmjöl (150 g)', [
    ExpectedLine(_c, foodId: 6494, grams: 151.25),
  ]),
  // A decimal comma is a number, not a second ingredient.
  LineCase('1,5 dl mjölk', [ExpectedLine(_c, foodId: 123, grams: 154.5)]),
  LineCase(
    '1,5 dl mjölk',
    [ExpectedLine(_c, foodId: 123, grams: 154.5)],
    structured: StructuredLine(1.5, 'dl', 'mjölk'),
  ),
  LineCase('0,5 tsk salt', [ExpectedLine(_c, foodId: 1975, grams: 3)]),
  // A comma before a new amount starts a new ingredient; a note does not.
  LineCase('3 ägg, 2 dl socker', [
    ExpectedLine(_c, foodId: 1225, grams: 165),
    ExpectedLine(_c, foodId: 1892, grams: 170),
  ]),
  LineCase('2 dl mjölk, 1,5 dl grädde', [
    ExpectedLine(_c, foodId: 123, grams: 206),
    ExpectedLine(_c, foodId: 1715, grams: 150),
  ]),
  LineCase('500 g mjöl, 2 timmar', [
    ExpectedLine(_c, foodId: 1941, grams: 500),
  ]),
  // Marked by the recipe itself as left out or as the other choice.
  LineCase('(riven ost)', [ExpectedLine(_skip, optional: true)]),
  LineCase('eller 100 g skalade räkor', [ExpectedLine(_skip, optional: true)]),
  LineCase('(2 pressade vitlöksklyftor)', [
    ExpectedLine(_c, foodId: 371, grams: 10),
  ]),
  // Frying fat with no amount gets the approved usual amount.
  LineCase('solrosolja till stekning', [
    ExpectedLine(_est, foodId: 40, grams: 13.5),
  ]),
  // A line with no amount at all is listed under "Ingår inte", never counted
  // as missing, and a food that is not to-taste is not minor.
  LineCase('citronklyftor', [
    ExpectedLine(_notIncl, foodId: 559, minor: false),
  ]),
  LineCase('rivet skal av 1 lime', [ExpectedLine(_skip)]),
  LineCase('2 vitlöksklyftor', [ExpectedLine(_c, foodId: 371, grams: 10)]),
  // "Eller" counts the first alternative that can be counted.
  LineCase('2 vitlöksklyftor eller 1 tsk vitlökspulver', [
    ExpectedLine(_c, foodId: 371, grams: 10),
  ]),
  LineCase('1 dl mjölk eller vatten', [
    ExpectedLine(_c, foodId: 123, grams: 103),
  ]),
  LineCase('150 g guanciale eller bacon', [
    ExpectedLine(_c, foodId: 1003, grams: 150),
  ]),
  LineCase('hallon eller andra bär', [
    ExpectedLine(_notIncl, foodId: 523, minor: false),
  ]),
  // Optional lines add nothing.
  LineCase('2 msk smör till pensling', [
    ExpectedLine(_skip, optional: true),
  ]),
  LineCase('ev. 1 msk socker', [ExpectedLine(_skip, optional: true)]),
  // The recipe gives an amount even though the deriver cannot read it after
  // "eventuellt", so the line is left out silently, not listed.
  LineCase('eventuellt 1 msk socker', [
    ExpectedLine(_skip, optional: true),
  ]),
  // Names added to the list.
  LineCase('4 äggvitor', [ExpectedLine(_c, foodId: 1227, grams: 132)]),
  LineCase('200 g randigt fläsk', [ExpectedLine(_c, foodId: 991, grams: 200)]),
  LineCase('100 g kokt potatis med skal', [
    ExpectedLine(_c, foodId: 5153, grams: 100),
  ]),
  LineCase('2 msk mald mandel', [ExpectedLine(_c, foodId: 1575, grams: 19.5)]),
  LineCase('1 tsk vanillinsocker', [ExpectedLine(_c, foodId: 1892, grams: 4)]),
  LineCase('1 pkt vaniljsocker', [ExpectedLine(_c, foodId: 1892, grams: 8)]),
  LineCase('1 msk extra jungfruolivolja', [
    ExpectedLine(_c, foodId: 35, grams: 13.5),
  ]),
  LineCase('100 g vitt bröd', [ExpectedLine(_c, foodId: 202, grams: 100)]),
  // Lines the app already split into amount, unit and name still go through
  // the reader when their text shows one of its shapes.
  LineCase(
    '2 msk smör till pensling',
    [ExpectedLine(_skip, optional: true)],
    structured: StructuredLine(2, 'msk', 'smör till pensling'),
  ),
  LineCase(
    '150 g guanciale eller bacon',
    [ExpectedLine(_c, foodId: 1003, grams: 150)],
    structured: StructuredLine(150, 'g', 'guanciale eller bacon'),
  ),
  LineCase(
    'eller 100 g skalade räkor',
    [ExpectedLine(_skip, optional: true)],
    structured: StructuredLine(100, 'g', 'eller skalade räkor'),
  ),
  LineCase(
    '2-3 dl mjölk',
    [ExpectedLine(_c, foodId: 123, grams: 257.5)],
    structured: StructuredLine(2, 'dl', '-3 dl mjölk'),
  ),
  LineCase(
    '3 ägg, 2 dl socker',
    [
      ExpectedLine(_c, foodId: 1225, grams: 165),
      ExpectedLine(_c, foodId: 1892, grams: 170),
    ],
    structured: StructuredLine(3, 'st', 'ägg, 2 dl socker'),
  ),
  LineCase(
    '1½ msk potatismjöl + 2 msk vatten',
    [
      ExpectedLine(_c, foodId: 1946, grams: 15.75),
      ExpectedLine(_c, foodId: 1953, grams: 30),
    ],
    structured: StructuredLine(1.5, 'msk', 'potatismjöl + 2 msk vatten'),
  ),
  LineCase('rivet skal av 1 apelsin', [
    ExpectedLine(_c, foodId: 598, grams: 6),
  ]),
  LineCase('saft av 1 apelsin', [ExpectedLine(_c, foodId: 641, grams: 70)]),
  LineCase('½ knippa gräslök', [ExpectedLine(_c, foodId: 378, grams: 10)]),
  LineCase('1/2 knippa persilja', [ExpectedLine(_c, foodId: 352, grams: 25)]),
  // Lines that must not be counted from a guess.
  LineCase('1 dl blockchoklad', [ExpectedLine(_noAmount, foodId: 2054)]),
  LineCase('2 msk drakfrukt', [ExpectedLine(_noMatch)]),
  LineCase('3 dl vatten', [ExpectedLine(_c, foodId: 1953, grams: 300)]),
  LineCase('1 krm salt', [ExpectedLine(_c, foodId: 1975, grams: 1.2)]),
  LineCase('2 äpplen', [ExpectedLine(_c, foodId: 588, grams: 300)]),
];

class RecipeCase {
  final String title;
  final int portions;
  final List<String> lines;

  /// kcal per portion, worked out by hand: grams x kcal per 100 g from
  /// Livsmedelsverket's table, summed, divided by the portions.
  final double kcalPerPortion;
  const RecipeCase(this.title, this.portions, this.lines, this.kcalPerPortion);
}

const List<RecipeCase> nutritionRecipeFacit = [
  RecipeCase(
    'Pannkakor',
    4,
    ['3 dl vetemjöl', '6 dl mjölk', '3 ägg', '1 msk smör', '1 krm salt'],
    // 180 g vetemjöl 352, 618 g mjölk 60, 165 g ägg 136, 14,25 g smör 766
    (180 * 352 + 618 * 60 + 165 * 136 + 14.25 * 766) / 100 / 4,
  ),
  RecipeCase(
    'Äggröra',
    2,
    ['4 ägg', '1 dl mjölk', '1 msk smör', '1 krm salt'],
    // 220 g ägg 136, 103 g mjölk 60, 14,25 g smör 766
    (220 * 136 + 103 * 60 + 14.25 * 766) / 100 / 2,
  ),
  RecipeCase(
    'Pastasallad',
    4,
    ['4 dl pasta', '2 tomater', '1 msk olivolja', '1 vitlöksklyfta'],
    // 160 g pasta 358, 200 g tomat 18, 13,5 g olivolja 884, 5 g vitlök 128
    (160 * 358 + 200 * 18 + 13.5 * 884 + 5 * 128) / 100 / 4,
  ),
  RecipeCase(
    'Potatis med gräddfil',
    4,
    ['800 g potatis', '2 dl gräddfil', 'knippa gräslök'],
    // 800 g potatis 79, 200 g gräddfil 128, 20 g gräslök 28
    (800 * 79 + 200 * 128 + 20 * 28) / 100 / 4,
  ),
  RecipeCase(
    'Äppelkompott',
    4,
    ['6 äpplen', '1 dl socker', '1 tsk kanel'],
    // 900 g äpple 48, 85 g socker 405, 2 g kanel 255
    (900 * 48 + 85 * 405 + 2 * _cinnamonKcal) / 100 / 4,
  ),
  RecipeCase(
    'Potatismjölsröra',
    2,
    ['1½ msk potatismjöl + 2 msk vatten', '2 ägg'],
    // 15,75 g potatismjöl 346, 30 g vatten 0, 110 g ägg 136
    (15.75 * 346 + 110 * 136) / 100 / 2,
  ),
  // Written and counted by hand by a second agent from Livsmedelsverket's
  // table alone, without the app's matching file, so the app's own food picks
  // and weights are checked against an outside count.
  RecipeCase(
    'Äppelkaka',
    8,
    [
      '3 dl vetemjöl',
      '2 dl strösocker',
      '100 g smör eller margarin',
      '2 ägg',
      '2 tsk bakpulver',
      '3 äpplen, skivade',
      '1 tsk kanel',
      'en nypa salt',
    ],
    // 180 g Vetemjöl, 170 g Socker, 100 g Smör fett 80%, 110 g Ägg rått, 6 g Bakpulver, 450 g Äpple m. skal, 2.5 g Kanel
    (180 * 352 +
            170 * 405 +
            100 * 766 +
            110 * 136 +
            6 * 174 +
            450 * 48 +
            2.5 * 255) /
        100 /
        8,
  ),
  RecipeCase(
    'Havrekakor',
    20,
    [
      '3 dl havregryn',
      '1,5 dl vetemjöl',
      '100 g smör',
      '1 dl strösocker',
      '1 tsk bakpulver',
      '2 msk ljus sirap',
      '2 msk mjölk eller vatten',
      'en nypa salt',
    ],
    // 105 g Havregryn fullkorn, 90 g Vetemjöl, 100 g Smör fett 80%, 85 g Socker, 3 g Bakpulver, 40 g Ljus sirap, 31 g Mjölk fett 3% berikad
    (105 * 375 +
            90 * 352 +
            100 * 766 +
            85 * 405 +
            3 * 174 +
            40 * 323 +
            31 * 60) /
        100 /
        20,
  ),
  RecipeCase(
    'Blåbärsmuffins',
    12,
    [
      '4 dl vetemjöl',
      '2 dl strösocker',
      '2 tsk bakpulver',
      '1 ägg',
      '1,5 dl mjölk',
      '75 g smör, smält',
      '2 dl blåbär, frysta',
      '1 tsk vaniljsocker',
      'en nypa salt',
    ],
    // 240 g Vetemjöl, 170 g Socker, 6 g Bakpulver, 55 g Ägg rått, 155 g Mjölk fett 3% berikad, 75 g Smör fett 80%, 110 g Blåbär frysvara, 4 g Socker
    (240 * 352 +
            170 * 405 +
            6 * 174 +
            55 * 136 +
            155 * 60 +
            75 * 766 +
            110 * 43 +
            4 * 405) /
        100 /
        12,
  ),
  RecipeCase(
    'Matbröd',
    12,
    [
      '5 dl vatten',
      '25 g jäst',
      '1 tsk salt',
      '1 msk honung',
      '2 dl rågmjöl',
      '8 dl vetemjöl',
      '2 msk rapsolja',
    ],
    // 25 g Jäst färsk, 20 g Honung, 110 g Rågmjöl fullkorn, 480 g Vetemjöl, 27 g Rapsolja
    (25 * 110 + 20 * 332 + 110 * 325 + 480 * 352 + 27 * 884) / 100 / 12,
  ),
  RecipeCase(
    'Kycklinggryta med tomat',
    4,
    [
      '600 g kycklinglårfilé',
      '1 gul lök, finhackad',
      '2 vitlöksklyftor',
      '1 burk krossade tomater (400 g)',
      '2 dl matlagningsgrädde',
      '1 msk olja eller smör',
      '2 msk majsstärkelse + 2 msk vatten',
      'salt och peppar',
    ],
    // 600 g Kyckling lår rå u. skinn, 110 g Lök gul, 10 g Vitlök, 400 g Tomat krossad konserv. m. lag, 200 g Matlagningsgrädde fett 15%, 13.5 g Rapsolja, 18 g Majsstärkelse
    (600 * 114 +
            110 * 39 +
            10 * 128 +
            400 * 22 +
            200 * 162 +
            13.5 * 884 +
            18 * 362) /
        100 /
        4,
  ),
  RecipeCase(
    'Köttgryta',
    4,
    [
      '600 g grytbitar av nötkött',
      '2 gula lökar, hackade',
      '3 morötter, skivade',
      '2 msk tomatpuré',
      '1 buljongtärning',
      '4 dl vatten',
      '1 msk smör',
      '1 msk vetemjöl',
      'salt',
    ],
    // 600 g Nöt grytbitar rå, 220 g Lök gul, 240 g Morot, 30 g Tomatpuré konc. konserv., 10 g Köttbuljong pulver tärning, 14 g Smör fett 80%, 9 g Vetemjöl
    (600 * 145 +
            220 * 39 +
            240 * 36 +
            30 * 84 +
            10 * 128 +
            14 * 766 +
            9 * 352) /
        100 /
        4,
  ),
  RecipeCase(
    'Röd linsgryta',
    4,
    [
      '2 dl röda linser',
      '1 gul lök, hackad',
      '2 vitlöksklyftor',
      '1 burk krossade tomater (400 g)',
      '4 dl vatten',
      '1 msk rapsolja',
      '1 tsk spiskummin',
      'salt',
    ],
    // 170 g Linser torkade, 110 g Lök gul, 10 g Vitlök, 400 g Tomat krossad konserv. m. lag, 13.5 g Rapsolja, 2.5 g Spiskummin frö torkad
    (170 * 339 + 110 * 39 + 10 * 128 + 400 * 22 + 13.5 * 884 + 2.5 * 354) /
        100 /
        4,
  ),
  RecipeCase(
    'Korvgryta',
    4,
    [
      '400 g falukorv, i bitar',
      '1 röd paprika',
      '1 gul lök',
      '1 burk krossade tomater (400 g)',
      '2 dl crème fraiche',
      '1 msk rapsolja',
      'persilja till garnering',
      'salt och peppar',
    ],
    // 400 g Korv falukorv fett 19% kött 58%, 150 g Paprika röd, 110 g Lök gul, 400 g Tomat krossad konserv. m. lag, 200 g Crème fraiche fett 34%, 13.5 g Rapsolja
    (400 * 254 + 150 * 22 + 110 * 39 + 400 * 22 + 200 * 323 + 13.5 * 884) /
        100 /
        4,
  ),
  RecipeCase(
    'Ugnsbakad lax med dillsås',
    4,
    [
      '600 g laxfilé',
      'saften av 1 citron',
      '1 msk smör',
      '2 dl crème fraiche',
      '1 knippe dill, hackad',
      '1 tsk senap',
      'salt och peppar',
    ],
    // 600 g Lax odlad Norge fjordlax rå, 30 g Citronjuice färskpressad, 14 g Smör fett 80%, 200 g Crème fraiche fett 34%, 20 g Dill färsk, 5 g Senap svensk
    (600 * 210 + 30 * 29 + 14 * 766 + 200 * 323 + 20 * 58 + 5 * 173) / 100 / 4,
  ),
  RecipeCase(
    'Torskgratäng',
    4,
    [
      '600 g torskfilé',
      '3 dl mjölk',
      '2 msk smör + 2 msk vetemjöl',
      '1 dl riven ost',
      '1 dl ströbröd',
      '1 msk gräslök, hackad',
      'salt',
    ],
    // 600 g Torsk rå, 309 g Mjölk fett 3% berikad, 28 g Smör fett 80%, 18 g Vetemjöl, 40 g Ost hårdost fett 28%, 50 g Ströbröd malt hårt bröd fullkorn vete råg socker fibrer ca 5%, 3 g Gräslök
    (600 * 78 + 309 * 60 + 28 * 766 + 18 * 352 + 40 * 358 + 50 * 402 + 3 * 28) /
        100 /
        4,
  ),
  RecipeCase(
    'Stekt strömming',
    4,
    [
      '500 g strömmingsfilé',
      '1 dl vetemjöl',
      '1 ägg',
      '1 dl ströbröd',
      '2 msk smör',
      '1 citron, i klyftor',
      'salt och peppar',
    ],
    // 500 g Strömming rå, 60 g Vetemjöl, 55 g Ägg rått, 50 g Ströbröd malt hårt bröd fullkorn vete råg socker fibrer ca 5%, 28 g Smör fett 80%, 100 g Citron
    (500 * 108 + 60 * 352 + 55 * 136 + 50 * 402 + 28 * 766 + 100 * 50) /
        100 /
        4,
  ),
  RecipeCase(
    'Älgfärsbiffar',
    4,
    [
      '600 g älgfärs',
      '1 ägg',
      '1 dl ströbröd',
      '1 dl mjölk',
      '1 gul lök, finhackad',
      '2 msk smör till stekning',
      'salt och peppar',
    ],
    // 600 g Älg färs rå, 55 g Ägg rått, 50 g Ströbröd malt hårt bröd fullkorn vete råg socker fibrer ca 5%, 103 g Mjölk fett 3% berikad, 110 g Lök gul, 28 g Smör fett 80%
    (600 * 106 + 55 * 136 + 50 * 402 + 103 * 60 + 110 * 39 + 28 * 766) /
        100 /
        4,
  ),
  RecipeCase(
    'Hjortstek med gräddsås',
    6,
    [
      '800 g hjortstek',
      '2 msk smör',
      '2 dl vispgrädde',
      '2 dl vatten',
      '1 buljongtärning',
      '2 msk majsstärkelse eller vetemjöl',
      '1 msk lingonsylt',
      'salt och peppar',
    ],
    // 800 g Hjort dovhjort stek rå, 28 g Smör fett 80%, 200 g Vispgrädde fett 40%, 10 g Köttbuljong pulver tärning, 18 g Majsstärkelse, 20 g Lingonsylt
    (800 * 98 + 28 * 766 + 200 * 374 + 10 * 128 + 18 * 362 + 20 * 148) /
        100 /
        6,
  ),
  RecipeCase(
    'Potatissallad',
    4,
    [
      '800 g kokt potatis',
      '1 dl majonnäs',
      '1 dl gräddfil',
      '1 rödlök, hackad',
      '2 msk gräslök, hackad',
      '1 msk vinäger',
      'salt och peppar',
    ],
    // 800 g Potatis höst kokt m. salt, 90 g Majonnäs fett 80%, 100 g Gräddfil fett 12%, 100 g Lök röd, 6 g Gräslök, 15 g Vinäger ättiksyra 7%
    (800 * 85 + 90 * 666 + 100 * 128 + 100 * 46 + 6 * 28 + 15 * 30) / 100 / 4,
  ),
  RecipeCase(
    'Grekisk sallad',
    4,
    [
      '1 gurka',
      '4 tomater',
      '1 rödlök',
      '150 g fetaost',
      '1 dl svarta oliver',
      '2 msk olivolja',
      '1 msk vinäger eller citronsaft',
      'oregano',
    ],
    // 300 g Gurka, 400 g Tomat, 100 g Lök röd, 150 g Salladsost fett 22%, 60 g Oliver svarta m. olja avrunna, 27 g Olivolja, 15 g Vinäger ättiksyra 7%
    (300 * 13 +
            400 * 18 +
            100 * 46 +
            150 * 272 +
            60 * 142 +
            27 * 884 +
            15 * 30) /
        100 /
        4,
  ),
  RecipeCase(
    'Kikärtssallad',
    4,
    [
      '1 burk kikärtor (400 g), avrunna',
      '1 gurka',
      '2 tomater',
      '2 msk olivolja',
      'saften av 1 citron',
      '1 dl hackad persilja',
      'salt',
    ],
    // 240 g Kikärtor konserv. u. lag, 300 g Gurka, 200 g Tomat, 27 g Olivolja, 30 g Citronjuice färskpressad, 15 g Persilja blad
    (240 * 128 + 300 * 13 + 200 * 18 + 27 * 884 + 30 * 29 + 15 * 78) / 100 / 4,
  ),
  RecipeCase(
    'Morotssoppa',
    4,
    [
      '500 g morötter',
      '1 gul lök',
      '1 vitlöksklyfta',
      '1 msk rapsolja',
      '6 dl vatten',
      '1 buljongtärning',
      '1 dl matlagningsgrädde',
      '1 msk riven färsk ingefära',
    ],
    // 500 g Morot, 110 g Lök gul, 5 g Vitlök, 13.5 g Rapsolja, 10 g Köttbuljong pulver tärning, 100 g Matlagningsgrädde fett 15%, 6 g Ingefära färsk
    (500 * 36 +
            110 * 39 +
            5 * 128 +
            13.5 * 884 +
            10 * 128 +
            100 * 162 +
            6 * 63) /
        100 /
        4,
  ),
  RecipeCase(
    'Tomatsoppa',
    4,
    [
      '2 burkar krossade tomater (à 400 g)',
      '1 gul lök, hackad',
      '5 dl vatten',
      '1 dl vispgrädde',
      '1 msk smör',
      '1 tsk socker',
      'färsk basilika',
      'salt och peppar',
    ],
    // 800 g Tomat krossad konserv. m. lag, 110 g Lök gul, 100 g Vispgrädde fett 40%, 14 g Smör fett 80%, 4 g Socker
    (800 * 22 + 110 * 39 + 100 * 374 + 14 * 766 + 4 * 405) / 100 / 4,
  ),
  RecipeCase(
    'Potatis- och purjolökssoppa',
    4,
    [
      '500 g potatis',
      '2 purjolökar',
      '1 msk smör',
      '6 dl vatten',
      '1 buljongtärning',
      '1 dl mjölk + 1 dl vatten',
      'peppar',
    ],
    // 500 g Potatis höst rå, 300 g Purjolök, 14 g Smör fett 80%, 10 g Köttbuljong pulver tärning, 103 g Mjölk fett 3% berikad
    (500 * 81 + 300 * 30 + 14 * 766 + 10 * 128 + 103 * 60) / 100 / 4,
  ),
  RecipeCase(
    'Spaghetti med köttfärssås',
    4,
    [
      '300 g spaghetti',
      '500 g nötfärs',
      '1 gul lök, hackad',
      '2 vitlöksklyftor',
      '1 burk krossade tomater (400 g)',
      '2 msk tomatpuré',
      '1 msk rapsolja',
      'salt och peppar',
    ],
    // 300 g Pasta okokt, 500 g Nöt färs rå fett 15%, 110 g Lök gul, 10 g Vitlök, 400 g Tomat krossad konserv. m. lag, 30 g Tomatpuré konc. konserv., 13.5 g Rapsolja
    (300 * 358 +
            500 * 211 +
            110 * 39 +
            10 * 128 +
            400 * 22 +
            30 * 84 +
            13.5 * 884) /
        100 /
        4,
  ),
  RecipeCase(
    'Stekt ris med ägg',
    4,
    [
      '3 dl jasminris',
      '2 ägg',
      '1 morot, tärnad',
      '1 dl gröna ärtor, frysta',
      '2 msk soja',
      '1 msk rapsolja',
      '1 gul lök',
    ],
    // 240 g Ris jasmin okokt, 110 g Ägg rått, 80 g Morot, 60 g Gröna ärtor frysvara, 30 g Sojasås, 13.5 g Rapsolja, 110 g Lök gul
    (240 * 354 +
            110 * 136 +
            80 * 36 +
            60 * 69 +
            30 * 57 +
            13.5 * 884 +
            110 * 39) /
        100 /
        4,
  ),
  RecipeCase(
    'Pasta carbonara',
    4,
    [
      '300 g pasta',
      '150 g bacon, tärnat',
      '2 ägg',
      '1 dl riven parmesan',
      '1 dl vispgrädde',
      'svartpeppar',
      'salt',
    ],
    // 300 g Pasta okokt, 150 g Gris bacon rå, 110 g Ägg rått, 40 g Ost hårdost parmesan fett 30% typ Parmiggiano Reggiano, 100 g Vispgrädde fett 40%
    (300 * 358 + 150 * 344 + 110 * 136 + 40 * 428 + 100 * 374) / 100 / 4,
  ),
  RecipeCase(
    'Havregrynsgröt med banan',
    2,
    [
      '2 dl havregryn',
      '4 dl vatten',
      '2 dl mjölk',
      'en nypa salt',
      '1 banan, skivad',
      '1 msk honung',
      'en nypa kanel',
    ],
    // 70 g Havregryn fullkorn, 206 g Mjölk fett 3% berikad, 120 g Banan, 20 g Honung, 0.3 g Kanel
    (70 * 375 + 206 * 60 + 120 * 95 + 20 * 332 + 0.3 * 255) / 100 / 2,
  ),
  RecipeCase(
    'Pannkakor med lingonsylt',
    4,
    [
      '3 dl vetemjöl',
      '6 dl mjölk',
      '3 ägg',
      '1/2 tsk salt',
      '2 msk smör till stekning',
      '2 msk lingonsylt',
      '1 msk strösocker',
    ],
    // 180 g Vetemjöl, 618 g Mjölk fett 3% berikad, 165 g Ägg rått, 28 g Smör fett 80%, 40 g Lingonsylt, 13 g Socker
    (180 * 352 + 618 * 60 + 165 * 136 + 28 * 766 + 40 * 148 + 13 * 405) /
        100 /
        4,
  ),
];

// Kanel, per 100 g, from the table row the matching file points at.
const double _cinnamonKcal = 255;
