import 'package:butlery/models/menu/meal_box.dart';

/// What opening the box list does to one box: lunches already past are folded
/// into the count, and a box empty for [grace] is deleted. Fold and delete
/// never happen to the same box in one pass.
class MealBoxTidyPlan {
  const MealBoxTidyPlan._({
    required this.eatenKeys,
    required this.delete,
    required this.result,
  });

  /// Take keys to fold into the count and remove.
  final List<String> eatenKeys;

  /// The box is empty and has been for the grace period.
  final bool delete;

  /// The box as it stands after the plan; for a delete, the box as it was.
  final MealBox result;

  bool get isNoop => eatenKeys.isEmpty && !delete;

  /// [foldedUpdatedAt] is the `updatedAt` a fold leaves: today for the own box
  /// (it writes one), the stored one for a household's (a tidy never moves it,
  /// so it cannot keep a dormant household alive).
  factory MealBoxTidyPlan.of(
    MealBox box, {
    required DateTime today,
    required Duration grace,
    required DateTime? foldedUpdatedAt,
  }) {
    final eaten = box.pastTakeKeys(today).toList();
    if (eaten.isNotEmpty) {
      final eatenCount = eaten.fold(0, (total, k) => total + box.takes[k]!);
      return MealBoxTidyPlan._(
        eatenKeys: eaten,
        delete: false,
        result: MealBox(
          id: box.id,
          recipeId: box.recipeId,
          recipeTitle: box.recipeTitle,
          location: box.location,
          storedOn: box.storedOn,
          count: (box.count - eatenCount).clamp(0, MealBox.maxCount),
          takes: {...box.takes}..removeWhere((k, _) => eaten.contains(k)),
          updatedAt: foldedUpdatedAt,
          updatedBy: box.updatedBy,
        ),
      );
    }
    final updated = box.updatedAt;
    final stale =
        box.count == 0 &&
        box.takes.isEmpty &&
        updated != null &&
        today.difference(updated) > grace;
    return MealBoxTidyPlan._(eatenKeys: const [], delete: stale, result: box);
  }
}
