// lib/views/hem/hem_party_opener.dart
//
// Opens the party page from Hem's card (BUT-2546).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/party/party_dinner_view.dart';
import 'package:butlery/widgets/menu/household_week_line.dart';

/// The party page draws a week, so Hem reads one for it. It is kept after the
/// page closes, for the Ångra of a party taken away there, until the next
/// opening or [dispose].
class HemPartyOpener {
  HemPartyOpener({
    WeeklyMenuPlanViewModel Function()? week,
    HouseholdWeekViewModel Function()? household,
  }) : _newWeek = week ?? (() => ServiceLocator.get<WeeklyMenuPlanViewModel>()),
       _newHousehold = household ?? createHouseholdWeekViewModel;

  final WeeklyMenuPlanViewModel Function() _newWeek;
  final HouseholdWeekViewModel Function() _newHousehold;

  WeeklyMenuPlanViewModel? _week;
  HouseholdWeekViewModel? _household;
  bool _opening = false;

  Future<void> open(BuildContext context, DayOfWeek day) async {
    if (_opening) return;
    _opening = true;
    try {
      dispose();
      final week = _week = _newWeek();
      final household = _household = _newHousehold();
      await week.loadWeek(clock.now());
      // Before the page: it decides whether this is a teen's read-only week.
      await household.show(week.plan);
      if (!context.mounted || week.isDisposed) return;
      final plan = week.plan;
      if (plan == null || !plan.isPartyOn(day)) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.weeklyPlanReadFailed,
        );
        return;
      }
      partyDishesOn(plan, day).forEach(household.markEntrySeen);
      await openPartyPage(
        context,
        vm: week,
        day: day,
        household: household,
      );
    } finally {
      _opening = false;
    }
  }

  void dispose() {
    _week?.dispose();
    _household?.dispose();
    _week = null;
    _household = null;
  }
}
