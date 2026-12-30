/// Builds `assets/data/naring_matchning.json` (v2) and the admin view's
/// review data `docs/tagging/data/naring_granskning.json` from the table
/// `docs/tagging/data/Butlery_Ingredients_NUTRITION.csv`, keyed on the
/// ingredient dictionary `Butlery_Ingredients_INGREDIENTS.csv`.
///
///   dart run tools/nutrition_table_build.dart [--check]
///
/// The output keeps the v1 shape `NutritionTable` reads, so the app is
/// unchanged. `--check` exits 1 when the file on disk is not what the CSVs
/// would generate. Free: no AI, no network.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_row_rules.dart';
import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';

import 'nutrition_review_data.dart' as review;

const nutritionCsvPath = 'docs/tagging/data/Butlery_Ingredients_NUTRITION.csv';
const ingredientsCsvPath =
    'docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv';
const foodsPath = 'assets/data/livsmedel_naring.json';
const outputPath = 'assets/data/naring_matchning.json';

const nutritionHeader = [
  'ingredient_id',
  'name',
  'kind',
  'lv_food_id',
  'lv_food_name',
  'state',
  'g_per_dl',
  'units',
  'default_amount',
  'to_taste',
  'extra_names',
  'weight_source',
  'check',
  'note',
];

/// Words that say how a food is prepared, never which food it is.
const preparationWords = {
  'tärnat',
  'tärnad',
  'tärnade',
  'hackat',
  'hackad',
  'hackade',
  'finhackad',
  'finhackade',
  'skivat',
  'skivad',
  'skivade',
  'strimlat',
  'strimlad',
  'strimlade',
  'rivet',
  'riven',
  'rivna',
  'mald',
  'malet',
  'malda',
  'kokt',
  'kokta',
  'stekt',
  'stekta',
  'avrunna',
  'skalad',
  'skalade',
  'färsk',
  'färska',
  'fryst',
  'frysta',
  'rökt',
  'rökta',
  'torkad',
  'torkade',
  'grillad',
  'rostad',
  'rostade',
  // English preparation words so an English alias that only says how a food
  // is prepared never names a food.
  'chopped',
  'diced',
  'sliced',
  'minced',
  'grated',
  'shredded',
  'crushed',
  'ground',
  'cooked',
  'boiled',
  'fried',
  'drained',
  'peeled',
  'fresh',
  'frozen',
  'smoked',
  'dried',
  'grilled',
  'roasted',
  'melted',
  'softened',
  'raw',
};
// The app's own split of `aliases_sv` (see tools/ingredient_snapshot.dart).
final aliasSeparator = RegExp(r';|,(?!\d)');

/// Hash of the file with line endings normalised, so a CRLF checkout of the
/// same text gives the same digest.
String csvSha256(String text) =>
    sha256.convert(utf8.encode(text.replaceAll('\r\n', '\n'))).toString();

final _csv = Csv(autoDetect: false);

List<Map<String, String>> parseCsv(String text) {
  // The delimiter is fixed: guessing it would read a comment full of
  // semicolons as columns.
  final table = [
    for (final cells in _csv.decode(text))
      // Spreadsheets export blank rows as bare commas, and csv keeps those.
      if (cells.any((c) => c != '')) cells,
  ];
  final header = [for (final c in table.first) c.toString()];
  return [
    for (final cells in table.skip(1))
      if (cells.length >= header.length)
        {
          for (var i = 0; i < header.length; i++)
            header[i]: cells[i].toString(),
        },
  ];
}

List<String> splitNames(String value, Pattern separator) => [
  for (final s in value.split(separator))
    if (s.trim().isNotEmpty) s.trim(),
];

class BuildResult {
  final Map<String, dynamic> json;
  final List<String> warnings;
  final List<String> errors;
  final int rows;
  BuildResult(this.json, this.warnings, this.errors, this.rows);
}

String _fmtMap(Map<String, dynamic> m) => jsonEncode(m);

/// The dictionary group a name belongs to, as its full path
/// ("protein/meat/poultry"), so chicken and beef never share one.
String groupOf(String path) => path.trim();

/// Every dictionary name and alias by group, for the nearest-relative match:
/// a name two groups claim is left out, so it can never vouch for a match.
/// Swedish names are registered first so an English name can never shadow or
/// null out a Swedish group.
Map<String, List<String>> groupNames(
  Iterable<
    ({
      String swedish,
      List<String> aliases,
      String english,
      List<String> aliasesEn,
      String group,
    })
  >
  entries,
) {
  final byName = <String, String?>{};
  for (final e in entries) {
    if (e.group.isEmpty) continue;
    for (final name in [e.swedish, ...e.aliases]) {
      final key = NutritionKey.lookupKey(name);
      if (key.isEmpty) continue;
      byName[key] = byName.containsKey(key) && byName[key] != e.group
          ? null
          : e.group;
    }
  }
  final swedishClaimed = byName.keys.toSet();
  for (final e in entries) {
    if (e.group.isEmpty) continue;
    for (final name in [e.english, ...e.aliasesEn]) {
      final key = NutritionKey.lookupKey(name);
      if (key.isEmpty || swedishClaimed.contains(key)) continue;
      byName[key] = byName.containsKey(key) && byName[key] != e.group
          ? null
          : e.group;
    }
  }
  final groups = <String, List<String>>{};
  for (final e in byName.entries) {
    final group = e.value;
    if (group != null) (groups[group] ??= []).add(e.key);
  }
  return {
    for (final g in groups.keys.toList()..sort()) g: groups[g]!..sort(),
  };
}

BuildResult buildNutritionTable({
  required String nutritionCsv,
  required String ingredientsCsv,
  required String foodsJson,
}) {
  final warnings = <String>[];
  final errors = <String>[];

  final foodsDoc = jsonDecode(foodsJson) as Map<String, dynamic>;
  final foodNames = <int, String>{
    for (final f in foodsDoc['foods'] as List<dynamic>)
      (f as Map<String, dynamic>)['id'] as int: f['name'] as String,
  };

  final dict =
      <
        String,
        ({
          String swedish,
          List<String> aliases,
          String english,
          List<String> aliasesEn,
          String group,
        })
      >{
        for (final r in parseCsv(ingredientsCsv))
          if (r['id']!.trim().isNotEmpty)
            r['id']!.trim(): (
              swedish: r['swedish']!.trim(),
              aliases: splitNames(r['aliases_sv']!, aliasSeparator),
              english: (r['english'] ?? '').trim(),
              aliasesEn: splitNames(r['aliases_en'] ?? '', aliasSeparator),
              group: groupOf(r['group']!),
            ),
      };

  // key (normalised) -> entry; value maps are compared as JSON text.
  // Priority: Swedish canonical (A) > extra_names (B) > aliases_sv (C) >
  // English canonical (D) > aliases_en (E). Swedish always wins on collision.
  final tierA = <String, Map<String, dynamic>>{};
  final tierAOwner = <String, String>{};
  final tierB = <String, ({String target, Map<String, dynamic> entry})>{};
  final tierC = <String, ({String target, Map<String, dynamic> entry})>{};
  final tierD = <String, ({String target, Map<String, dynamic> entry})>{};
  final tierE = <String, ({String target, Map<String, dynamic> entry})>{};
  final negAB = <String>{};
  final negC = <String>{};
  final negD = <String>{};

  final rows = parseCsv(nutritionCsv);
  var used = 0;
  final pendingB = <(String rowLabel, String key, String target)>[];
  final pendingC = <(String rowLabel, String key, String target)>[];
  final pendingD = <(String rowLabel, String key, String target)>[];
  final pendingE = <(String rowLabel, String key, String target)>[];

  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    final label = 'rad ${i + 2}';
    final id = r['ingredient_id']!.trim();
    var name = r['name']!.trim();
    final kind = r['kind']!.trim();
    if (id.isNotEmpty) {
      final d = dict[id];
      if (d == null) {
        warnings.add('$label: ingredient_id "$id" saknas i INGREDIENTS.csv');
        continue;
      }
      if (name.isNotEmpty && name != d.swedish) {
        warnings.add(
          '$label: name "$name" skiljer sig från swedish "${d.swedish}"',
        );
      }
      name = d.swedish;
    } else if (name.isEmpty) {
      errors.add('$label: varken ingredient_id eller name');
      continue;
    }
    if (!NutritionRowRules.kinds.contains(kind)) {
      errors.add('$label ($name): kind "$kind" är ogiltigt');
      continue;
    }
    final state = r['state']!.trim();
    if (!NutritionRowRules.states.contains(state)) {
      errors.add('$label ($name): state "$state" är ogiltigt');
    }
    final check = r['check']!.trim();
    if (!NutritionRowRules.checks.contains(check)) {
      errors.add('$label ($name): check "$check" är ogiltigt');
    }
    used++;
    final key = NutritionKey.lookupKey(name);
    final extra = [
      for (final e in splitNames(r['extra_names']!, ';'))
        NutritionKey.lookupKey(e),
    ];
    final dictAliases = id.isEmpty
        ? const <String>[]
        : [for (final a in dict[id]!.aliases) NutritionKey.lookupKey(a)];
    final dictEnglish = id.isEmpty
        ? ''
        : NutritionKey.lookupKey(dict[id]!.english);
    final dictAliasesEn = id.isEmpty
        ? const <String>[]
        : [for (final a in dict[id]!.aliasesEn) NutritionKey.lookupKey(a)];

    if (kind != 'food') {
      negAB
        ..add(key)
        ..addAll(extra);
      negC.addAll(dictAliases);
      if (dictEnglish.isNotEmpty) negD.add(dictEnglish);
      negD.addAll(dictAliasesEn.where((k) => k.isNotEmpty));
      continue;
    }

    final foodText = r['lv_food_id']!.trim();
    final foodId = RegExp(r'^\d+$').hasMatch(foodText)
        ? int.parse(foodText)
        : null;
    if (foodId == null || !foodNames.containsKey(foodId)) {
      errors.add('$label ($name): lv_food_id "${r['lv_food_id']}" finns inte');
      continue;
    }
    if (foodNames[foodId] != r['lv_food_name']) {
      errors.add(
        '$label ($name): lv_food_name "${r['lv_food_name']}" är inte '
        '"${foodNames[foodId]}"',
      );
    }
    final entry = <String, dynamic>{'food': foodId};
    final gPerDl = r['g_per_dl']!.trim();
    if (gPerDl.isNotEmpty) {
      final g = NutritionRowRules.gPerDl(gPerDl);
      if (g == null) {
        errors.add(
          '$label ($name): g_per_dl "$gPerDl" utanför '
          '${NutritionRowRules.minGPerDl}-${NutritionRowRules.maxGPerDl}',
        );
      } else {
        entry['gPerDl'] = g;
      }
    }
    final units = NutritionRowRules.units(r['units']!);
    if (units == null) {
      errors.add('$label ($name): units "${r['units']}" är ogiltigt');
    } else if (units.isNotEmpty) {
      entry['units'] = {
        for (final k in units.keys.toList()..sort()) k: units[k],
      };
    }
    final def = r['default_amount']!.trim();
    if (def.isNotEmpty) {
      final parsed = NutritionRowRules.defaultAmount(def);
      if (parsed == null) {
        errors.add('$label ($name): default_amount "$def" är ogiltigt');
      } else {
        entry['default'] = {'amount': parsed.amount, 'unit': parsed.unit};
      }
    }
    final toTaste = r['to_taste']!.trim();
    if (toTaste != '' && toTaste != '1') {
      errors.add('$label ($name): to_taste "$toTaste" är ogiltigt');
    }
    if (r['to_taste']!.trim() == '1') entry['toTaste'] = true;

    final existing = tierA[key];
    if (existing != null && _fmtMap(existing) != _fmtMap(entry)) {
      errors.add(
        '$label ($name): nyckeln "$key" finns redan med andra värden '
        '(${tierAOwner[key]})',
      );
    }
    tierA[key] = entry;
    tierAOwner.putIfAbsent(key, () => label);
    for (final e in extra) {
      pendingB.add((label, e, key));
    }
    for (final a in dictAliases) {
      pendingC.add((label, a, key));
    }
    if (dictEnglish.isNotEmpty) {
      pendingD.add((label, dictEnglish, key));
    }
    for (final a in dictAliasesEn) {
      if (a.isNotEmpty) pendingE.add((label, a, key));
    }
  }

  for (final (label, key, target) in pendingB) {
    if (key == target || tierA.containsKey(key)) continue;
    final entry = tierA[target]!;
    final prev = tierB[key];
    if (prev != null &&
        (prev.target != target || _fmtMap(prev.entry) != _fmtMap(entry)) &&
        _fmtMap(prev.entry) != _fmtMap(entry)) {
      errors.add(
        '$label: extra_names "$key" pekar på "$target" men finns redan '
        'mot "${prev.target}" med andra värden',
      );
      continue;
    }
    tierB.putIfAbsent(key, () => (target: target, entry: entry));
  }
  for (final (label, key, target) in pendingC) {
    if (key == target || tierA.containsKey(key) || tierB.containsKey(key)) {
      continue;
    }
    if (negAB.contains(key)) {
      warnings.add('$label: alias "$key" hoppad, namnet är försumbart');
      continue;
    }
    // The calculator tries the last words of a line on their own, so an alias
    // that only says how a food is cut ("bacon, tärnat") would name a food.
    if (preparationWords.contains(key)) {
      warnings.add('$label: alias "$key" hoppad, ordet beskriver tillagning');
      continue;
    }
    final entry = tierA[target]!;
    final prev = tierC[key];
    if (prev == null) {
      tierC[key] = (target: target, entry: entry);
    } else if (prev.target != target && _fmtMap(prev.entry) != _fmtMap(entry)) {
      warnings.add(
        '$label: alias "$key" går till "${prev.target}" (först i CSV), '
        'inte "$target"',
      );
    }
  }
  for (final (_, key, target) in pendingD) {
    if (key.isEmpty ||
        key == target ||
        tierA.containsKey(key) ||
        tierB.containsKey(key) ||
        tierC.containsKey(key) ||
        negAB.contains(key) ||
        negC.contains(key) ||
        preparationWords.contains(key)) {
      continue;
    }
    final entry = tierA[target]!;
    tierD.putIfAbsent(key, () => (target: target, entry: entry));
  }
  for (final (_, key, target) in pendingE) {
    if (key.isEmpty ||
        key == target ||
        tierA.containsKey(key) ||
        tierB.containsKey(key) ||
        tierC.containsKey(key) ||
        tierD.containsKey(key) ||
        negAB.contains(key) ||
        negC.contains(key) ||
        preparationWords.contains(key)) {
      continue;
    }
    final entry = tierA[target]!;
    tierE.putIfAbsent(key, () => (target: target, entry: entry));
  }

  final aliases = <String, String>{
    for (final e in tierB.entries) e.key: e.value.target,
    for (final e in tierC.entries) e.key: e.value.target,
    for (final e in tierD.entries) e.key: e.value.target,
    for (final e in tierE.entries) e.key: e.value.target,
  };
  // A name with a food is counted, never skipped; keep the two sets apart.
  final foodKeys = {...tierA.keys, ...aliases.keys};
  for (final k in negAB.where(foodKeys.contains)) {
    warnings.add(
      '"$k" är både försumbart och har en näringsrad, näringsraden gäller',
    );
  }
  final negligible = {
    ...negAB,
    ...negC,
    ...negD,
  }.where((k) => !foodKeys.contains(k)).toList()..sort();
  final json = <String, dynamic>{
    'version': 2,
    'lvVersion': foodsDoc['version'],
    'generatedFrom':
        'tools/nutrition_table_build.dart: $nutritionCsvPath + '
        '$ingredientsCsvPath + $foodsPath',
    'nutritionCsvSha256': csvSha256(nutritionCsv),
    'ingredientsCsvSha256': csvSha256(ingredientsCsv),
    'ingredients': {for (final k in tierA.keys.toList()..sort()) k: tierA[k]},
    'aliases': {for (final k in aliases.keys.toList()..sort()) k: aliases[k]},
    'negligible': negligible,
    'groups': groupNames(dict.values),
  };
  return BuildResult(json, warnings, errors, used);
}

String encodeTable(Map<String, dynamic> json) =>
    '${const JsonEncoder.withIndent('  ').convert(json)}\n';

Future<void> main(List<String> args) async {
  final check = args.contains('--check');
  final result = buildNutritionTable(
    nutritionCsv: File(nutritionCsvPath).readAsStringSync(),
    ingredientsCsv: File(ingredientsCsvPath).readAsStringSync(),
    foodsJson: File(foodsPath).readAsStringSync(),
  );
  for (final w in result.warnings) {
    stderr.writeln('varning: $w');
  }
  for (final e in result.errors) {
    stderr.writeln('FEL: $e');
  }
  if (result.errors.isNotEmpty) exit(1);

  final outputs = {
    outputPath: encodeTable(result.json),
    review.reviewDataPath: review.buildReviewData(
      nutritionCsv: File(nutritionCsvPath).readAsStringSync(),
      ingredientsCsv: File(ingredientsCsvPath).readAsStringSync(),
      refsCsv: File(review.refsPath).readAsStringSync(),
      reviewCsv: File(review.reviewPath).readAsStringSync(),
      usesCsv: File(review.usesPath).readAsStringSync(),
    ),
  };
  final json = result.json;
  stdout.writeln(
    'rader: ${result.rows}, ingredients: '
    '${(json['ingredients'] as Map).length}, aliases: '
    '${(json['aliases'] as Map).length}, negligible: '
    '${(json['negligible'] as List).length}, varningar: '
    '${result.warnings.length}',
  );
  for (final MapEntry(key: path, value: text) in outputs.entries) {
    final out = File(path);
    if (!check) {
      out.writeAsStringSync(text);
    } else if (!out.existsSync() || out.readAsStringSync() != text) {
      stderr.writeln(
        '$path är inte uppdaterad. Kör: '
        'dart run tools/nutrition_table_build.dart',
      );
      exit(1);
    } else {
      stdout.writeln('$path är aktuell.');
    }
  }
}
