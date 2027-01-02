/// Builds `lib/services/pantry/food_keeping_table.dart` from the ingredient
/// dictionary `docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv`: which
/// foods are fresh and which keep, for the pantry deduction (BUT-2491), and how
/// many days some of them last in the fridge, for "buy later" (BUT-2545).
///
///   dart run tools/food_keeping_build.dart [--check]
///
/// `--check` exits 1 when the file on disk is not what the CSV would
/// generate. Free: no AI, no network.
library;

import 'dart:io';

import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/food_keeping_words.dart';

import 'nutrition_table_build.dart' show ingredientsCsvPath, parseCsv;

const outputPath = 'lib/services/pantry/food_keeping_table.dart';

/// Whole groups that are fresh, whatever `typical_storage` says: cream, feta
/// and parsley are listed there at room temperature.
const _freshGroups = [
  'protein/dairy',
  'protein/egg',
  'protein/meat',
  'protein/seafood',
  'fruit/common',
  'fruit/berry',
  'fruit/citrus',
  'fruit/exotic',
  'fruit/stone',
  'vegetable/',
  'spice/herb-fresh',
];

/// Groups that mix fresh and lasting food, where being kept cold decides.
const _freshWhenCold = [
  'protein/plant-based',
  'vegetable/legume',
  'grain/pasta-bread',
  'grain/whole',
  'grain/cereal',
  'other/prepared-meal',
  'other/beverage',
  'spice/herb-dry',
];

const _freshAnyway = {
  'skagenröra',
  'gröna bönor',
  'vaxbönor',
  'hummus',
  'guacamole',
  'tzatziki',
  'baba ghanoush',
  'coleslaw',
  'chili',
  'färsk galanga',
};

/// Food of a fresh group that keeps for weeks (the plan's rule 2).
const _lastingAnyway = {
  'potatis',
  'bakpotatis',
  'mjölig potatis',
  'fast potatis',
  'mandelpotatis',
  'lök',
  'rödlök',
  'vit lök',
  'schalottenlök',
  'schalotte',
  'babylökar',
  'pärllök',
  'små lökar',
  'vidalslök',
  'vitlök',
  'vitlöksklyfta',
  'svart vitlök',
  'parmesan',
  'parmesanost',
  'pecorino',
  'pecorino romano',
  'gruyère',
  'manchego',
  'comté',
  'sbrinz',
  'cheddar',
  'cheddarost',
  'prästost',
  'herrgårdsost',
  'sveciaost',
  'västerbottensost',
  'västerbottenost',
  'majs',
  'kronärtskockshjärtan',
  'palmhjärtan',
  'bambusskott',
  'bambuskott',
  'minimajs',
  'kombu',
  'noriark',
  'norialger',
  'wakame',
  'blåstång',
  'fingertång',
  'kaviar på tub',
  'sardell',
  'sardeller',
  'sardellfilé',
  'ansjovisfiléer',
  'ansjovisspad',
  'glasmästarsill',
  'surströmming',
  'bläckfiskbläck',
  'bonitoflingor',
  'kasein',
  'vassleprotein',
  'dulce de leche',
  'tusenårsägg',
  'tortillachips med ost',
  'hallon godis',
  'hallonsås',
  'limoncello',
  'porter',
  'stout',
  'rosévin',
  'svampfond',
  'viltfond',
};

/// The two lists, as ids and name keys.
({Set<String> fresh, Set<String> lasting}) foodKeepingOf(String csv) {
  final fresh = <String>{};
  final lasting = <String>{};
  for (final row in parseCsv(csv)) {
    String cell(String name) => (row[name] ?? '').trim();
    final swedish = cell('swedish');
    final isFresh = _isFresh(
      swedish,
      group: cell('group'),
      cold: cell('typical_storage') == 'refrigerated',
    );
    (isFresh ? fresh : lasting).add('#${cell('id')}');
    for (final name in [swedish, ...cell('aliases_sv').split(RegExp('[;,]'))]) {
      final key = IngredientIdentity.nameKey(name.trim());
      if (key.isEmpty) continue;
      // An alias can name the frozen or tinned kind of a fresh food.
      final keeps = !isFresh || FoodKeepingWords.saysItKeeps(name);
      (keeps ? lasting : fresh).add(key);
    }
  }
  // A name two foods share is read as the fresh one: it is then bought.
  return (fresh: fresh, lasting: lasting.difference(fresh));
}

bool _isFresh(String name, {required String group, required bool cold}) {
  if (_freshAnyway.contains(name)) return true;
  if (_lastingAnyway.contains(name) || FoodKeepingWords.saysItKeeps(name)) {
    return false;
  }
  if (_freshWhenCold.any(group.startsWith)) return cold;
  return _freshGroups.any(group.startsWith);
}

/// Foods the rule would give days, taken out after reading the whole list.
const _noDaysAnyway = {
  'mjölmask',
  // Mostly bought in a jar or dried.
  'svart tryffel',
  'vit tryffel',
  'murklor',
  'sjögurka',
  'manet',
  // Also means a roll of something that is not food.
  'rulle',
  // Sold frozen.
  'renskav',
  'calamari ringar',
  'öronsnäcka',
  // An alias of a fresh food that is preserved, and one that says too little.
  'confit',
  'filé',
};

typedef _Days = ({int days, bool freezes});

final _herb = RegExp(
  'persilja|dill\$|koriander\$|basilika|mynta|gräslök|dragon|körvel|'
  'citronmeliss|krasse|ramslök',
);
final _leaf = RegExp(
  'sallad(?!s)|sallat|spenat|ruccola|rucola|mâche|machê|mizuna|romansallad|'
  'isberg|frisé|endiv|vattenkrasse|ängssyra|mangold',
);
final _keptSeafood = RegExp(
  'ansjovis|anjovis|sardell|sardin|rom\$|kaviar|tonfisk\$|surströmming|'
  'böckling|sill\$|matjes|alg|tång|nori|kombu|wakame|surimi|crabstick|'
  'lutfisk|bottarga|bonito|tobiko|inläggning|kräftstjärt|dashi|klippfisk|'
  'fiskbull|fiskpinn|räk|kräft|hummer|krabb|skaldjur',
);
final _clam = RegExp('mussl|ostron');
final _berry = RegExp(
  'hallon|blåbär|jordgubb|björnbär|^bär\$|vinbär|smultron',
);
// Mince, formed mince and offal.
final _shortMeat = RegExp(
  'färs|hamburgar|pannbiff|lever|njur|bräss|inälv|hjärta',
);

/// Names that take the answer of their food rather than one of their own.
final _followsFood = RegExp('färs(?!k)|mal(?:et|en|d)|mussl|ostron|vongole');

/// How long [name] of [group] lasts in the fridge, null when the app does not
/// know. The most generous source wins.
_Days? _daysOf(String name, String group) {
  final n = name.toLowerCase();
  if (_noDaysAnyway.contains(n)) return null;
  if (FoodKeepingWords.isRawSausage(n)) return (days: 4, freezes: true);
  if (FoodKeepingWords.rulesOutDays(n)) return null;
  if (group.startsWith('protein/seafood')) {
    if (_keptSeafood.hasMatch(n)) return null;
    final days = _clam.hasMatch(n) ? 1 : (n.contains('lax') ? 4 : 3);
    return (days: days, freezes: true);
  }
  if (group.startsWith('protein/meat')) {
    if (FoodKeepingWords.isCured(n)) return null;
    final short = group.endsWith('poultry') || _shortMeat.hasMatch(n);
    return (days: short ? 4 : 5, freezes: true);
  }
  int? days;
  if (group == 'spice/herb-fresh' && _herb.hasMatch(n)) days = 5;
  if (group.startsWith('vegetable/') && _leaf.hasMatch(n)) days = 7;
  if (group == 'vegetable/mushroom') days = 7;
  if (group == 'fruit/berry' && _berry.hasMatch(n)) days = 7;
  return days == null ? null : (days: days, freezes: false);
}

/// Ids and name keys with their days. A key that two foods share has none if
/// one of them has none, else the longer time.
Map<String, ({int days, bool freezes})> keepsDaysOf(String csv) {
  final days = <String, _Days>{};
  final unknown = <String>{};
  for (final row in parseCsv(csv)) {
    String cell(String name) => (row[name] ?? '').trim();
    final swedish = cell('swedish');
    final group = cell('group');
    final food = _daysOf(swedish, group);
    if (food != null) days['#${cell('id')}'] = food;
    // The food's own name first, so that its aliases do not overrule it.
    final own = <String, _Days?>{};
    for (final raw in [swedish, ...cell('aliases_sv').split(RegExp('[;,]'))]) {
      final name = raw.trim().toLowerCase();
      final key = IngredientIdentity.nameKey(name);
      // A name that says it keeps is turned away before the key is looked up,
      // and its key can be the fresh food's ("fryst lax" is "lax").
      if (key.isEmpty || FoodKeepingWords.rulesOutDays(name)) continue;
      // The alias of a food with no days is not given any: "kalles" is not
      // fresh fish. It does not take them from another food either.
      // A raw sausage is the exception: it is listed under "italiensk korv".
      if (food == null &&
          name != swedish.toLowerCase() &&
          !FoodKeepingWords.isRawSausage(name)) {
        continue;
      }
      final follows =
          _followsFood.hasMatch(name) || _followsFood.hasMatch(swedish);
      own.putIfAbsent(key, () => follows ? food : _daysOf(name, group));
    }
    own.forEach((key, value) {
      if (value == null) {
        unknown.add(key);
        return;
      }
      final other = days[key];
      if (other == null || value.days > other.days) days[key] = value;
    });
  }
  return days..removeWhere((key, _) => unknown.contains(key));
}

String foodKeepingSource(String csv) {
  final (:fresh, :lasting) = foodKeepingOf(csv);
  return '''
// Generated by tools/food_keeping_build.dart from
// $ingredientsCsvPath. Do not edit.
//
// Registry ids start with #, the rest are IngredientIdentity name keys.

${_constant('kFreshFoods', fresh)}
${_constant('kLastingFoods', lasting)}
// Days in the fridge; f marks fish, meat and poultry, which can be frozen.
${_constant('kKeepsDays', {for (final MapEntry(:key, :value) in keepsDaysOf(csv).entries) '$key ${value.days}${value.freezes ? ' f' : ''}'})}''';
}

String _constant(String name, Set<String> keys) {
  final sorted = keys.toList()..sort();
  final quote = sorted.any((k) => k.contains("'")) ? '"""' : "'''";
  return 'const String $name = r$quote\n${sorted.join('\n')}\n$quote;\n';
}

void main(List<String> args) {
  final source = foodKeepingSource(File(ingredientsCsvPath).readAsStringSync());
  final output = File(outputPath);
  if (args.contains('--check')) {
    if (output.existsSync() && output.readAsStringSync() == source) return;
    stderr.writeln('$outputPath is old. Run: dart run $_command');
    exit(1);
  }
  output.writeAsStringSync(source);
}

const _command = 'tools/food_keeping_build.dart';
