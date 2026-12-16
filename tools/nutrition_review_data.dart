/// The review data behind the admin view's Nutrition tab (BUT-2499 del G2):
/// row keys and signatures, Malin's review file, and
/// `docs/tagging/data/naring_granskning.json`, which
/// `tools/nutrition_table_build.dart` writes beside the matching table.
///
/// `functions/src/admin/nutrition-review-data.ts` builds the same bytes; the
/// Cloud Functions unit lane compares both outputs with the committed files.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'nutrition_table_build.dart' show parseCsv;

const reviewPath = 'docs/tagging/data/nutrition_malin_review.csv';
const reviewHeader = 'key,sig,status,comment,at';
const refsPath = 'docs/tagging/data/nutrition_weight_refs.csv';
const reviewDataPath = 'docs/tagging/data/naring_granskning.json';

/// How many verified corpus recipes use each row (`key,uses`), written by
/// `test/corpus/nutrition_row_uses_test.dart`; the tab shows the most used
/// rows first. A row it does not name has 0.
const usesPath = 'docs/tagging/data/nutrition_row_uses.csv';

/// The reference sources the public repo may hold. Livsmedelsverket's
/// volume weights have no open licence and live only in Firestore.
const publicRefSources = ['mvt', 'usda'];

/// A reference further than this from our weight flags the row.
const flagLimit = 0.15;

/// The columns a row's signature covers: everything that changes what the
/// row means or which names it matches.
const sigColumns = [
  'ingredient_id',
  'name',
  'extra_names',
  'kind',
  'lv_food_id',
  'state',
  'g_per_dl',
  'units',
  'default_amount',
  'to_taste',
];

/// A row's key: its ingredient id, or its name for rows only the nutrition
/// lookup needs.
String rowKey(Map<String, String> r) {
  final id = r['ingredient_id'] ?? '';
  return id.isNotEmpty ? id : 'namn-${r['name']}';
}

/// The signature Malin's review is tied to: a change to any of
/// [sigColumns] gives a new one, so a review of the old values stops
/// counting. The cells are hashed as a JSON list, so no separator can be
/// forged by a value.
String rowSig(Map<String, String> r) => sha256
    .convert(utf8.encode(jsonEncode([for (final c in sigColumns) r[c] ?? ''])))
    .toString()
    .substring(0, 12);

/// The signature the private review page put on its marks before the
/// Nutrition tab existed: food, state, weights and kind only.
String legacyRowSig(Map<String, String> r) => sha256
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

/// One CSV cell, quoted only when it has to be.
String csvCell(String v) => RegExp(r'[",\r\n]').hasMatch(v) || v != v.trim()
    ? '"${v.replaceAll('"', '""')}"'
    : v;

final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _control = RegExp(r'[\x00-\x1f\x7f]');

/// Why the review file and the table disagree; empty when they agree. A
/// row reviewed "ok" whose values changed since needs a new look, so it is
/// refused until the review is renewed or removed. A "fel" review may go
/// stale: that is the fix it asked for.
List<String> reviewViolations(
  List<Map<String, String>> rows,
  List<Map<String, String>> review,
) {
  final byKey = {for (final r in rows) rowKey(r): r};
  final out = <String>[];
  final seen = <String>{};
  for (final e in review) {
    final key = e['key'] ?? '';
    final row = byKey[key];
    final status = e['status'] ?? '';
    if (!seen.add(key)) out.add('$key: granskad två gånger');
    if (row == null) {
      out.add('$key: granskning för rad som inte finns');
    } else if (status == 'ok' && e['sig'] != rowSig(row)) {
      out.add('$key: ändrad efter granskningen');
    }
    if (status != 'ok' && status != 'fel') {
      out.add('$key: status "$status" är ogiltig');
    }
    if (status == 'fel' && (e['comment'] ?? '').trim().isEmpty) {
      out.add('$key: "fel" utan kommentar');
    }
    if (_control.hasMatch(e['comment'] ?? '')) {
      out.add('$key: kommentaren har styrtecken');
    }
    if (!_date.hasMatch(e['at'] ?? '')) out.add('$key: datum saknas');
  }
  return out;
}

/// Dart's `round()`: halves away from zero, written out so the TypeScript
/// copy cannot drift to `Math.round`.
int roundHalfAway(double x) =>
    x < 0 ? -((-x + 0.5).floor()) : (x + 0.5).floor();

/// Our weights as written: `dl` from g_per_dl, then each unit in order.
List<(String, String)> ourWeights(Map<String, String> r) => [
  if ((r['g_per_dl'] ?? '').trim().isNotEmpty) ('dl', r['g_per_dl']!.trim()),
  for (final part in (r['units'] ?? '').split(';'))
    if (part.split(':').length == 2)
      (part.split(':')[0].trim(), part.split(':')[1].trim()),
];

/// A weight as written in the refs file: a plain positive decimal, or the
/// build stops.
double _grams(String text) {
  final g = double.parse(text);
  if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(text) || g <= 0) {
    throw FormatException('vikten "$text" är inte ett positivt tal');
  }
  return g;
}

/// One unit against one source: the variant closest to our weight decides.
Map<String, Object?> compareUnit(
  String unit,
  String ours,
  String src,
  List<Map<String, String>> refs,
) {
  final o = _grams(ours);
  var best = refs.first;
  for (final r in refs.skip(1)) {
    final d = (_grams(r['grams']!) - o).abs();
    if (d < (_grams(best['grams']!) - o).abs()) best = r;
  }
  final g = _grams(best['grams']!);
  final dev = (o - g) / g;
  return {
    'unit': unit,
    'src': src,
    'ours': ours,
    'g': best['grams'],
    'name': best['source_name'],
    'variant': best['variant'] ?? '',
    'approx': best['approx'] == '1',
    'all': [for (final r in refs) r['grams']],
    'dev': roundHalfAway(dev * 100),
    'flag': dev.abs() > flagLimit,
  };
}

/// `flag` when, for some unit, every source is off by more than the limit
/// in the same direction; `mixed` when a source is off but not all agree.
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

int _byGroupNameKey(Map<String, Object?> a, Map<String, Object?> b) {
  for (final k in const ['group', 'name', 'id']) {
    final c = (a[k]! as String).compareTo(b[k]! as String);
    if (c != 0) return c;
  }
  return 0;
}

/// `naring_granskning.json`: one line per row, so a change reads as a diff.
String buildReviewData({
  required String nutritionCsv,
  required String ingredientsCsv,
  required String refsCsv,
  required String reviewCsv,
  required String usesCsv,
}) {
  final rows = parseCsv(nutritionCsv);
  final uses = {
    for (final u in parseCsv(usesCsv)) u['key']!: int.parse(u['uses']!),
  };
  final groups = {
    for (final r in parseCsv(ingredientsCsv)) r['id']!.trim(): r,
  };
  final refs = <String, List<Map<String, String>>>{};
  for (final r in parseCsv(refsCsv)) {
    if (!publicRefSources.contains(r['source'])) continue;
    refs
        .putIfAbsent(
          '${r['ingredient_id']}|${r['source']}|${r['unit']}',
          () => [],
        )
        .add(r);
  }
  final review = {for (final e in parseCsv(reviewCsv)) e['key']!: e};

  var flagged = 0, mixed = 0, compared = 0, uncompared = 0;
  var ok = 0, fel = 0, changed = 0;
  final out = <Map<String, Object?>>[];
  final keys = <String>{};
  for (final r in rows) {
    final key = rowKey(r);
    if (!keys.add(key)) throw FormatException('raden "$key" finns två gånger');
    final sig = rowSig(r);
    final cmp = <Map<String, Object?>>[];
    final weights = ourWeights(r);
    for (final (unit, ours) in weights) {
      for (final src in publicRefSources) {
        final list = refs['$key|$src|$unit'];
        if (list != null) cmp.add(compareUnit(unit, ours, src, list));
      }
    }
    final verdict = rowVerdict(cmp);
    final isUncompared =
        cmp.isEmpty &&
        weights.any(
          (w) =>
              !const {'paket', 'burk', 'påse', 'tub', 'kruka'}.contains(w.$1),
        );
    if (verdict == 'flag') flagged++;
    if (verdict == 'mixed') mixed++;
    if (cmp.isNotEmpty) compared++;
    if (isUncompared) uncompared++;
    final e = review[key];
    final current = e != null && e['sig'] == sig;
    if (e != null && !current) changed++;
    if (current && e['status'] == 'ok') ok++;
    if (current && e['status'] == 'fel') fel++;
    final id = r['ingredient_id'] ?? '';
    out.add({
      'id': key,
      'sig': sig,
      'onlyNutrition': id.isEmpty,
      'name': r['name'],
      'group': (groups[id]?['group'] ?? '').trim(),
      'kind': r['kind'],
      'foodId': r['lv_food_id'],
      'food': r['lv_food_name'],
      'state': r['state'],
      'gPerDl': r['g_per_dl'],
      'units': r['units'],
      'def': r['default_amount'],
      'taste': r['to_taste'],
      'extra': r['extra_names'],
      'ws': r['weight_source'],
      'check': r['check'],
      'note': r['note'],
      'cmp': cmp,
      'verdict': verdict,
      'uncompared': isUncompared,
      'review': e == null
          ? null
          : {
              'status': e['status'],
              'comment': e['comment'],
              'at': e['at'],
              'current': current,
            },
      'uses': uses[key] ?? 0,
    });
  }
  out.sort(_byGroupNameKey);
  final known = {for (final r in rows) rowKey(r)};
  final missing = [
    for (final ing in groups.values)
      if (ing['id']!.trim().isNotEmpty && !known.contains(ing['id']!.trim()))
        <String, Object?>{
          'id': ing['id']!.trim(),
          'name': ing['swedish']!.trim(),
          'group': ing['group']!.trim(),
        },
  ]..sort(_byGroupNameKey);
  final summary = {
    'rows': out.length,
    'flagged': flagged,
    'sourcesDisagree': mixed,
    'compared': compared,
    'uncompared': uncompared,
    'reviewedOk': ok,
    'reviewedWrong': fel,
    'reviewChanged': changed,
    'withoutNutritionRow': missing.length,
    'onlyInNutrition': out.where((r) => r['onlyNutrition'] == true).length,
  };
  String lines(List<Map<String, Object?>> list) =>
      list.isEmpty ? '[]' : '[\n${list.map(jsonEncode).join(',\n')}\n]';
  return '{"version":1,"generatedFrom":"tools/nutrition_table_build.dart",'
      '"flagLimit":${(flagLimit * 100).round()},'
      '"summary":${jsonEncode(summary)},\n'
      '"rows":${lines(out)},\n'
      '"missing":${lines(missing)}}\n';
}
