/// Builds `assets/data/naring_matchning.json` (v2) from the reviewed table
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
import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';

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
const validKinds = {'food', 'negligible', 'nonfood'};
const validStates = {
  'ra',
  'kokt',
  'torkad',
  'burk',
  'pulver',
  'fryst',
  'tillagad',
  '-',
};
const validChecks = {'v1', 'utkast', 'agent', 'malin'};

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
};
const minGPerDl = 5;
const maxGPerDl = 150;

// The app's own split of `aliases_sv` (see tools/ingredient_snapshot.dart).
final aliasSeparator = RegExp(r';|,(?!\d)');

/// Hash of the file with line endings normalised, so a CRLF checkout of the
/// same text gives the same digest.
String csvSha256(String text) =>
    sha256.convert(utf8.encode(text.replaceAll('\r\n', '\n'))).toString();

List<Map<String, String>> parseCsv(String text) {
  final table = csv.decode(text);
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

num parseNum(String s) => int.tryParse(s) ?? double.parse(s);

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
Map<String, List<String>> groupNames(
  Iterable<({String swedish, List<String> aliases, String group})> entries,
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

  final dict = <String, ({String swedish, List<String> aliases, String group})>{
    for (final r in parseCsv(ingredientsCsv))
      if (r['id']!.trim().isNotEmpty)
        r['id']!.trim(): (
          swedish: r['swedish']!.trim(),
          aliases: splitNames(r['aliases_sv']!, aliasSeparator),
          group: groupOf(r['group']!),
        ),
  };

  // key (normalised) -> entry; value maps are compared as JSON text.
  final tierA = <String, Map<String, dynamic>>{};
  final tierAOwner = <String, String>{};
  final tierB = <String, ({String target, Map<String, dynamic> entry})>{};
  final tierC = <String, ({String target, Map<String, dynamic> entry})>{};
  final negAB = <String>{};
  final negC = <String>{};

  final rows = parseCsv(nutritionCsv);
  var used = 0;
  final pendingB = <(String rowLabel, String key, String target)>[];
  final pendingC = <(String rowLabel, String key, String target)>[];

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
    if (!validKinds.contains(kind)) {
      errors.add('$label ($name): kind "$kind" är ogiltigt');
      continue;
    }
    final state = r['state']!.trim();
    if (!validStates.contains(state)) {
      errors.add('$label ($name): state "$state" är ogiltigt');
    }
    final check = r['check']!.trim();
    if (!validChecks.contains(check)) {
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

    if (kind != 'food') {
      negAB
        ..add(key)
        ..addAll(extra);
      negC.addAll(dictAliases);
      continue;
    }

    final foodId = int.tryParse(r['lv_food_id']!.trim());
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
      final g = num.tryParse(gPerDl);
      if (g == null || g < minGPerDl || g > maxGPerDl) {
        errors.add(
          '$label ($name): g_per_dl "$gPerDl" utanför $minGPerDl-$maxGPerDl',
        );
      } else {
        entry['gPerDl'] = g;
      }
    }
    final units = <String, dynamic>{};
    for (final u in splitNames(r['units']!, ';')) {
      final parts = u.split(':');
      final grams = parts.length == 2 ? num.tryParse(parts[1].trim()) : null;
      if (grams == null || grams <= 0) {
        errors.add('$label ($name): units "$u" är ogiltigt');
      } else {
        units[parts[0].trim()] = grams;
      }
    }
    if (units.isNotEmpty) {
      entry['units'] = {
        for (final k in units.keys.toList()..sort()) k: units[k],
      };
    }
    final def = r['default_amount']!.trim();
    if (def.isNotEmpty) {
      final parts = def.split(RegExp(r'\s+'));
      final amount = parts.length == 2 ? num.tryParse(parts[0]) : null;
      if (amount == null || amount <= 0) {
        errors.add('$label ($name): default_amount "$def" är ogiltigt');
      } else {
        entry['default'] = {'amount': amount, 'unit': parts[1]};
      }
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

  final aliases = <String, String>{
    for (final e in tierB.entries) e.key: e.value.target,
    for (final e in tierC.entries) e.key: e.value.target,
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

  final text = encodeTable(result.json);
  final json = result.json;
  stdout.writeln(
    'rader: ${result.rows}, ingredients: '
    '${(json['ingredients'] as Map).length}, aliases: '
    '${(json['aliases'] as Map).length}, negligible: '
    '${(json['negligible'] as List).length}, varningar: '
    '${result.warnings.length}',
  );
  final out = File(outputPath);
  if (check) {
    if (!out.existsSync() || out.readAsStringSync() != text) {
      stderr.writeln(
        '$outputPath är inte uppdaterad. Kör: '
        'dart run tools/nutrition_table_build.dart',
      );
      exit(1);
    }
    stdout.writeln('$outputPath är aktuell.');
    return;
  }
  out.writeAsStringSync(text);
}
