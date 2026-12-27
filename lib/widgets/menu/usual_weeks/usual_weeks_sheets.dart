// BUT-2539: the flows that add, change and switch between usual weeks.
// A new pair is saved once, when its last sheet is confirmed.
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
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_change_sheet.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_names_sheet.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_sheet.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_text.dart';

/// The weeks a chain of sheets was opened on. A save refused because someone
/// else saved first moves it on, so that pressing again writes over theirs.
class _Basis {
  _Basis(this.known);

  UsualWeeksKnown known;

  Future<String?> save(
    BuildContext context,
    UsualWeeksViewModel vm,
    UsualWeeks? Function(UsualWeeks? current) change,
  ) async {
    final l = context.l10n;
    switch (await vm.save(change, basis: known)) {
      case UsualWeeksSave.saved:
        return null;
      case UsualWeeksSave.changedMeanwhile:
        known = vm.known ?? known;
        return l.usualWeeksChangedMeanwhile;
      case UsualWeeksSave.refused || UsualWeeksSave.failed:
        return l.usualWeeksSaveFailed;
    }
  }

  /// Said before the first save that shares weeks with the household.
  String? sharedNotice(BuildContext context) =>
      known.household != null && !known.isShared && known.mayShare
      ? context.l10n.usualWeeksSharedNotice
      : null;
}

Future<T?> _sheet<T>(BuildContext context, Widget child) =>
    showButlerySheet<T>(context: context, builder: (_) => child);

/// [current] with [week] in it, or null when the weeks are gone or full.
UsualWeeks? _with(UsualWeeks? current, NamedUsualWeek week) =>
    current == null ||
        (current.byId(week.id) == null &&
            current.weeks.length >= UsualWeeks.maxWeeks)
    ? null
    : current.withWeek(week);

bool _hasFamily(UsualWeeksViewModel vm) => (vm.roster?.length ?? 0) > 1;

/// "Fler vanliga veckor": two names, what goes for the second, and when they
/// change. [boxes] is whether lunchboxes are on.
Future<void> showNewUsualWeeksSheets(
  BuildContext context,
  UsualWeeksViewModel vm, {
  required bool boxes,
}) async {
  final known = vm.known;
  final days = vm.days;
  if (known == null || days == null) return;
  final basis = _Basis(known);
  final l = context.l10n;
  final names = await _sheet<List<String>>(
    context,
    UsualNamesSheet(
      title: l.usualWeeksTwoTitle,
      action: l.usualWeeksNext,
      notice: basis.sharedNotice(context),
      fields: [
        (label: l.usualWeeksCurrentLabel, start: l.usualWeeksDefaultFirst),
        (label: l.usualWeeksOtherLabel, start: l.usualWeeksDefaultSecond),
      ],
    ),
  );
  if (names == null || !context.mounted) return;

  final saved = known.usual?.weeks.first;
  final count = _hasFamily(vm) ? null : saved?.count ?? usualDefaultCount;
  final first =
      (saved ??
              NamedUsualWeek(
                id: vm.newId(),
                name: names.first,
                dinnerDays: days.dinnerDays,
                lunchboxDays: days.lunchboxDays,
              ))
          .copyWith(
            name: names.first,
            // "Fasta dagar" shows the phone's days, so those are this week's.
            dinnerDays: days.dinnerDays,
            lunchboxDays: days.lunchboxDays,
            count: () => count,
          );
  final second = await _sheet<NamedUsualWeek>(
    context,
    UsualWeekSheet(
      week: NamedUsualWeek(
        id: vm.newId(),
        name: names.last,
        dinnerDays: first.dinnerDays,
        lunchboxDays: first.lunchboxDays,
        count: first.count,
      ),
      vm: vm,
      boxes: boxes,
      action: l.usualWeeksNext,
    ),
  );
  if (second == null || !context.mounted) return;

  final pair = UsualWeeks(
    weeks: [first, second],
    leftoverDinners: days.leftoverDinners,
  );
  await _sheet<void>(
    context,
    UsualChangeSheet(
      weeks: [first, second],
      current: null,
      notice: basis.sharedNotice(context),
      onDone: (sheet, choice) =>
          basis.save(sheet, vm, (_) => choice.applyTo(pair)),
    ),
  );
}

/// "Ny vecka", a third or fourth that is chosen by hand.
Future<void> showAddUsualWeekSheets(
  BuildContext context,
  UsualWeeksViewModel vm, {
  required bool boxes,
}) async {
  final known = vm.known;
  if (known == null || known.usual == null) return;
  final basis = _Basis(known);
  final l = context.l10n;
  final names = await _sheet<List<String>>(
    context,
    UsualNamesSheet(
      title: l.usualWeeksNewWeek,
      action: l.usualWeeksNext,
      fields: [(label: l.usualWeeksNameLabel, start: '')],
      hint: l.usualWeeksNameHint,
    ),
  );
  if (names == null || !context.mounted) return;
  await _sheet<NamedUsualWeek>(
    context,
    UsualWeekSheet(
      week: NamedUsualWeek(
        id: vm.newId(),
        name: names.first,
        dinnerDays: DayOfWeek.values.toSet(),
        count: _hasFamily(vm) ? null : usualDefaultCount,
      ),
      vm: vm,
      boxes: boxes,
      action: l.usualWeeksDone,
      notice: basis.sharedNotice(context),
      onDone: (sheet, week) => basis.save(sheet, vm, (now) => _with(now, week)),
    ),
  );
}

/// One usual week: who eats, which days, its name, and taking it away.
Future<void> showUsualWeekSheet(
  BuildContext context,
  UsualWeeksViewModel vm,
  String weekId, {
  required bool boxes,
}) async {
  final known = vm.known;
  final usual = known?.usual;
  final week = usual?.byId(weekId);
  if (known == null || usual == null || week == null) return;
  final basis = _Basis(known);
  final l = context.l10n;
  final ownReturn =
      known.isShared && usual.weeks.length == 2 && known.own.usual != null;
  NamedUsualWeek? renaming;
  var remove = false;
  await _sheet<NamedUsualWeek>(
    context,
    UsualWeekSheet(
      week: week,
      vm: vm,
      boxes: boxes,
      action: l.usualWeeksDone,
      notice: ownReturn ? l.usualWeeksOwnReturn : basis.sharedNotice(context),
      onDone: (sheet, next) => next == week
          ? Future.value()
          : basis.save(sheet, vm, (now) => _with(now, next)),
      onRename: (draft) => renaming = draft,
      onRemove: () => remove = true,
    ),
  );
  if (!context.mounted) return;
  if (renaming case final draft?) {
    await _sheet<void>(
      context,
      UsualNamesSheet(
        title: l.usualWeeksRename,
        action: l.usualWeeksSaveName,
        notice: basis.sharedNotice(context),
        fields: [(label: l.usualWeeksNameLabel, start: draft.name)],
        onDone: (sheet, names) => basis.save(
          sheet,
          vm,
          (now) => _with(now, draft.copyWith(name: names.first)),
        ),
      ),
    );
  } else if (remove) {
    await _removeWeek(context, vm, basis, week);
  }
}

Future<void> _removeWeek(
  BuildContext context,
  UsualWeeksViewModel vm,
  _Basis basis,
  NamedUsualWeek week,
) async {
  final before = basis.known.usual!;
  var next = before.without(week.id);
  if (next.weeks.length == 1) {
    // A single usual week shows no people, so nobody may stay away unseen.
    next = next.withWeek(
      next.weeks.first.copyWith(away: const {}, count: () => null),
    );
  }
  final removed = context.l10n.usualWeeksRemoved(week.name);
  final error = await basis.save(context, vm, (_) => next);
  if (error == null && next.weeks.length == 1) {
    _keepDays(vm, next.weeks.first);
  }
  if (!context.mounted) return;
  if (error != null) {
    SnackBarUtils.showFailure(context, what: error);
    return;
  }
  SnackBarUtils.showUndo(
    context,
    removed,
    onUndo: () async {
      final now = vm.known;
      final result = now == null
          ? UsualWeeksSave.failed
          : await vm.save((_) => before, basis: now);
      if (result != UsualWeeksSave.saved && context.mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.usualWeeksSaveFailed,
        );
      }
    },
  );
}

/// The week that is left is the one "Fasta dagar" shows again.
void _keepDays(UsualWeeksViewModel vm, NamedUsualWeek week) {
  final days = vm.days;
  if (days == null) return;
  for (final day in DayOfWeek.values) {
    if (days.dinnerDays.contains(day) != week.dinnerDays.contains(day)) {
      days.toggleDinnerDay(day);
    }
    if (days.lunchboxDays.contains(day) != week.lunchboxDays.contains(day)) {
      days.toggleLunchboxDay(day);
    }
  }
}

/// "När byter ni vecka?"
Future<void> showUsualWeekChangeSheet(
  BuildContext context,
  UsualWeeksViewModel vm,
) async {
  final known = vm.known;
  final usual = known?.usual;
  if (known == null || usual == null || usual.weeks.length < 2) return;
  final basis = _Basis(known);
  final pattern = usual.pattern;
  // Weeks picked by hand: the running one is named first, so that taking
  // turns starts from it.
  final running = usual.weekAt(clock.now(), MealSlot.middag);
  final pair = pattern == null
      ? [running, usual.weeks.firstWhere((w) => w.id != running.id)]
      : [usual.byId(pattern.first)!, usual.byId(pattern.second)!];
  await _sheet<void>(
    context,
    UsualChangeSheet(
      weeks: pair,
      current: usual,
      notice: basis.sharedNotice(context),
      onDone: (sheet, choice) => choice.changes(usual)
          ? basis.save(
              sheet,
              vm,
              (now) =>
                  now != null && choice.fits(now) ? choice.applyTo(now) : null,
            )
          : Future.value(),
    ),
  );
}

/// "Vilken vecka är det?", for the calendar week of [date].
Future<void> showPickUsualWeekSheet(
  BuildContext context,
  UsualWeeksViewModel vm,
  DateTime date,
) async {
  final usual = vm.usual;
  if (usual == null) return;
  final picked = await showButlerySheet<String>(
    context: context,
    builder: (sheet) => ButlerySheetFrame(
      title: sheet.l10n.usualWeeksPickTitle,
      child: RadioGroup<String>(
        groupValue: usual.weekAt(date, MealSlot.middag).id,
        onChanged: (id) => Navigator.of(sheet).pop(id),
        child: ButlerySheetCard(
          margin: false,
          rows: [
            for (final week in usual.weeks)
              ButleryRadioRow<String>(
                title: week.name,
                subtitle: usualWeekEaters(sheet.l10n, week, vm.roster),
                value: week.id,
              ),
          ],
        ),
      ),
    ),
  );
  if (picked == null) return;
  final result = await vm.setPick(IsoWeekUtils.weekKeyOf(date), picked);
  if (result != UsualWeeksSave.saved && context.mounted) {
    SnackBarUtils.showFailure(context, what: context.l10n.usualWeeksSaveFailed);
  }
}
