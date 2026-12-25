import 'package:butlery/core/utils/serialization_utils.dart';

enum FoodCorrectionKind { ingredient, food, allergen, diet }

/// What the app answered, or was told to answer, about an allergen or diet.
enum FoodCorrectionState { contains, free, unknown }

/// One counted correction
/// (`analytics/ingredients/food_corrections/{sha256}`, BUT-2483). It says
/// nothing about who sent it.
class FoodCorrection {
  const FoodCorrection({
    required this.id,
    required this.name,
    required this.kind,
    required this.target,
    required this.count,
    required this.lastSeenDay,
    this.from,
    this.to,
  });

  final String id;

  /// Free text from a phone: shown as plain text, never interpreted.
  final String name;
  final FoodCorrectionKind kind;

  /// Registry id, food number, allergen or diet, by [kind].
  final String target;

  /// Set for [FoodCorrectionKind.allergen] and [FoodCorrectionKind.diet].
  final FoodCorrectionState? from;
  final FoodCorrectionState? to;

  /// Submissions, not people.
  final int count;
  final String lastSeenDay;

  /// Whether applying it would take an allergen away from an ingredient, or
  /// drop the doubt about one.
  bool get removesAllergen =>
      kind == FoodCorrectionKind.allergen &&
      (from == FoodCorrectionState.contains ||
          (from == FoodCorrectionState.unknown &&
              to == FoodCorrectionState.free));

  static final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Null for a document that is not a whole correction.
  static FoodCorrection? tryParse(String id, Map<String, dynamic> data) {
    final name = SerializationUtils.safeString(data, 'name');
    final target = SerializationUtils.safeString(data, 'target');
    final kind = FoodCorrectionKind.values.asNameMap()[data['kind']];
    final count = SerializationUtils.safeInt(data, 'count');
    final day = SerializationUtils.safeString(data, 'lastSeenDay');
    if (name.isEmpty ||
        target.isEmpty ||
        kind == null ||
        count < 1 ||
        !_day.hasMatch(day)) {
      return null;
    }
    FoodCorrectionState? from;
    FoodCorrectionState? to;
    if (kind == FoodCorrectionKind.allergen ||
        kind == FoodCorrectionKind.diet) {
      final parts = SerializationUtils.safeString(
        data,
        'direction',
      ).split('->');
      if (parts.length != 2) return null;
      final states = FoodCorrectionState.values.asNameMap();
      from = states[parts[0]];
      to = states[parts[1]];
      if (from == null || to == null || from == to) return null;
    }
    return FoodCorrection(
      id: id,
      name: name,
      kind: kind,
      target: target,
      from: from,
      to: to,
      count: count,
      lastSeenDay: day,
    );
  }
}
