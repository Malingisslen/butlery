/// What saving fixed days from the field or a cell sheet came to: which
/// sentences were refused and why, what was left out, and the list to put
/// back for an undo. A refusal saves nothing.
library;

import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';

enum FixedDayFault {
  allergenUnclear,
  dietUnclear,
  dayInText,
  countInText,
  mealConflict,
  nothingUnderstood,
  noDay;

  static FixedDayFault of(FixedDayOutcome outcome) => switch (outcome) {
    FixedDayOutcome.allergenUnclear => allergenUnclear,
    FixedDayOutcome.dietUnclear => dietUnclear,
    FixedDayOutcome.dayInText => dayInText,
    FixedDayOutcome.countInText => countInText,
    FixedDayOutcome.mealConflict => mealConflict,
    FixedDayOutcome.ok ||
    FixedDayOutcome.nothingUnderstood => nothingUnderstood,
  };
}

class FixedDayIssue {
  const FixedDayIssue(this.fault, this.text, {this.meantDiet});

  final FixedDayFault fault;

  /// The sentence, or for an unclear allergen or diet the word that could not be
  /// checked.
  final String text;

  /// The diet the word most likely is, for an unclear diet.
  final String? meantDiet;
}

class FixedDayApply {
  const FixedDayApply({
    required this.saved,
    this.issues = const [],
    this.notUnderstood = const [],
    this.before = const [],
  });

  final bool saved;
  final List<FixedDayIssue> issues;

  /// Words and sentences left out of cells that were saved.
  final List<String> notUnderstood;

  /// The rules as they were before this save.
  final List<RecurringDayRule> before;
}
