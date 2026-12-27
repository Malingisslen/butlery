/// "Vilken dag är bjudningen?": the days a party can be made on or moved to.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

/// The date of [day] in [plan]'s week.
DateTime partyDate(WeeklyMenuPlan plan, DayOfWeek day) {
  final monday = plan.weekStartDate;
  return DateTime(monday.year, monday.month, monday.day + day.index);
}

/// "lördag".
String partyDayName(
  BuildContext context,
  WeeklyMenuPlan plan,
  DayOfWeek day,
) => DateFormat.EEEE(
  Localizations.localeOf(context).toString(),
).format(partyDate(plan, day));

Future<DayOfWeek?> showPartyDaySheet(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required String title,
  required List<DayOfWeek> days,
}) {
  final plan = vm.plan;
  if (plan == null) return Future.value();
  final now = clock.now();
  String label(BuildContext context, DayOfWeek day) {
    final date = partyDate(plan, day);
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return context.l10n.weeklyMenuTodayBadge;
    }
    return toBeginningOfSentenceCase(partyDayName(context, plan, day));
  }

  return showButlerySheet<DayOfWeek>(
    context: context,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppDimensions.space16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ButlerySheetHeader(title: title),
            const SizedBox(height: AppDimensions.space8),
            ButlerySheetCard(
              rows: [
                for (final day in days)
                  ButleryItemRow(
                    key: ValueKey('party-day-${day.name}'),
                    title: label(sheet, day),
                    subtitle: switch (plan.entryAt(day, MealSlot.middag)) {
                      final entry? => vm.entryTitle(entry),
                      null => null,
                    },
                    showChevron: true,
                    onTap: () => Navigator.of(sheet).pop(day),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
