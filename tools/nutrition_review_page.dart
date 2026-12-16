/// Builds Malin's private review page for the nutrition table (BUT-2499 del G):
/// every row of `Butlery_Ingredients_NUTRITION.csv` with its food, state,
/// nutrients, weights and how those weights compare with the reference
/// tables, plus the ingredients that have no nutrition row at all.
///
/// ```
/// dart run tools/nutrition_review_page.dart <out-dir>
///     [--lv <refs.csv>] [--no-food <no_food.csv>]
/// ```
///
/// Writes `<out-dir>/index.html` and `<out-dir>/data.json`, which a thread
/// publishes as the private artefact, and prints the counts. `--lv` adds Livsmedelsverket PM 2024, kept out of the public repo
/// because it has no open licence. Free: no AI, no network.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'nutrition_table_build.dart'
    show foodsPath, ingredientsCsvPath, nutritionCsvPath, parseCsv;

const refsPath = 'docs/tagging/data/nutrition_weight_refs.csv';
const templatePath = 'tools/nutrition_review/page.html';
const kitPath = 'design/mockup-kit/examples.html';
const approvalsPath = 'docs/tagging/data/nutrition_malin_approvals.csv';

/// What Malin approves when she marks a row: its food, state, weights and
/// kind. A change to any of them gives a new signature, so an approval or a
/// mark made on the old values no longer counts.
String rowSig(Map<String, String> r) => sha256
    .convert(
      utf8.encode(
        [
          r['lv_food_id'],
          r['state'],
          r['g_per_dl'],
          r['units'],
          r['kind'],
        ].join('|'),
      ),
    )
    .toString()
    .substring(0, 12);

/// Why the approvals and the table disagree: an approved row whose values
/// changed since, a `check=malin` row with no approval, or an approval for a
/// row that is not `check=malin` (or no longer exists). Empty when they agree.
List<String> approvalViolations(
  List<Map<String, String>> rows,
  Map<String, String> approvals,
) {
  final out = <String>[];
  final seen = <String>{};
  for (final r in rows) {
    final key = rowKey(r);
    seen.add(key);
    final sig = approvals[key];
    if (r['check'] == 'malin') {
      if (sig == null) {
        out.add('$key: check=malin utan godkännande');
      } else if (sig != rowSig(r)) {
        out.add('$key: ändrad efter godkännandet');
      }
    } else if (sig != null) {
      out.add('$key: godkännande men check=${r['check']}');
    }
  }
  for (final key in approvals.keys) {
    if (!seen.contains(key)) {
      out.add('$key: godkännande för rad som inte finns');
    }
  }
  return out;
}

/// Row key → signature of every row Malin has approved.
Map<String, String> readApprovals() {
  final f = File(approvalsPath);
  if (!f.existsSync()) return {};
  return {
    for (final r in parseCsv(f.readAsStringSync())) r['key']!: r['sig']!,
  };
}

/// A reference further than this from our weight flags the row.
const flagLimit = 0.15;

/// Swedish headings for the ingredient groups, so the page reads in
/// product terms; an unlisted group shows as written.
const groupLabels = {
  'fat/oil': 'Fett · olja',
  'fat/solid': 'Fett · smör och fast fett',
  'fruit/berry': 'Frukt · bär',
  'fruit/citrus': 'Frukt · citrus',
  'fruit/common': 'Frukt',
  'fruit/dried': 'Frukt · torkad',
  'fruit/exotic': 'Frukt · exotisk',
  'fruit/stone': 'Frukt · stenfrukt',
  'grain/bread': 'Spannmål · bröd',
  'grain/cereal': 'Spannmål · flingor och gryn',
  'grain/flour': 'Spannmål · mjöl',
  'grain/flour/gluten-containing': 'Spannmål · mjöl med gluten',
  'grain/flour/gluten-free': 'Spannmål · glutenfritt mjöl',
  'grain/pasta-bread': 'Spannmål · pasta',
  'grain/whole': 'Spannmål · hela korn och ris',
  'other/baking': 'Övrigt · bakning',
  'other/beverage': 'Övrigt · dryck',
  'other/condiment': 'Övrigt · såser och smaksättare',
  'other/dessert': 'Övrigt · dessert',
  'other/liquid': 'Övrigt · vätska',
  'other/nut-seed': 'Nötter och frön',
  'other/nut-seed/seed': 'Nötter och frön · frön',
  'other/nut-seed/tree-nut': 'Nötter och frön · nötter',
  'other/prepared-meal': 'Övrigt · färdigrätt',
  'other/sweetener': 'Övrigt · sötning',
  'protein/dairy': 'Mejeri',
  'protein/egg': 'Ägg',
  'protein/meat': 'Kött',
  'protein/meat/beef': 'Kött · nöt',
  'protein/meat/game': 'Kött · vilt',
  'protein/meat/lamb': 'Kött · lamm',
  'protein/meat/other': 'Kött · övrigt',
  'protein/meat/pork': 'Kött · gris',
  'protein/meat/poultry': 'Kött · fågel',
  'protein/plant-based': 'Vegetariskt protein',
  'protein/seafood': 'Fisk och skaldjur',
  'protein/seafood/fish': 'Fisk och skaldjur · fisk',
  'protein/seafood/shellfish': 'Fisk och skaldjur · skaldjur',
  'spice': 'Kryddor',
  'spice/blend': 'Kryddor · blandningar',
  'spice/ground': 'Kryddor · malda',
  'spice/herb-dry': 'Kryddor · torkade örter',
  'spice/herb-fresh': 'Kryddor · färska örter',
  'spice/other': 'Kryddor · övrigt',
  'spice/paste': 'Kryddor · pastor',
  'spice/seed': 'Kryddor · fröer',
  'vegetable/cruciferous': 'Grönsaker · kål',
  'vegetable/fruit-veg': 'Grönsaker · fruktgrönsaker',
  'vegetable/leaf': 'Grönsaker · blad',
  'vegetable/legume': 'Grönsaker · baljväxter',
  'vegetable/mushroom': 'Grönsaker · svamp',
  'vegetable/onion-family': 'Grönsaker · lök',
  'vegetable/root': 'Grönsaker · rotfrukter',
  'vegetable/sprout': 'Grönsaker · groddar',
  'vegetable/stem': 'Grönsaker · stjälkar',
};

const sourceNames = {
  'mvt': 'Matvaretabellen (Norge)',
  'usda': 'USDA (USA)',
  'lv': 'Livsmedelsverket PM 2024',
};

class RefValue {
  final String source;
  final String sourceId;
  final String sourceName;
  final bool approx;
  final String unit;
  final double grams;
  final String variant;

  RefValue(
    this.source,
    this.sourceId,
    this.sourceName,
    this.approx,
    this.unit,
    this.grams,
    this.variant,
  );

  static RefValue fromRow(Map<String, String> r) => RefValue(
    r['source']!,
    r['source_id']!,
    r['source_name']!,
    r['approx'] == '1',
    r['unit']!,
    double.parse(r['grams']!),
    r['variant'] ?? '',
  );
}

/// One unit of one row against one source: the variant closest to our weight
/// decides, since the sources list several forms (chopped, sliced, small,
/// large) of the same food.
Map<String, Object?> compareUnit(double ours, List<RefValue> refs) {
  final best = refs.reduce(
    (a, b) => (a.grams - ours).abs() <= (b.grams - ours).abs() ? a : b,
  );
  final dev = (ours - best.grams) / best.grams;
  return {
    'src': best.source,
    'name': best.sourceName,
    'approx': best.approx,
    'g': best.grams,
    'variant': best.variant,
    'all': [for (final r in refs) r.grams],
    'dev': (dev * 100).round(),
    'flag': dev.abs() > flagLimit,
  };
}

/// `flag` when, for some unit, every source that has it is off by more than
/// the limit in the same direction; `mixed` when a source is off but another
/// agrees or they point different ways; `ok` otherwise.
String rowVerdict(List<Map<String, Object?>> cmp) {
  final byUnit = <Object?, List<Map<String, Object?>>>{};
  for (final c in cmp) {
    byUnit.putIfAbsent(c['unit'], () => []).add(c);
  }
  for (final list in byUnit.values) {
    final allOff = list.every((c) => c['flag'] == true);
    final signs = {for (final c in list) (c['dev']! as int) > 0};
    if (allOff && signs.length == 1) return 'flag';
  }
  return cmp.any((c) => c['flag'] == true) ? 'mixed' : 'ok';
}

Map<String, double> ourWeights(Map<String, String> row) {
  final out = <String, double>{};
  final gdl = row['g_per_dl'] ?? '';
  if (gdl.isNotEmpty) out['dl'] = double.parse(gdl);
  for (final part in (row['units'] ?? '').split(';')) {
    final kv = part.split(':');
    if (kv.length == 2) out[kv[0].trim()] = double.parse(kv[1]);
  }
  return out;
}

/// A row's key on the page and in the refs file. Rows that only the
/// nutrition lookup needs carry no ingredient id, so their name stands in.
String rowKey(Map<String, String> r) {
  final id = r['ingredient_id'] ?? '';
  return id.isNotEmpty ? id : 'namn-${r['name']}';
}

Map<String, List<RefValue>> refsByIngredient(String path) {
  final out = <String, List<RefValue>>{};
  for (final r in parseCsv(File(path).readAsStringSync())) {
    out.putIfAbsent(r['ingredient_id']!, () => []).add(RefValue.fromRow(r));
  }
  return out;
}

String kitBlock() {
  final text = File(kitPath).readAsStringSync();
  final start = text.indexOf('<!-- BEGIN GENERATED');
  final endMarker = start < 0 ? -1 : text.indexOf('END GENERATED', start);
  if (endMarker < 0) throw StateError('$kitPath has no generated block');
  final end = text.indexOf('-->', endMarker) + 3;
  return text.substring(start, end);
}

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: dart run tools/nutrition_review_page.dart <out-dir> '
      '[--lv <refs.csv>] [--no-food <no_food.csv>]',
    );
    exit(64);
  }
  final outDir = Directory(args.first)..createSync(recursive: true);
  String? opt(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final nutrition = parseCsv(File(nutritionCsvPath).readAsStringSync());
  final ingredients = {
    for (final r in parseCsv(File(ingredientsCsvPath).readAsStringSync()))
      r['id']!: r,
  };
  final foods = {
    for (final f
        in (jsonDecode(File(foodsPath).readAsStringSync())
                as Map<String, dynamic>)['foods']
            as List)
      (f as Map<String, dynamic>)['id'].toString(): f,
  };
  final refs = refsByIngredient(refsPath);
  final lvPath = opt('--lv');
  if (lvPath != null) {
    refsByIngredient(lvPath).forEach((id, list) {
      refs.putIfAbsent(id, () => []).addAll(list);
    });
  }
  final noFoodNotes = <String, String>{};
  final noFoodPath = opt('--no-food');
  if (noFoodPath != null) {
    for (final r in parseCsv(File(noFoodPath).readAsStringSync())) {
      noFoodNotes[r['ingredient_id']!] = r['note'] ?? '';
    }
  }

  var flagged = 0,
      mixed = 0,
      compared = 0,
      notCompared = 0,
      malin = 0,
      butlery = 0;
  final rows = <Map<String, Object?>>[];
  for (final r in nutrition) {
    final id = rowKey(r);
    final ing = ingredients[id];
    final food = foods[r['lv_food_id']];
    final weights = ourWeights(r);
    final cmp = <Map<String, Object?>>[];
    final bySource = <String, List<RefValue>>{};
    for (final ref in refs[id] ?? const <RefValue>[]) {
      bySource.putIfAbsent('${ref.source}|${ref.unit}', () => []).add(ref);
    }
    for (final w in weights.entries) {
      for (final src in sourceNames.keys) {
        final list = bySource['$src|${w.key}'];
        if (list == null) continue;
        cmp.add({
          'unit': w.key,
          'ours': w.value,
          ...compareUnit(w.value, list),
        });
      }
    }
    final comparable = weights.keys.where(
      (u) => !const {'paket', 'burk', 'påse', 'tub', 'kruka'}.contains(u),
    );
    final verdict = rowVerdict(cmp);
    if (verdict == 'flag') flagged++;
    if (verdict == 'mixed') mixed++;
    if (cmp.isNotEmpty) {
      compared++;
    } else if (comparable.isNotEmpty) {
      notCompared++;
    }
    if (r['check'] == 'malin') malin++;
    if (r['weight_source'] == 'butlery') butlery++;
    rows.add({
      'id': id,
      'sig': rowSig(r),
      'onlyNutrition': (r['ingredient_id'] ?? '').isEmpty,
      'name': r['name'],
      'group': groupLabels[ing?['group']] ?? ing?['group'] ?? '',
      'kind': r['kind'],
      'food': r['lv_food_name'],
      'foodId': r['lv_food_id'],
      'state': r['state'],
      'kcal': food?['kcal'],
      'protein': food?['protein'],
      'fat': food?['fat'],
      'carbs': food?['carbs'],
      'w': weights,
      'def': r['default_amount'],
      'taste': r['to_taste'],
      'extra': r['extra_names'],
      'ws': r['weight_source'],
      'check': r['check'],
      'note': r['note'],
      'cmp': cmp,
      'flag': verdict == 'flag',
      'mixed': verdict == 'mixed',
      'uncompared': cmp.isEmpty && comparable.isNotEmpty,
    });
  }
  int byGroup(Map<String, Object?> a, Map<String, Object?> b) =>
      '${a['group']}\u0000${a['name']}'.compareTo(
        '${b['group']}\u0000${b['name']}',
      );
  rows.sort(byGroup);
  final known = {for (final r in nutrition) rowKey(r)};
  final missing = [
    for (final ing in ingredients.values)
      if (!known.contains(ing['id']))
        {
          'id': ing['id'],
          'name': ing['swedish'],
          'group': groupLabels[ing['group']] ?? ing['group'],
          'note': noFoodNotes[ing['id']] ?? '',
        },
  ];
  final unknownIds = [
    for (final r in nutrition)
      if ((r['ingredient_id'] ?? '').isNotEmpty &&
          !ingredients.containsKey(r['ingredient_id']))
        r['ingredient_id'],
  ];
  final onlyNutrition = rows.where((r) => r['onlyNutrition'] == true).length;

  final summary = {
    'rows': rows.length,
    'flagged': flagged,
    'sourcesDisagree': mixed,
    'compared': compared,
    'notCompared': notCompared,
    'approvedByMalin': malin,
    'weightSetByClaude': butlery,
    'withoutNutritionRow': missing.length,
    'idsNotInIngredients': unknownIds.length,
    'onlyInNutrition': onlyNutrition,
    'sources': [
      'mvt',
      'usda',
      if (lvPath != null) 'lv',
    ].map((s) => sourceNames[s]).toList(),
  };
  File('${outDir.path}/data.json').writeAsStringSync(
    jsonEncode({
      'summary': summary,
      'rows': rows,
      'missing': missing,
      'unknownIds': unknownIds,
      'flagLimit': (flagLimit * 100).round(),
    }),
  );
  final page = File(
    templatePath,
  ).readAsStringSync().replaceFirst('<!--KIT-->', kitBlock());
  File('${outDir.path}/index.html').writeAsStringSync(page);
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(summary));
}
