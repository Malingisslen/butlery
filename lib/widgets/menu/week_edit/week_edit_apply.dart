import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/undo_window.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/week_edit_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/undo_or_offer.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';
import 'package:butlery/widgets/menu/week_edit/week_edit_labels.dart';

/// The tap on Byt, Byt ändå, Ta bort or Ändra: the manual-add check when the
/// dish has no verdict yet, the write, then the snackbar with its Ångra.
/// Returns true when the week was written.
Future<bool> applyWeekEdit(
  BuildContext context,
  WeekEditViewModel field,
  WeeklyMenuPlanViewModel week, {
  Future<List<ManualAddFinding>> Function(List<Recipe>)? findingsFor,
}) async {
  if (field.needsManualAddCheck) {
    final recipe = field.selectedCandidate?.recipe;
    if (recipe == null) return false;
    if (!await confirmManualAdd(
          context,
          [recipe],
          guestNeeds: switch (field.preview) {
            SwapPreview(:final entry) => guestNeedsAt(
              week,
              entry.day,
              entry.meal,
            ),
            _ => const {},
          },
          findingsFor: findingsFor,
        ) ||
        !context.mounted) {
      return false;
    }
  }
  final applied = await field.apply();
  // Not written: the week view model shows the error and there is no Ångra.
  if (applied == null || !context.mounted) return false;
  final snack = SnackBarUtils.showUndo(
    context,
    _appliedText(context, applied),
    onUndo: () => unawaited(_undo(context, field, week, applied)),
  );
  // The band says the list is recounting only while the snackbar shows.
  unawaited(
    snack?.closed.then((_) {
      if (!field.isDisposed) field.hideListBand();
    }),
  );
  return true;
}

String _appliedText(BuildContext context, WeekEditApplied applied) {
  final l10n = context.l10n;
  return switch (applied) {
    SwapApplied(:final old, :final to) => l10n.weekEditSwapped(
      context.weekEditDay(old.day),
      to.title,
      old.recipeTitle,
    ),
    RemoveApplied(:final old) => l10n.weekEditRemoved(
      context.weekEditDay(old.day),
      old.recipeTitle,
    ),
    CountApplied(:final day, :final slot, :final after) =>
      l10n.weekEditCountTitle(
        context.weekEditDay(day),
        slot.displayLabel,
        after,
      ),
  };
}

Future<void> _undo(
  BuildContext context,
  WeekEditViewModel field,
  WeeklyMenuPlanViewModel week,
  WeekEditApplied applied,
) async {
  Future<bool> run() async {
    final ok = await field.undo(applied);
    if (ok && context.mounted) _announceUndone(context, week, applied);
    return ok;
  }

  final old = applied.old;
  if (old != null && applied.rewind == null) {
    await undoOrOffer(
      context,
      week,
      old: old,
      asLeft: applied.leftAsIs,
      apply: run,
    );
    return;
  }
  // A count or an evening of leftovers has no dish to lay back: a refused
  // Ångra only says the week had changed. A count on the person's own week is
  // written whatever was changed since.
  final plan = week.plan;
  final guarded = applied.rewind != null || plan?.householdId != null;
  if (guarded && (plan == null || !applied.leftAsIs(plan))) {
    _announceChanged(context);
    return;
  }
  if (!await run() && guarded && week.error == null && context.mounted) {
    _announceChanged(context);
  }
}

void _announceChanged(BuildContext context) {
  if (!context.mounted) return;
  SnackBarUtils.showInfo(
    context,
    context.l10n.menuUndoWeekChanged,
    duration: kUndoWindow,
  );
}

void _announceUndone(
  BuildContext context,
  WeeklyMenuPlanViewModel week,
  WeekEditApplied applied,
) {
  final l10n = context.l10n;
  final text = switch (applied) {
    SwapApplied(:final old) ||
    RemoveApplied(:final old) => l10n.weekEditUndoneDish(
      old.recipeTitle,
      context.weekEditDayInSentence(old.day),
    ),
    CountApplied(:final day, :final slot, :final before) => switch (before ??
        week.plan?.presentMemberIdsFor(day, slot)?.length) {
      final count? when count > 0 => l10n.weekEditUndoneCount(
        count,
        context.weekEditDayInSentence(day),
      ),
      // The count followed the ticked members and none are known here.
      _ => null,
    },
  };
  if (text != null) SnackBarUtils.showInfo(context, text);
}
