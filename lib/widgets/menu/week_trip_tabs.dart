/// "Hushållets vecka" / "Min resa" over the week menu's calendar (hushållet
/// del 5b, mockup scene "Bortrest").
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

/// Drawn only while the signed-in person's own trip (the device copy)
/// touches the shown week of their household; nothing otherwise. On "Min
/// resa" a line names the trip's days in the week and a band says whose
/// week and list it is. Every text wraps, so it holds at 200 % text.
class WeekTripTabs extends StatelessWidget {
  const WeekTripTabs({super.key});

  static const Key tabsKey = ValueKey('veckomeny-trip-tabs');
  static const Key lineKey = ValueKey('veckomeny-trip-line');
  static const Key bandKey = ValueKey('veckomeny-trip-band');

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<WeeklyMenuPlanViewModel>();
    final days = vm.tripDays;
    if (days.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: AppDimensions.responsiveContentPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppDimensions.space8,
        children: [
          UnderlineTabs<WeekPlanView>(
            key: tabsKey,
            values: WeekPlanView.values,
            labelOf: (view) => switch (view) {
              WeekPlanView.household => l10n.weeklyMenuTripTabHousehold,
              WeekPlanView.trip => l10n.weeklyMenuTripTabTrip,
            },
            selected: vm.weekView,
            onChanged: (view) => unawaited(vm.showWeekView(view)),
          ),
          if (vm.onTrip) ...[
            Text(
              l10n.weeklyMenuTripLine(
                tripDaysLabel(context, vm.currentWeekStart, days),
              ),
              key: lineKey,
              style: AppTextStyles.labelMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            ButleryOutlinedBox(
              key: bandKey,
              color: cs.surfaceContainerHighest,
              radius: AppDimensions.radiusControl,
              padding: const EdgeInsets.all(AppDimensions.space12),
              child: Text(
                l10n.weeklyMenuTripBand,
                style: AppTextStyles.bodySmall.copyWith(color: cs.onSurface),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// [days] of the week of [weekStart] as the locale's weekday abbreviations:
/// one day alone, otherwise the first and the last ("tis–tors"). A trip is
/// one run of days, so the days between are the trip's too.
String tripDaysLabel(
  BuildContext context,
  DateTime weekStart,
  Set<DayOfWeek> days,
) {
  final short = DateFormat.E(Localizations.localeOf(context).toString());
  final sorted = days.toList()..sort((a, b) => a.index.compareTo(b.index));
  String name(DayOfWeek day) =>
      short.format(weekStart.add(Duration(days: day.index)));
  if (sorted.length == 1) return name(sorted.first);
  return context.l10n.weeklyMenuTripDays(name(sorted.first), name(sorted.last));
}
