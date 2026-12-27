// BUT-2539: the line in an empty week that says which usual week it is, with
// "Byt". Without two or more usual weeks it is the "Fasta dagar" row.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/usual_weeks_service.dart';
import 'package:butlery/viewmodels/menu/usual_weeks_viewmodel.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/menu/recurring_rules_entry_band.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_text.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_weeks_sheets.dart';

class UsualWeekRow extends StatefulWidget {
  const UsualWeekRow({required this.weekStart, this.viewModel, super.key});

  /// The Monday of the week that is shown.
  final DateTime weekStart;

  /// Defaults to one of its own.
  final UsualWeeksViewModel? viewModel;

  @override
  State<UsualWeekRow> createState() => _UsualWeekRowState();
}

class _UsualWeekRowState extends State<UsualWeekRow> {
  late final UsualWeeksViewModel _vm;

  @override
  void initState() {
    super.initState();
    _vm = widget.viewModel ?? UsualWeeksViewModel();
  }

  @override
  void dispose() {
    if (widget.viewModel == null) _vm.dispose();
    super.dispose();
  }

  /// The first day the row speaks for: today in this week, else its Monday.
  DateTime get _from {
    final monday = IsoWeekUtils.weekStartOf(widget.weekStart);
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    return IsoWeekUtils.weekKeyOf(today) == IsoWeekUtils.weekKeyOf(monday)
        ? today
        : monday;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final usual = _vm.usual;
        if (usual == null || usual.weeks.length < 2) {
          return const RecurringRulesEntryBand();
        }
        return _row(context, usual);
      },
    );
  }

  Widget _row(BuildContext context, UsualWeeks usual) {
    final l = context.l10n;
    final from = _from;
    final week = usual.weekAt(from, MealSlot.middag);
    String? changes;
    for (var i = 1; from.weekday + i <= DateTime.daysPerWeek; i++) {
      final date = DateTime(from.year, from.month, from.day + i);
      final then = usual.weekAt(date, MealSlot.middag);
      if (then.id == week.id) continue;
      changes = l.usualWeeksFrom(
        then.name,
        usualWeekdayName(
          DayOfWeek.fromDateTime(date),
          Localizations.localeOf(context).toString(),
        ),
      );
      break;
    }
    return ButleryItemRow(
      key: const ValueKey('usual-week-row'),
      title: week.name,
      subtitle: changes ?? usualWeekEaters(l, week, _vm.roster),
      leadingIcon: ButleryIcons.refreshCw,
      // In line with the rows above it, which have no margin of their own.
      padded: false,
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const RecurringDayRulesView()),
      ),
      trailing: _vm.known?.mayChange ?? false
          ? ActionButtons.textButton(
              context,
              key: const ValueKey('usual-week-swap'),
              label: l.usualWeeksSwap,
              onPressed: () => unawaited(_swap(usual, from)),
            )
          : null,
    );
  }

  /// With two weeks one press turns this calendar week around; with more the
  /// person says which it is.
  Future<void> _swap(UsualWeeks usual, DateTime date) async {
    if (usual.weeks.length > 2) {
      return showPickUsualWeekSheet(context, _vm, date);
    }
    final key = IsoWeekUtils.weekKeyOf(date);
    final String? pick;
    if (usual.pattern != null && usual.byId(usual.picks[key]) == null) {
      pick = usual.picks[key] == UsualWeeks.flip ? null : UsualWeeks.flip;
    } else {
      final shown = usual.weekAt(date, MealSlot.middag).id;
      pick = usual.weeks.firstWhere((w) => w.id != shown).id;
    }
    final result = await _vm.setPick(key, pick);
    if (result != UsualWeeksSave.saved && mounted) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.usualWeeksSaveFailed,
      );
    }
  }
}
