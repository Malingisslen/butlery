// BUT-2490: the band at the top of the week menu that opens "Fasta dagar".
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/di/meal_box_feature_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

/// Opens the rule list; says in one line what a suggested week starts from.
class RecurringRulesEntryBand extends StatefulWidget {
  const RecurringRulesEntryBand({this.usualWeek, this.mealBoxesOn, super.key});

  /// Defaults to the app's one [UsualWeekDays].
  final UsualWeekDays? usualWeek;

  /// Defaults to the meal-box switch.
  final bool Function()? mealBoxesOn;

  @override
  State<RecurringRulesEntryBand> createState() =>
      _RecurringRulesEntryBandState();
}

class _RecurringRulesEntryBandState extends State<RecurringRulesEntryBand> {
  OwnProfileReader? _userService;
  UsualWeekDays? _days;
  late final bool _boxes;

  @override
  void initState() {
    super.initState();
    _userService = ServiceLocator.tryGet<OwnProfileReader>()
      ?..addListener(_onChanged);
    _days = widget.usualWeek ?? ServiceLocator.tryGet<UsualWeekDays>();
    _days?.addListener(_onChanged);
    final days = _days;
    if (days != null) unawaited(days.ensureLoaded());
    _boxes = (widget.mealBoxesOn ?? mealBoxesEnabled)();
  }

  @override
  void dispose() {
    _userService?.removeListener(_onChanged);
    _days?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final days = _days;
    return ButleryListRow(
      label: context.l10n.recurringRulesTitle,
      // Nothing until the stored days are read, so the defaults never show as
      // the person's own choice.
      subtitle: days == null || !days.isLoaded
          ? null
          : usualWeekSummary(
              context.l10n,
              dinnerDays: days.dinnerDays,
              lunchboxDays: _boxes ? days.lunchboxDays : const {},
              rules:
                  _userService?.currentUserProfile?.recurringDayRules ??
                  const [],
            ),
      leading: ButleryIcons.refreshCw,
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const RecurringDayRulesView()),
      ),
    );
  }
}

/// "Middag alla dagar · matlåda fre, lör · fisk mån". A paused fixed day is
/// left out, and so is the lunchbox part when no day has one.
String usualWeekSummary(
  AppLocalizations l, {
  required Set<DayOfWeek> dinnerDays,
  required Set<DayOfWeek> lunchboxDays,
  required List<RecurringDayRule> rules,
}) {
  String list(Set<DayOfWeek> days) {
    if (days.length == DayOfWeek.values.length) {
      return l.usualWeekSummaryAllDays;
    }
    if (days.isEmpty) return l.usualWeekSummaryNoDay;
    return [
      for (final day in DayOfWeek.values)
        if (days.contains(day)) day.displayLabel,
    ].join(', ');
  }

  final active = [...rules.where((r) => r.isActive)]
    ..sort((a, b) {
      final byDay = a.day.index.compareTo(b.day.index);
      return byDay != 0 ? byDay : a.meal.index.compareTo(b.meal.index);
    });
  return [
    l.usualWeekSummaryDinner(list(dinnerDays)),
    if (lunchboxDays.isNotEmpty) l.usualWeekSummaryLunchbox(list(lunchboxDays)),
    for (final rule in active)
      '${_lowerFirst(rule.text)} ${rule.day.displayLabel}',
  ].join(' · ');
}

String _lowerFirst(String text) =>
    text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);
