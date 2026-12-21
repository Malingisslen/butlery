/// Pieces of the week table only a household week has (BUT-2561 del 2c): the
/// text of a change line, the week-level line, and the empty place an account
/// that cannot edit sees.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';

String changedByText(AppLocalizations l10n, ChangeNote note) => note.today
    ? l10n.weeklyMenuChangedByToday(note.name)
    : l10n.weeklyMenuChangedByYesterday(note.name);

String bulkChangedText(AppLocalizations l10n, ChangeNote note) => note.today
    ? l10n.householdWeekBulkChangedToday(note.name)
    : l10n.householdWeekBulkChangedYesterday(note.name);

/// One line above the table: someone else changed three dishes or more in one
/// save. Plain text, not a control: it goes when the week has been seen.
class HouseholdBulkChangeLine extends StatelessWidget {
  const HouseholdBulkChangeLine({super.key, required this.note});

  final ChangeNote note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppDimensions.space8),
    child: Text(
      bulkChangedText(context.l10n, note),
      key: const ValueKey('household-bulk-change-line'),
      style: AppTextStyles.labelSmall.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// An empty place for an account that cannot edit: nothing to tap, no plus.
class CalendarReadOnlyEmptyCell extends StatelessWidget {
  const CalendarReadOnlyEmptyCell({super.key});

  @override
  Widget build(BuildContext context) {
    final cellWidth = CalendarCellWidth.maybeOf(context);
    return CalendarCellFrame(
      empty: true,
      selected: false,
      child: Center(
        // Wraps between words and shrinks a word that is wider than the cell,
        // as a dish name does, so large text never breaks it in two.
        child: WholeWordText(
          context.l10n.weeklyMenuTeenEmptySlot,
          textAlign: TextAlign.center,
          style: AppTextStyles.labelSmall.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          width: cellWidth == null ? null : cellWidth - kCalendarCellChrome,
        ),
      ),
    );
  }
}
