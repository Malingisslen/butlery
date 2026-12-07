import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/menu/veckomeny_draft_resume_card.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_placement_flow.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';

/// BUT-2157: the kept week draft: the card that offers it, restoring it and
/// discarding it.
mixin VeckomenyDraftFlow<T extends StatefulWidget>
    on State<T>, VeckomenyPlacementFlow<T> {
  bool get isLiveMenu;

  bool restoringDraft = false;

  /// BUT-2157: the draft comes back in Lista, where the suggestion is shown
  /// and placed from, with its prompt.
  Future<void> restoreDraft() async {
    final menuVm = context.read<MenuViewModel>();
    setState(() => restoringDraft = true);
    final dropped = await menuVm.restoreDraft();
    if (!mounted) return;
    setState(() => restoringDraft = false);
    if (dropped == null) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.weekMenuDraftRestoreFailed,
        preserved: context.l10n.weekMenuDraftRestoreFailedKept,
      );
      return;
    }
    promptController.text = menuVm.lastPrompt;
    lastWeekAction = null;
    markSuggestionPlaced(false);
    await setViewMode(VeckomenyViewMode.lista);
    if (!mounted || dropped == 0) return;
    SnackBarUtils.showInfo(context, context.l10n.weekMenuDraftDropped(dropped));
  }

  void discardDraft() {
    final menuVm = context.read<MenuViewModel>();
    final draft = menuVm.hideDraft();
    if (draft == null) return;
    SnackBarUtils.showUndoDeferred(
      context,
      context.l10n.draftsDiscarded(1),
      onUndo: () => menuVm.undoDiscardDraft(draft),
      onCommit: () => menuVm.discardDraft(draft),
    );
  }

  /// Shown while the screen holds no menu and no run, and the visible week
  /// is known to be empty. It steps aside while the keyboard is up, as the
  /// placement footer does: the card sits above the prompt in a part of the
  /// body that does not scroll.
  Widget? buildDraftCard(BuildContext context, MenuViewModel viewModel) {
    final draft = viewModel.pendingDraft;
    if (draft == null ||
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        isLiveMenu ||
        viewModel.hasMenu ||
        viewModel.isGenerating ||
        context.watch<WeeklyMenuPlanViewModel>().plannedDishCount != 0) {
      return null;
    }
    return Padding(
      padding: AppDimensions.responsiveHorizontalPadding(
        context,
      ).add(const EdgeInsets.only(top: AppDimensions.space8)),
      child: VeckomenyDraftResumeCard(
        draft: draft,
        now: clock.now(),
        restoring: restoringDraft,
        onRestore: () => unawaited(restoreDraft()),
        onDiscard: discardDraft,
      ),
    );
  }
}
