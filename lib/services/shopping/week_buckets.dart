import 'package:butlery/models/unified/shopping_dish_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';

/// A row on the list that no sync changes: ticked, or changed by hand. It
/// answers for the food in the weeks it is for (BUT-2548).
class SettledRow {
  const SettledRow({
    required this.weeks,
    required this.part,
    required this.ticked,
    required this.at,
    required this.dishes,
    this.elsewhere = false,
  });

  final ShoppingWeeks weeks;

  /// `ShoppingItemOrigins.part`.
  final int part;
  final bool ticked;

  /// When it was ticked, null when the row does not say.
  final DateTime? at;

  /// The dishes on the row, each naming its week.
  final List<ShoppingItemOrigin> dishes;

  /// On another of the person's own lists than the one written to.
  final bool elsewhere;
}

/// Weeks of a food bought as one row. [settled] is the row already on the
/// list for them, null when the food is still to buy.
typedef WeekBucket = ({Set<String> weeks, SettledRow? settled});

/// Which weeks share a row, for food that keeps. Pure.
///
/// The food is one row for all its weeks until a row for some of them is
/// ticked or changed by hand. That row then answers for its weeks, and the
/// others are bought beside it.
abstract final class WeekBuckets {
  /// A purchase of a fresh food as one number: the same part of two weeks is
  /// two purchases.
  static int purchaseOf(String week, int part) =>
      ShoppingWeeks.ordinalOf(week) * 100 + part;

  /// [needed] are the weeks with a dish for the food, among [computed].
  static List<WeekBucket> of({
    required Set<String> needed,
    required List<String> computed,
    required List<SettledRow> settled,
  }) {
    final buckets = <WeekBucket>[];
    final left = {...needed};
    for (final row in [...settled]..sort(_tickedFirst)) {
      final its = left.where(row.weeks.contains).toSet();
      if (its.isEmpty) continue;
      left.removeAll(its);
      buckets.add((weeks: its, settled: row));
    }
    // A row is stored as first and last week, so one row never spans a week
    // that another row answers for.
    var run = <String>{};
    void close() {
      if (run.isNotEmpty) buckets.add((weeks: run, settled: null));
      run = {};
    }

    for (final week in computed) {
      if (left.contains(week)) {
        run.add(week);
      } else if (settled.any((row) => row.weeks.contains(week))) {
        close();
      }
    }
    close();
    return buckets;
  }

  static int _tickedFirst(SettledRow a, SettledRow b) {
    if (a.ticked != b.ticked) return a.ticked ? -1 : 1;
    final (first, second) = (a.at, b.at);
    if (first == null || second == null) {
      return first == second ? 0 : (first == null ? -1 : 1);
    }
    return first.compareTo(second);
  }
}
