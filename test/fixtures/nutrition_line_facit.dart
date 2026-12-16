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
  const ExpectedLine(
    this.status, {
    this.foodId,
    this.grams,
    this.optional = false,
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
  LineCase('1 burk tomater (400 g)', [
    ExpectedLine(_c, foodId: 364, grams: 400),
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
  // Serving words do not take a line out of the figure.
  LineCase('citronklyftor', [ExpectedLine(_noAmount, foodId: 559)]),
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
  LineCase('hallon eller andra bär', [ExpectedLine(_noAmount, foodId: 523)]),
  // Optional lines add nothing.
  LineCase('2 msk smör till pensling', [
    ExpectedLine(_skip, optional: true),
  ]),
  LineCase('eventuellt 1 msk socker', [ExpectedLine(_skip, optional: true)]),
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
];

// Kanel, per 100 g, from the table row the matching file points at.
const double _cinnamonKcal = 255;
