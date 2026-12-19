import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/utils/allergen_label.dart';

/// Words the "Vad vill du ändra?" cards put around the plan's day, meal and
/// allergen keys.
extension WeekEditLabels on BuildContext {
  /// "Tisdag"; the sentence it sits in decides whether it keeps the capital.
  String weekEditDay(DayOfWeek day) {
    // 2024-01-01 was a Monday.
    final name = DateFormat.EEEE(
      l10n.localeName,
    ).format(DateTime(2024, 1, 1 + day.index));
    return name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);
  }

  String weekEditDayInSentence(DayOfWeek day) => weekEditDay(day).toLowerCase();

  String weekEditAllergens(Iterable<String> keys) =>
      keys.map((k) => allergenLabel(l10n, k).toLowerCase()).join(', ');
}
