// lib/views/hem/hem_not_tonight.dart
//
// "Inte i kväll": the button's action, the band that says where the dinner
// went (with Ändra and Ångra), and the sheet Ändra opens.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/hem/hem_dinner_mover.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/layout/heading_actions_row.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/menu/next_week/next_week_messages.dart';

String hemDayName(BuildContext context, DayOfWeek day) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  // 2024-01-01 is a Monday.
  return DateFormat('EEEE', locale).format(DateTime(2024, 1, day.isoWeekday));
}

void _report(BuildContext context, HemMoveResult result) {
  final l10n = context.l10n;
  // "Nästa vecka" could not ask for the dish: the dinner stays.
  if (result.mark case final mark? when !mark.stands) {
    showNextWeekMarkFailure(context, mark);
    return;
  }
  if (result.markKept case final kept?) {
    SnackBarUtils.showInfo(context, l10n.nextWeekStillMarked(kept.title));
  }
  switch (result.status) {
    case HemMoveStatus.noDay:
    case HemMoveStatus.readFailed:
      SnackBarUtils.showFailure(context, what: l10n.weeklyPlanReadFailed);
    case HemMoveStatus.saveFailed:
    case HemMoveStatus.unchanged:
      SnackBarUtils.showFailure(context, what: l10n.weeklyMenuSaveFailed);
    case HemMoveStatus.moved:
    case HemMoveStatus.busy:
      break;
  }
}

/// The button: the app picks the day; the band then offers Ändra and Ångra.
Future<void> moveTonightDinner(
  BuildContext context,
  HemDinnerMover mover,
) async {
  final result = await mover.moveTonight();
  if (!context.mounted) return;
  if (result.status == HemMoveStatus.noDay) {
    await _pickByHand(context, mover);
    return;
  }
  _report(context, result);
}

/// The app found no evening that fits: the person picks a later day, or
/// strikes the dinner.
Future<void> _pickByHand(BuildContext context, HemDinnerMover mover) async {
  final days = mover.pickableDays;
  final picked = await showButlerySheet<Object>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
            child: ButlerySheetHeader(title: sheet.l10n.hemNotTonightNoDay),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: AppDimensions.space16),
              child: ButlerySheetCard(
                rows: [
                  for (final d in days)
                    ButleryItemRow(
                      key: ValueKey('hem-not-tonight-day-${d.name}'),
                      title: toBeginningOfSentenceCase(hemDayName(sheet, d)),
                      onTap: () => Navigator.of(sheet).pop(d),
                    ),
                  ButleryItemRow(
                    key: HemDinnerMovedBand.strikeKey,
                    title: sheet.l10n.hemNotTonightStrike,
                    onTap: () => Navigator.of(sheet).pop(_strike),
                  ),
                  if (mover.canTakeNextWeek) _nextWeekRow(sheet),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  if (picked is DayOfWeek &&
      !await _confirmGuests(context, mover.guestQuestions(picked))) {
    return;
  }
  final result = picked is DayOfWeek
      ? await mover.moveTonight(day: picked)
      : picked == _nextWeek
      ? await mover.takeNextWeek()
      : await mover.strikeTonight();
  if (context.mounted) _report(context, result);
}

/// The week's own question before a dish the guests may not eat is put on
/// their party by hand, one for each party a dish lands on.
Future<bool> _confirmGuests(
  BuildContext context,
  List<HemGuestQuestion> questions,
) async {
  for (final ask in questions) {
    final ok = await confirmManualAdd(context, [
      ask.recipe,
    ], guestNeeds: ask.needs);
    if (!ok || !context.mounted) return false;
  }
  return true;
}

const Object _strike = 'strike';
const Object _nextWeek = 'nextWeek';

/// Last in both sheets: the dish leaves this week and is asked for next.
Widget _nextWeekRow(BuildContext sheet) => ButleryItemRow(
  key: HemDinnerMovedBand.nextWeekKey,
  title: sheet.l10n.nextWeekRow,
  subtitle: sheet.l10n.nextWeekAppPicksDay,
  onTap: () => Navigator.of(sheet).pop(_nextWeek),
);

class HemDinnerMovedBand extends StatelessWidget {
  const HemDinnerMovedBand({
    required this.mover,
    required this.onOpenMenu,
    super.key,
  });

  final HemDinnerMover mover;

  /// Opens the week menu, from the line about a lunch that was leftovers.
  final VoidCallback onOpenMenu;

  static const Key bandKey = ValueKey('hem-not-tonight-band');
  static const Key undoKey = ValueKey('hem-not-tonight-undo');
  static const Key changeKey = ValueKey('hem-not-tonight-change');
  static const Key strikeKey = ValueKey('hem-not-tonight-strike');
  static const Key nextWeekKey = ValueKey('hem-not-tonight-next-week');
  static Key lunchKey(DayOfWeek day) =>
      ValueKey('hem-not-tonight-lunch-${day.name}');

  @override
  Widget build(BuildContext context) {
    final move = mover.moved;
    final struck = mover.struck;
    if (move == null && struck == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      key: bandKey,
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        AppDimensions.space12,
        AppDimensions.layoutMargin,
        0,
      ),
      child: ButleryCardSurface(
        padding: const EdgeInsetsDirectional.only(
          start: AppDimensions.space16,
          end: AppDimensions.space4,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            HeadingActionsRow(
              heading: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDimensions.space8,
                ),
                child: Text(
                  move != null
                      ? l10n.hemNotTonightMoved(
                          move.title,
                          hemDayName(context, move.to),
                        )
                      : struck!.nextWeek != null
                      ? l10n.nextWeekTaken(struck.entry.recipeTitle)
                      : l10n.hemNotTonightStruck(struck.entry.recipeTitle),
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: cs.onSurface,
                  ),
                ),
              ),
              actions: [
                if (move != null)
                  ButleryTextButton(
                    key: changeKey,
                    label: l10n.hemNotTonightChange,
                    onPressed: () => _change(context),
                  ),
                ButleryTextButton(
                  key: undoKey,
                  label: l10n.hemNotTonightUndo,
                  onPressed: () async {
                    if (!await _confirmGuests(
                      context,
                      mover.undoGuestQuestions(),
                    )) {
                      return;
                    }
                    final result = await mover.undo();
                    if (context.mounted) _report(context, result);
                  },
                ),
                ButleryCloseButton(
                  semanticLabel: l10n.commonClose,
                  onPressed: mover.dismiss,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
            for (final day in mover.lostLunchDays)
              ButleryTextButton(
                key: lunchKey(day),
                label: _lunchLine(context, day),
                tone: ButleryTextButtonTone.neutral,
                underlined: true,
                dense: true,
                onPressed: onOpenMenu,
              ),
          ],
        ),
      ),
    );
  }

  String _lunchLine(BuildContext context, DayOfWeek day) {
    final tomorrow = day.index == clock.now().weekday;
    return tomorrow
        ? context.l10n.hemNotTonightLunchTomorrow
        : context.l10n.hemNotTonightLunchDay(hemDayName(context, day));
  }

  Future<void> _change(BuildContext context) async {
    final days = mover.otherDays;
    final nextWeek = mover.canTakeMovedNextWeek;
    if (days.isEmpty && !nextWeek) return;
    final picked = await showButlerySheet<Object>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDimensions.space8,
              ),
              child: ButlerySheetHeader(title: sheet.l10n.hemNotTonightPickDay),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: AppDimensions.space16),
                child: ButlerySheetCard(
                  rows: [
                    for (final d in days)
                      ButleryItemRow(
                        key: ValueKey('hem-not-tonight-day-${d.name}'),
                        title: toBeginningOfSentenceCase(hemDayName(sheet, d)),
                        onTap: () => Navigator.of(sheet).pop(d),
                      ),
                    if (nextWeek) _nextWeekRow(sheet),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    // "Nästa vecka" takes the move back first.
    final questions = picked is DayOfWeek
        ? mover.movedGuestQuestions(picked)
        : mover.undoGuestQuestions();
    if (!await _confirmGuests(context, questions)) return;
    final result = picked is DayOfWeek
        ? await mover.moveTo(picked)
        : await mover.takeMovedNextWeek();
    if (context.mounted) _report(context, result);
  }
}
