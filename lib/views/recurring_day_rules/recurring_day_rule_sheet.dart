// BUT-2490: "Gör fast varje vecka" on a day in the week menu. It opens the same
// cell sheet as the table in "Fasta dagar", with the day chosen and the meal to
// pick.
library;

import 'package:flutter/material.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/recurring_day_rules_viewmodel.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_cell_sheet.dart';

Future<void> showRecurringDayRuleSheet(
  BuildContext context,
  DayOfWeek day,
) async {
  final viewModel = RecurringDayRulesViewModel();
  try {
    await showFixedDayCellSheet(context, viewModel: viewModel, day: day);
  } finally {
    viewModel.dispose();
  }
}
