import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/menu/placement_receipt_text.dart';

/// BUT-2530: the receipt after Fyll i resten av veckan and Börja planera om,
/// and the Ångra on it, which the automatic placement's receipt shares.
mixin VeckomenyRewindFlow<T extends StatefulWidget> on State<T> {
  void showWeekReceipt({
    required WeekAction action,
    required int placed,
    required WeeklyMenuPlan? base,
    MenuPartialOutcome? partial,
    WishTallies? tallies,
  }) {
    final planVm = context.read<WeeklyMenuPlanViewModel>();
    final plan = planVm.plan;
    final l10n = context.l10n;
    final counts = base == null || plan == null
        ? ReceiptCounts(dishes: placed, boxes: planVm.lastStockLunchCount)
        : ReceiptCounts.between(base, plan);
    final replan = action == WeekAction.replan;
    final receipt = replan
        ? withWhyFew(
            l10n,
            plan != null &&
                    IsoWeekUtils.weekStartOf(clock.now()) ==
                        IsoWeekUtils.weekStartOf(plan.weekStartDate)
                ? l10n.menuReplanDoneKeptPast(counts.dishes)
                : l10n.menuReplanDone(counts.dishes),
            partial,
          )
        : counts.dishes > 0
        ? (partial == null
              ? l10n.menuFillRestAdded(counts.dishes)
              : withWhyFew(
                  l10n,
                  l10n.menuFillRestShort(counts.dishes),
                  partial,
                ))
        : counts.boxes > 0
        ? l10n.menuFillRestBoxesOnly(counts.boxes)
        : l10n.menuFillRestNothing;
    final message = withLeftovers(
      l10n,
      counts.dishes > 0 ? withTallies(l10n, receipt, tallies) : receipt,
      evenings: counts.leftoverEvenings,
      outcome: planVm.lastLeftovers,
    );
    final nothingAdded =
        !replan &&
        counts.dishes == 0 &&
        counts.boxes == 0 &&
        counts.leftoverEvenings == 0;
    if (base == null || plan == null || nothingAdded) {
      SnackBarUtils.showInfo(context, message);
    } else {
      undoWeekPlacement(
        message,
        WeekRewind(before: base, publishedRevId: plan.revId),
      );
    }
    // The receipt clears the snackbars, so this line queues behind it.
    if (planVm.lastStockLunchReadFailed) {
      SnackBarUtils.showInfo(context, l10n.menuStockLunchesUnreadable);
    }
  }

  /// [message] with an Ångra that brings [rewind]'s week back whole.
  void undoWeekPlacement(String message, WeekRewind rewind) {
    final planVm = context.read<WeeklyMenuPlanViewModel>();
    final l10n = context.l10n;
    UndoSnackBar.capture(
      context,
    ).show(message, onUndo: () => unawaited(_rewind(rewind, planVm, l10n)));
  }

  /// BUT-2628: [plan]'s later swaps follow [wish], beside what the week was
  /// already asked to be when the suggestion [adds] to it.
  void rememberWeekWish(
    WeeklyMenuPlan plan,
    String wish, {
    required bool adds,
  }) => unawaited(
    ServiceLocator.tryGet<WeekWishes>()?.record(
      plan.weekStartDate,
      wish,
      adds: adds,
    ),
  );

  /// The save was refused and [plan]'s week is as it was, so is its wish.
  void forgetWeekWish(WeeklyMenuPlan? plan) {
    if (plan == null) return;
    unawaited(ServiceLocator.tryGet<WeekWishes>()?.undo(plan.weekStartDate));
  }

  // The snackbar outlives this view, so everything the callback needs is
  // captured before it can fire.
  Future<void> _rewind(
    WeekRewind rewind,
    WeeklyMenuPlanViewModel planVm,
    AppLocalizations l10n,
  ) async {
    final wishes = ServiceLocator.tryGet<WeekWishes>();
    if (!rewind.armedOn(planVm.plan)) {
      if (mounted) SnackBarUtils.showInfo(context, l10n.menuUndoWeekChanged);
      return;
    }
    if (await planVm.rewindWeek(rewind)) {
      await wishes?.undo(rewind.before.weekStartDate);
      return;
    }
    final error = planVm.error;
    if (error == null) return;
    // The week is as it was before Ångra, so there is nothing to show but
    // the message.
    planVm.clearError();
    if (mounted) SnackBarUtils.showFailure(context, what: error);
  }

  Future<bool> confirmOverwrite() async {
    final result = await showButleryDialog<bool>(
      context: context,
      builder: (context) => ButleryDialog.confirm(
        title: context.l10n.weeklyMenuOverwriteConfirm,
        primaryLabel: context.l10n.commonContinue,
      ),
    );
    return result ?? false;
  }
}
