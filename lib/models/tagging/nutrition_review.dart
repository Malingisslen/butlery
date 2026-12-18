import 'package:butlery/core/extensions/default_value_extensions.dart';

/// How the review file rates one row against the three weight sources.
enum NutritionRowVerdict {
  ok,
  flag,
  mixed;

  static NutritionRowVerdict parse(Object? raw) => switch (raw) {
    'flag' => flag,
    'mixed' => mixed,
    _ => ok,
  };
}

/// One comparison of our grams-per-dl against a source's.
class NutritionComparison {
  const NutritionComparison({
    required this.source,
    required this.unit,
    required this.ours,
    required this.theirs,
    required this.foodName,
    required this.deviation,
    required this.flagged,
    required this.approx,
  });

  /// `mvt` (Norway) or `usda` (USA).
  final String source;
  final String unit;
  final String ours;
  final String theirs;
  final String foodName;
  final num deviation;
  final bool flagged;
  final bool approx;

  factory NutritionComparison.fromJson(Map<String, dynamic> j) =>
      NutritionComparison(
        source: (j['src']?.toString()).orEmpty(),
        unit: (j['unit']?.toString()).orEmpty(),
        ours: (j['ours']?.toString()).orEmpty(),
        theirs: (j['g']?.toString()).orEmpty(),
        foodName: (j['name']?.toString()).orEmpty(),
        deviation: j['dev'] is num ? j['dev'] as num : 0,
        flagged: j['flag'] == true,
        approx: j['approx'] == true,
      );
}

/// A row of the nutrition list as the review file shows it. The cells are
/// raw CSV text, so the signature the server compares stays on raw cells.
class NutritionReviewRow {
  const NutritionReviewRow({
    required this.id,
    required this.sig,
    required this.name,
    required this.kind,
    required this.foodId,
    required this.food,
    required this.state,
    required this.gPerDl,
    required this.units,
    required this.check,
    required this.verdict,
    required this.uncompared,
    required this.uses,
    required this.comparisons,
    this.group = '',
    this.extraNames = '',
  });

  final String id;
  final String sig;
  final String name;
  final String group;
  final String kind;
  final String foodId;
  final String food;
  final String state;
  final String gPerDl;
  final String units;
  final String extraNames;
  final String check;
  final NutritionRowVerdict verdict;
  final bool uncompared;
  final int uses;
  final List<NutritionComparison> comparisons;

  bool get isFlagged => verdict == NutritionRowVerdict.flag;

  factory NutritionReviewRow.fromJson(Map<String, dynamic> j) {
    String s(String k) => (j[k]?.toString()).orEmpty();
    final cmp = j['cmp'];
    return NutritionReviewRow(
      id: s('id'),
      sig: s('sig'),
      name: s('name'),
      group: s('group'),
      kind: s('kind'),
      foodId: s('foodId'),
      food: s('food'),
      state: s('state'),
      gPerDl: s('gPerDl'),
      units: s('units'),
      extraNames: s('extra'),
      check: s('check'),
      verdict: NutritionRowVerdict.parse(j['verdict']),
      uncompared: j['uncompared'] == true,
      uses: j['uses'] is num ? (j['uses'] as num).toInt() : 0,
      comparisons: [
        if (cmp is List)
          for (final c in cmp)
            if (c is Map<String, dynamic>) NutritionComparison.fromJson(c),
      ],
    );
  }
}

/// An ingredient with no nutrition row yet.
class NutritionMissingIngredient {
  const NutritionMissingIngredient({required this.id, required this.name});

  final String id;
  final String name;
}

/// The whole review file: rows in file order plus the ingredients that have
/// no row.
class NutritionReviewData {
  const NutritionReviewData({required this.rows, required this.missing});

  final List<NutritionReviewRow> rows;
  final List<NutritionMissingIngredient> missing;

  factory NutritionReviewData.fromJson(Map<String, dynamic> j) {
    final rawRows = j['rows'];
    final rawMissing = j['missing'];
    return NutritionReviewData(
      rows: [
        if (rawRows is List)
          for (final r in rawRows)
            if (r is Map<String, dynamic>) NutritionReviewRow.fromJson(r),
      ],
      missing: [
        if (rawMissing is List)
          for (final m in rawMissing)
            if (m is Map<String, dynamic>)
              NutritionMissingIngredient(
                id: (m['id']?.toString()).orEmpty(),
                name: (m['name']?.toString()).orEmpty(),
              ),
      ],
    );
  }
}

/// A Livsmedelsverket weight kept as a check only (admin-only document).
class NutritionLvRef {
  const NutritionLvRef({
    required this.name,
    required this.unit,
    required this.grams,
    required this.approx,
  });

  final String name;
  final String unit;
  final num grams;
  final bool approx;
}
