import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/next_week_service.dart';

/// Why [mark] did not ask for the dish.
void showNextWeekMarkFailure(BuildContext context, NextWeekMark mark) {
  final l10n = context.l10n;
  SnackBarUtils.showFailure(
    context,
    what: switch (mark.outcome) {
      NextWeekMarkOutcome.offline => l10n.nextWeekOffline,
      NextWeekMarkOutcome.full => l10n.dishWishFull(HouseholdDishWish.cap),
      _ => l10n.nextWeekFailed,
    },
  );
}

/// "Ta med nästa vecka" from a recipe, with Ångra for what this tap did.
Future<void> markForNextWeek(BuildContext context, Recipe recipe) async {
  final service = ServiceLocator.get<NextWeekService>();
  final mark = await service.mark(recipe);
  if (!context.mounted) return;
  if (!mark.stands) {
    showNextWeekMarkFailure(context, mark);
    return;
  }
  final l10n = context.l10n;
  if (mark.created) {
    SnackBarUtils.showUndo(
      context,
      l10n.nextWeekMarked,
      onUndo: () => unawaited(service.undo(mark)),
    );
  } else {
    SnackBarUtils.showSuccess(context, l10n.nextWeekMarked);
  }
}

Future<void> unmarkForNextWeek(BuildContext context, Recipe recipe) async {
  final result = await ServiceLocator.get<NextWeekService>().unmark(recipe);
  if (!context.mounted) return;
  final l10n = context.l10n;
  if (result == NextWeekUndo.undone) {
    SnackBarUtils.showSuccess(context, l10n.nextWeekRemoved);
    return;
  }
  SnackBarUtils.showFailure(
    context,
    what: result == NextWeekUndo.offline
        ? l10n.nextWeekOffline
        : l10n.nextWeekFailed,
  );
}

/// What "Hur gick veckan" asked for: the dishes that stand, or why not.
void showNextWeekMarks(BuildContext context, List<NextWeekMark> marks) {
  final failed = [
    for (final m in marks)
      if (!m.stands) m,
  ];
  if (failed.isNotEmpty) {
    showNextWeekMarkFailure(context, failed.first);
  } else if (marks.isNotEmpty) {
    SnackBarUtils.showSuccess(
      context,
      context.l10n.nextWeekTaken(marks.map((m) => m.title).join(', ')),
    );
  }
}
