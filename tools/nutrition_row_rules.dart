/// What one row of the nutrition table may hold. The table builder
/// (`tools/nutrition_table_build.dart`) reads these checks and
/// `functions/src/admin/nutrition-rules.ts` repeats them;
/// `test/fixtures/nutrition/row_rules_cases.json` holds the cases both
/// languages must answer alike.
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';

/// The reasons a cell is refused; the fixture names them by [name].
enum NutritionRowIssue {
  kind,
  state,
  check,
  gPerDl,
  unit,
  defaultAmount,
  toTaste,
}

class NutritionRowRules {
  NutritionRowRules._();

  static const kinds = {'food', 'negligible', 'nonfood'};
  static const states = {
    'ra',
    'kokt',
    'torkad',
    'burk',
    'pulver',
    'fryst',
    'tillagad',
    '-',
  };

  /// Who last set the row's values. Malin's own review is kept apart, in
  /// `docs/tagging/data/nutrition_malin_review.csv`.
  static const checks = {'v1', 'utkast', 'agent'};

  static const minGPerDl = 5;
  static const maxGPerDl = 150;
  static const maxUnits = 12;
  static const maxUnitNameLength = 30;
  static const maxUnitGrams = 5000;

  static final _plainNumber = RegExp(r'^\d+(\.\d+)?$');

  /// A plain decimal ("140", "97.5") as `int` or `double`; null for anything
  /// else, exponents and signs included, so every language reads it alike.
  static num? plainNumber(String text) {
    if (!_plainNumber.hasMatch(text)) return null;
    return int.tryParse(text) ?? double.parse(text);
  }

  /// Grams per decilitre, or null when [text] is outside the allowed range.
  static num? gPerDl(String text) {
    final g = plainNumber(text.trim());
    return g == null || g < minGPerDl || g > maxGPerDl ? null : g;
  }

  /// A unit name a cell can hold without breaking `namn:gram;namn:gram`.
  static bool unitNameOk(String name) =>
      name.isNotEmpty &&
      name.length <= maxUnitNameLength &&
      !name.contains(RegExp(r'[;:,\r\n]'));

  /// The units cell as name → grams in the order written, or null when any
  /// part is not `name:grams` with grams above zero, or a name repeats.
  static Map<String, num>? units(String text) {
    final out = <String, num>{};
    for (final raw in text.split(';')) {
      final part = raw.trim();
      if (part.isEmpty) continue;
      final kv = part.split(':');
      if (kv.length != 2) return null;
      final name = kv[0].trim();
      final grams = plainNumber(kv[1].trim());
      if (!unitNameOk(name) || out.containsKey(name)) return null;
      if (grams == null || grams <= 0 || grams > maxUnitGrams) return null;
      out[name] = grams;
    }
    return out.length > maxUnits ? null : out;
  }

  /// `"<amount> <unit>"`, or null when [text] is not that shape.
  static ({num amount, String unit})? defaultAmount(String text) {
    final parts = text.trim().split(RegExp(r'\s+'));
    if (parts.length != 2) return null;
    final amount = plainNumber(parts[0]);
    if (amount == null || amount <= 0 || amount > maxUnitGrams) return null;
    return (amount: amount, unit: parts[1]);
  }

  /// Every issue in the cells a reviewer can edit, empty when the row may be
  /// written. Blank optional cells pass.
  static List<NutritionRowIssue> check(Map<String, String> row) {
    String cell(String k) => row[k].orEmpty().trim();
    return [
      if (!kinds.contains(cell('kind'))) NutritionRowIssue.kind,
      if (!states.contains(cell('state'))) NutritionRowIssue.state,
      if (!checks.contains(cell('check'))) NutritionRowIssue.check,
      if (cell('g_per_dl').isNotEmpty && gPerDl(cell('g_per_dl')) == null)
        NutritionRowIssue.gPerDl,
      if (units(cell('units')) == null) NutritionRowIssue.unit,
      if (cell('default_amount').isNotEmpty &&
          defaultAmount(cell('default_amount')) == null)
        NutritionRowIssue.defaultAmount,
      if (!const {'', '1'}.contains(cell('to_taste')))
        NutritionRowIssue.toTaste,
    ];
  }
}
