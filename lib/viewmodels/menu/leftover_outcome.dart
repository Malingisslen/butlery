// lib/viewmodels/menu/leftover_outcome.dart

import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// What the latest suggestion did with the evenings of leftovers (BUT-2540),
/// for its receipt. Holds days and numbers only, never why an evening did not
/// fit: that could be someone's allergy.
class LeftoverOutcome {
  const LeftoverOutcome({
    this.placed = const {},
    this.missingDays = const {},
    this.missingCount = 0,
    this.replacedRecipeIds = const {},
  });

  static const none = LeftoverOutcome();

  final Set<DayOfWeek> placed;

  /// The days the wish named ("rester på onsdag") that got no leftovers.
  final Set<DayOfWeek> missingDays;

  /// How many evenings the wish asked for without naming a day ("en dag med
  /// rester") did not fit.
  final int missingCount;

  /// The suggested dishes leftovers took the place of: suggested, never in
  /// the week, so a count of the wish's dishes leaves them out.
  final Set<String> replacedRecipeIds;

  bool get missesSome => missingDays.isNotEmpty || missingCount > 0;
}
