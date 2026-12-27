import 'package:intl/intl.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';

/// [day] as a whole word, "måndag".
String leftoverDayName(AppLocalizations l10n, DayOfWeek day) =>
    // 2026-01-05 is a Monday, so the offset picks the weekday.
    DateFormat.EEEE(l10n.localeName).format(DateTime(2026, 1, 5 + day.index));

/// "Rester från måndag".
String leftoverFromLabel(AppLocalizations l10n, DayOfWeek from) =>
    l10n.leftoverEveningFrom(leftoverDayName(l10n, from));

/// What a screen says about an evening's allergy check; null when it passed.
String? leftoverVerdictLabel(AppLocalizations l10n, LunchboxVerdict? verdict) =>
    switch (verdict) {
      LunchboxVerdict.safe => null,
      LunchboxVerdict.unsafe => l10n.menuAllergenUnsafeAtMeal,
      LunchboxVerdict.unjudged || null => l10n.lunchboxUnjudgedMark,
    };
