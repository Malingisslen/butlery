import 'package:clock/clock.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_notices.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/viewmodels/menu/menu_placement_viewmodel.dart'
    show PlacementSaveResult;
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/menu_placement_view.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';

/// The generate, place and reveal steps of the week menu screen.
mixin VeckomenyPlacementFlow<T extends StatefulWidget> on State<T> {
  TextEditingController get promptController;
  FocusNode get promptFocusNode;

  /// Shows [mode] without remembering it: only the user's own tap on a tab
  /// is remembered, so an automatic switch never undoes the default.
  Future<void> setViewMode(VeckomenyViewMode mode);
  void markRevealing();

  /// Whether the suggestion on screen is in the saved week. Set false when a
  /// generation produces one and true once it is placed.
  void markSuggestionPlaced(bool placed);

  /// Pantry flag of the ready-made wish still sitting in the prompt field.
  bool get fillPantryFocus;

  /// The weekdays the suggestion fills with lunchboxes (BUT-2486 part 6):
  /// the usual week as [parsed]'s wish changes it (meny-inkop 3d); empty
  /// when the choice is not offered.
  Set<DayOfWeek> lunchboxDaysFor(ParsedMenuRequest? parsed);

  /// Runs once for a generation from the prompt field that produced a menu.
  Future<void> afterMenuGenerated({
    required String text,
    required bool pantryFocus,
  });

  /// The one place that decides the pantry flag: an explicit argument wins,
  /// otherwise the wish chip that filled the field, so the prompt row's
  /// Generera carries it too.
  Future<void> generateMenu({bool? pantryFocus}) async {
    final wantPantry = pantryFocus ?? fillPantryFocus;
    final menuVm = context.read<MenuViewModel>();
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();

    // P6-U01: offline, generation is switched off.
    // The button is already off with its reason; this keeps a stale tap from
    // starting anything.
    if (!VeckomenyConnectivity.isOnlineNow()) return;

    final answeredDoubts = await answerAllergyDoubts(menuVm);
    if (answeredDoubts == null || !mounted) return;

    // The suggestion is cut to the usual week's middag days, so it waits
    // for them rather than taking every day.
    await ServiceLocator.get<UsualWeekDays>().ensureLoaded();
    if (!mounted) return;

    // The menu is placed in the current week, so its who's-home weighs the
    // dishes, not that of a week the user browsed to.
    await calendarVm.loadWeek(clock.now());
    if (!mounted) return;

    // Every suggestion goes into the week (Malin 2026-11-26), so a week that
    // already has dishes asks first, in either tab, before anything runs.
    if (calendarVm.hasEntries) {
      final confirmed = await confirmOverwrite();
      if (!confirmed || !mounted) return;
    }

    final promptText = promptController.text;
    // BUT-2157: a cancelled run places nothing, so the week stays as it was.
    final end = await menuVm.generateMenu(
      promptText,
      pantryFocus: wantPantry,
      answeredDoubts: answeredDoubts,
    );
    if (!mounted || end != MenuGenerationEnd.completed) return;
    markSuggestionPlaced(false);

    // P6-U01: "Inga recept matchar" is drawn in Lista, so a generation that
    // matched nothing goes there to say so. The week is untouched.
    if (menuVm.noMatchOutcome != null) {
      await setViewMode(VeckomenyViewMode.lista);
      return;
    }

    // P6-U01: offline during generation. The flow's "avbrutet, tidigare
    // vecka orörd": nothing is placed, the saved
    // week stays as it was, and the suggestion waits in Lista.
    if (menuVm.hasMenu && !VeckomenyConnectivity.isOnlineNow()) {
      await setViewMode(VeckomenyViewMode.lista);
      if (!mounted) return;
      SnackBarUtils.showInfo(
        context,
        context.l10n.menuGenerateOfflineStopped,
        showCloseButton: true,
      );
      return;
    }

    if (wantPantry && menuVm.hasMenu && menuVm.pantryFocusFoundNothing) {
      SnackBarUtils.showInfo(context, context.l10n.menuQuickPantryNothing);
    }

    final unmatchedNotice = menuVm.hasMenu
        ? recurringRuleUnmatchedNotice(
            context.l10n,
            menuVm.unmatchedRules,
            DayOfWeek.fromDateTime(clock.now()),
          )
        : null;
    // The placement receipt clears the snackbars, so the notice queues
    // behind it instead of going first.
    if (unmatchedNotice != null && !menuVm.hasMenu) {
      _showUnmatchedNotice(unmatchedNotice);
    }

    final produced = menuVm.hasMenu && !menuVm.hasError;
    if (produced) {
      markRevealing();
    }

    if (menuVm.hasMenu) {
      // Overwrite was already confirmed above.
      //
      // BUT-2129: announced at the publish, not at the ack. Reading the return
      // value left this path silent offline — the save never acks, so the
      // confirmation never arrived over a week the user could already see.
      await applyGeneratedToCalendar(
        skipConfirm: true,
        onPublished: (placed) {
          // BUT-2157: once the suggestion is in the week it is no longer a
          // draft.
          unawaited(menuVm.markDraftSaved());
          if (!mounted) return;
          markSuggestionPlaced(true);
          // The saved week is drawn in Kalender, where Till inköpslista is.
          unawaited(setViewMode(VeckomenyViewMode.kalender));
          showAutoPlacedToast(placed);
          if (unmatchedNotice != null) {
            _showUnmatchedNotice(unmatchedNotice);
          }
        },
      );
    }

    if (produced && mounted) {
      await afterMenuGenerated(text: promptText, pantryFocus: wantPantry);
    }
  }

  void _showUnmatchedNotice(String message) {
    SnackBarUtils.showInfo(
      context,
      message,
      actionLabel: context.l10n.recurringRuleShow,
      onAction: () => unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const RecurringDayRulesView()),
        ),
      ),
    );
  }

  /// BUT-2157: "Avbryt planeringen" puts the earlier screen back and hands
  /// focus to the prompt, the way on from there.
  void cancelPlanning() {
    context.read<MenuViewModel>().cancelGeneration();
    // The prompt is switched off while planning; it takes focus once the
    // rebuild has switched it on again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) promptFocusNode.requestFocus();
    });
  }

  /// BUT-1241: auto-distribute the generated menu onto the CURRENT week —
  /// the same week the calendar opens on. Confirms overwrite when the week already has
  /// entries, threads the parsed day pins, and surfaces failures here
  /// (lista mode never renders the calendar VM's error state). Returns the
  /// placed count, or null when cancelled / failed / nothing to place.
  Future<int?> applyGeneratedToCalendar({
    bool skipConfirm = false,
    void Function(int placed)? onPublished,
  }) async {
    final menuVm = context.read<MenuViewModel>();
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();
    if (!menuVm.hasMenu) return null;
    await calendarVm.loadWeek(clock.now());
    if (!mounted) return null;
    if (!skipConfirm && calendarVm.hasEntries) {
      final confirmed = await confirmOverwrite();
      if (!confirmed || !mounted) return null;
    }
    final parsed = await menuVm.parsedRequestForLastPrompt();
    if (!mounted) return null;
    final placed = await calendarVm.applyGeneratedMenu(
      menuVm.menu,
      replaceExisting: true,
      parsedRequest: parsed,
      lunchboxDays: lunchboxDaysFor(parsed),
      onPublished: onPublished,
    );
    if (placed == null && mounted) {
      final error = calendarVm.error;
      if (error != null) {
        showWeekPlacementFailure(
          context,
          what: error,
          weekUnchanged: calendarVm.lastApplyLeftWeekUnchanged,
          // The retry asks again whenever the week holds entries. The first
          // confirmation covered the week as it was then; by now the user may
          // have changed it (the rollback is skipped when they moved on), or
          // an empty week may have been filled. Overwriting always asks
          // (content-style-guide.md, "Behåll min vecka / Skriv över").
          onRetry: () => unawaited(
            applyGeneratedToCalendar(onPublished: onPublished),
          ),
        );
      }
    }
    return placed;
  }

  /// Footer primary action: auto-place, switch to kalender, offer ÄNDRA.
  ///
  /// BUT-2124: both happen at PUBLISH, not at the save's ack. Offline the ack
  /// never comes, so the old order left the user in list mode watching a
  /// spinner while the week sat finished underneath it.
  Future<void> onPlaceAutomatically() async {
    final menuVm = context.read<MenuViewModel>();
    await applyGeneratedToCalendar(
      onPublished: (placed) {
        unawaited(menuVm.markDraftSaved());
        if (!mounted) return;
        markSuggestionPlaced(true);
        unawaited(setViewMode(VeckomenyViewMode.kalender));
        showAutoPlacedToast(placed);
      },
    );
  }

  /// Nothing placed skips the receipt: the overflow tray explains it
  /// better. A suggestion that asked for boxes and could not read them says
  /// so on its own line (BUT-2486 part 6).
  void showAutoPlacedToast(int placed) {
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();
    final boxes = calendarVm.lastStockLunchCount;
    final l10n = context.l10n;
    // The receipt clears the snackbars, so the unreadable line queues
    // behind it instead of going first.
    if (placed > 0 || boxes > 0) {
      UndoSnackBar.capture(context).showReceipt(
        boxes == 0
            ? l10n.menuAutoPlacedToast(placed)
            : placed == 0
            ? l10n.menuAutoPlacedBoxesOnlyToast(boxes)
            : l10n.menuAutoPlacedWithBoxesToast(placed, boxes),
        actionLabel: l10n.menuAutoPlacedChangeAction,
        onAction: () => unawaited(openPlacement(redoAuto: true)),
      );
    }
    if (calendarVm.lastStockLunchReadFailed) {
      SnackBarUtils.showInfo(context, l10n.menuStockLunchesUnreadable);
    }
  }

  /// Opens the manual placement mode (BUT-1241). [redoAuto] is the ÄNDRA
  /// path: the working week starts empty because the saved plan holds the
  /// auto layout being redone (same replace semantics the auto path used).
  Future<void> openPlacement({required bool redoAuto}) async {
    if (!mounted) return;
    final menuVm = context.read<MenuViewModel>();
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();
    if (!menuVm.hasMenu) return;
    final parsed = await menuVm.parsedRequestForLastPrompt();
    if (!mounted) return;
    final result = await Navigator.of(context).push<PlacementSaveResult>(
      MaterialPageRoute(
        builder: (_) => MenuPlacementView(
          generated: menuVm.menu,
          weekStart: calendarVm.currentWeekStart,
          parsedRequest: parsed,
          startFromEmptyWeek: redoAuto,
        ),
      ),
    );
    if (result == null || !mounted) return;
    unawaited(menuVm.markDraftSaved());
    markSuggestionPlaced(true);
    // Adopt the just-persisted plan instead of re-reading it from
    // Firestore; the session ids give manual placements the same NY-badge
    // treatment as auto-distribution.
    calendarVm.adoptPlan(
      result.plan,
      recentlyPlacedEntryIds: result.sessionEntryIds,
    );
    await setViewMode(VeckomenyViewMode.kalender);
    if (!mounted) return;
    SnackBarUtils.showSuccess(
      context,
      context.l10n.menuPlacementSaved(result.placed),
    );
  }

  /// Asks about each word of the wish that may be an allergy the app did not
  /// read (Malin 2026-12-04: stanna och fråga), and returns the phrases the
  /// user answered for. Null means no menu is made.
  Future<Set<String>?> answerAllergyDoubts(MenuViewModel menuVm) async {
    final answered = <String>{};
    // Each answer can rewrite the wish, which is then read again. The cap
    // keeps a wish that never settles from asking forever; it makes no menu.
    for (var round = 0; round < 10; round++) {
      final doubts = await menuVm.allergyDoubtsFor(promptController.text);
      if (!mounted) return null;
      final open = doubts.where((d) => !answered.contains(d.phrase));
      if (open.isEmpty) return answered;
      final doubt = open.first;
      switch (await askAboutAllergyDoubt(context, doubt)) {
        case AllergyDoubtAnswer.useSuggestion:
          promptController.text = rewriteWishForAllergen(
            promptController.text,
            doubt,
          );
          answered.add(doubt.phrase);
        case AllergyDoubtAnswer.notAnAllergy:
          answered.add(doubt.phrase);
        case AllergyDoubtAnswer.editWish:
          return null;
      }
      if (!mounted) return null;
    }
    return null;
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
