import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_rewind_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_week_pass.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/viewmodels/menu/two_week_rewind.dart';
import 'package:butlery/viewmodels/menu/two_week_run.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/consent/own_allergen_offer.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:butlery/widgets/menu/placement_receipt_text.dart';
import 'package:butlery/widgets/menu/planning_reminder_offer_sheet.dart';
import 'package:butlery/widgets/menu/two_week_receipt_text.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';

export 'package:butlery/views/veckomeny_view/veckomeny_week_pass.dart';

/// The suggest, fill-in, replan, place and reveal steps of the week menu screen.
mixin VeckomenyPlacementFlow<T extends StatefulWidget>
    on State<T>, VeckomenyRewindFlow<T> {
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

  /// Keeps what [text] was read as, for the row under the field.
  Future<void> rememberReading(String text, {required bool isWish});

  /// The usual week's middag days: what a suggestion may fill.
  Set<DayOfWeek> get usualDinnerDays;

  /// What the suggestion on screen was made for, so placing it again later
  /// (from Lista) keeps the same rules. Null for a suggestion that was loaded
  /// (saved week, shared menu, draft) rather than made here.
  WeekAction? lastWeekAction;

  /// The one place that decides the pantry flag: an explicit argument wins,
  /// otherwise the wish chip that filled the field.
  ///
  /// An empty field is a wish too: the open middagar of the week on screen.
  Future<void> runWeekAction(WeekAction action, {bool? pantryFocus}) async {
    final wantPantry = pantryFocus ?? fillPantryFocus;
    final menuVm = context.read<MenuViewModel>();

    // P6-U01: offline, generation is switched off.
    // The button is already off with its reason; this keeps a stale tap from
    // starting anything.
    if (!VeckomenyConnectivity.isOnlineNow()) return;

    final answeredDoubts = promptController.text.trim().isEmpty
        ? const <String>{}
        : await answerAllergyDoubts(menuVm);
    if (answeredDoubts == null || !mounted) return;
    await rememberReading(promptController.text, isWish: true);
    if (!mounted) return;

    // The suggestion is cut to the usual week's middag days, so it waits
    // for them rather than taking every day.
    await ServiceLocator.get<UsualWeekDays>().ensureLoaded();
    if (!mounted) return;

    // A cancelled run over two weeks may still be on its way back.
    if (_twoWeeksUnderWay case final earlier?) await earlier;
    if (!mounted) return;

    final request = WeekPassRequest(
      action: action,
      typed: promptController.text,
      pantryFocus: wantPantry,
      answeredDoubts: answeredDoubts,
    );
    final wish = menuVm.readsWeeks
        ? await menuVm.readTwoWeekWish(request.typed)
        : null;
    if (!mounted) return;
    await (wish == null ? runPass(request) : _runTwoWeekWish(request, wish));
  }

  /// Whether the placement under way has put its wish on the week.
  bool weekWishRecorded = false;

  /// Whether the suggestion on screen is in the saved week.
  bool get suggestionIsPlaced => false;

  /// The wish the last run filled two weeks from (BUT-2548).
  TwoWeekPair? twoWeekPair;

  TwoWeekRun? _twoWeekRun;
  Future<void>? _twoWeeksUnderWay;

  Future<void> _runTwoWeekWish(
    WeekPassRequest request,
    ParsedMenuRequest wish,
  ) async {
    final planVm = context.read<WeeklyMenuPlanViewModel>();
    final now = clock.now();
    final shown = WeekFillRest.targetWeek(planVm.currentWeekStart, now);
    final last = twoWeekPair;
    final pair =
        last != null &&
            last.text == request.typed.trim() &&
            last.holds(shown) &&
            !last.first.isBefore(IsoWeekUtils.weekStartOf(now))
        ? last
        : null;
    // "Börja planera om" is about the week on screen, and a trip has its own
    // days, so each fills one week.
    if (request.action == WeekAction.replan || planVm.onTrip) {
      return _runOneOfTwoWeeks(request, shown, pair);
    }
    final menuVm = context.read<MenuViewModel>();
    final run = _twoWeekRun = _newTwoWeekRun(planVm);
    final filling = menuVm.whilePlanning(
      () => run.fill(
        first: pair?.first ?? shown,
        startWeek: shown,
        typed: request.typed,
        wish: wish,
        pantryFocus: request.pantryFocus,
        answeredDoubts: request.answeredDoubts,
        passes: pair?.passes,
      ),
    );
    _twoWeeksUnderWay = filling.then<void>((_) {}, onError: (Object _) {});
    try {
      final outcome = await filling;
      planVm.rememberFilledWeeks(outcome);
      if (mounted) await _tellOfTwoWeeks(outcome, request, wish.weeksAsked);
    } finally {
      _twoWeekRun = null;
      _twoWeeksUnderWay = null;
    }
  }

  TwoWeekRun _newTwoWeekRun(WeeklyMenuPlanViewModel planVm) {
    final service = ServiceLocator.get<WeeklyMenuPlanService>();
    return TwoWeekRun(
      runPass: (request) async =>
          mounted ? runPass(request) : WeekPassEnd.notPlaced,
      loadWeek: (week) async {
        if (mounted) await planVm.loadWeek(week);
      },
      shownWeek: () => planVm.currentWeekStart,
      shownPlan: () => planVm.plan,
      readWeek: (week) async {
        final read = await service.readWeek(week);
        return read.readFailed ? null : read.plan;
      },
      stateOf: (plan) => WeekFillRest.stateOf(
        plan,
        now: clock.now(),
        dinnerDays: usualDinnerDays,
        lunchboxDays: planVm.fillDaysOf(lunchboxDaysFor(null)),
      ),
      scopeOf: (action, plan) => WeekFillRest.scopeFor(
        action,
        plan,
        now: clock.now(),
        dinnerDays: usualDinnerDays,
      ),
      keepScreen: () {
        final putBack = context.read<MenuViewModel>().keepScreen();
        final action = lastWeekAction;
        final placed = suggestionIsPlaced;
        return () {
          putBack();
          lastWeekAction = action;
          markSuggestionPlaced(placed);
        };
      },
    );
  }

  /// The week on screen with its part of the wish: as in the run that filled
  /// [pair], else as the first of two with every guest in it.
  Future<void> _runOneOfTwoWeeks(
    WeekPassRequest request,
    DateTime shown,
    TwoWeekPair? pair,
  ) async {
    final onTrip = context.read<WeeklyMenuPlanViewModel>().onTrip;
    var beside = const <String>{};
    if (pair != null && !onTrip) {
      final other = await ServiceLocator.get<WeeklyMenuPlanService>().readWeek(
        shown == pair.first ? pair.second : pair.first,
      );
      if (!mounted) return;
      beside = {for (final dish in other.plan.entries) dish.recipeId};
    }
    await runPass(
      WeekPassRequest(
        action: request.action,
        typed: request.typed,
        pantryFocus: request.pantryFocus,
        answeredDoubts: request.answeredDoubts,
        pass:
            pair?.passOf(shown) ??
            const MenuWeekPass(isFirst: true, firstWeekFrom: DateTime.monday),
        repeatRecipeIds: beside,
        notice: onTrip ? context.l10n.menuTwoWeeksOnTrip : null,
      ),
    );
  }

  Future<void> _tellOfTwoWeeks(
    TwoWeekOutcome outcome,
    WeekPassRequest request,
    int? weeksAsked,
  ) async {
    final l10n = context.l10n;
    final pair = outcome.pair;
    if (outcome.end != TwoWeekEnd.placed || pair == null) {
      final why = nothingPlacedText(l10n, outcome, clock.now());
      if (why != null) SnackBarUtils.showInfo(context, why);
      return;
    }

    final menuVm = context.read<MenuViewModel>();
    final placements = outcome.placements;
    twoWeekPair = pair;
    if (outcome.second == null) {
      // The second week's dishes, found but not placed, are no draft of this
      // suggestion.
      unawaited(menuVm.markDraftSaved());
    } else {
      _markPlacedDishes(placements);
    }
    markRevealing();
    unawaited(setViewMode(VeckomenyViewMode.kalender));
    _showTwoWeekReceipt(
      twoWeeksText(l10n, outcome, now: clock.now(), weeksAsked: weeksAsked),
      pair,
      placements,
    );
    // The receipt clears the snackbars, so these queue behind it.
    for (final notice in [
      if (placements.any((p) => p.boxesUnreadable))
        l10n.menuStockLunchesUnreadable,
      if (placements.any((p) => p.pantryFoundNothing))
        l10n.menuQuickPantryNothing,
      for (final day in outcome.guestDaysKept) guestsKeptText(l10n, day),
    ]) {
      SnackBarUtils.showInfo(context, notice);
    }
    for (final notice in {for (final p in placements) ?p.unmatchedNotice}) {
      showUnmatchedNotice(notice);
    }
    if (outcome.unsaved case final unsaved?) {
      unawaited(_tellOfLateRefusal(unsaved, pair, outcome));
    }
    unawaited(offerPlanningReminderIfDue(context));
    await afterMenuGenerated(
      text: request.typed,
      pantryFocus: request.pantryFocus,
    );
  }

  // Reading a week again takes away the "ny" marks its dishes got.
  void _markPlacedDishes(List<WeekPlacement> placements) {
    final planVm = context.read<WeeklyMenuPlanViewModel>();
    final plan = planVm.plan;
    if (plan == null || planVm.hasOverflow) return;
    for (final placed in placements) {
      if (!placed.rewind.armedOn(plan)) continue;
      final before = {for (final dish in placed.base.entries) dish.id};
      planVm.adoptPlan(
        plan,
        recentlyPlacedEntryIds: {
          for (final dish in plan.entries)
            if (!before.contains(dish.id)) dish.id,
        },
      );
    }
  }

  // The snackbar outlives this view, so everything Ångra needs is captured
  // before it can fire.
  void _showTwoWeekReceipt(
    String message,
    TwoWeekPair pair,
    List<WeekPlacement> placements,
  ) {
    final l10n = context.l10n;
    void tell(List<WeekRewind> rewinds, List<WeekRewindEnd> ends) {
      final text = undoneText(l10n, [
        for (final rewind in rewinds) rewind.before.weekStartDate,
      ], ends);
      if (text == null || !mounted) return;
      // Before what still waits behind the receipt: this answers a press.
      SnackBarUtils.clearAll(context);
      SnackBarUtils.showInfo(context, text);
    }

    final rewind = TwoWeekRewind(
      rewinds: [for (final placed in placements) placed.rewind],
      planVm: context.read<WeeklyMenuPlanViewModel>(),
      service: ServiceLocator.get<WeeklyMenuPlanService>(),
      wishes: ServiceLocator.tryGet<WeekWishes>(),
      onLateRefusal: (rewind, end) => tell([rewind], [end]),
    );
    UndoSnackBar.capture(context).show(
      message,
      onUndo: () => unawaited(() async {
        final ends = await rewind.undo();
        if (identical(twoWeekPair, pair) &&
            ends.contains(WeekRewindEnd.restored)) {
          twoWeekPair = null;
        }
        tell(rewind.rewinds, ends);
      }()),
    );
  }

  // The receipt told of both weeks, so what is true now takes its place. Once
  // Ångra has been pressed there is nothing left to put right.
  Future<void> _tellOfLateRefusal(
    Future<WeekPassEnd> save,
    TwoWeekPair pair,
    TwoWeekOutcome outcome,
  ) async {
    if (await save == WeekPassEnd.placed) return;
    if (!mounted || !identical(twoWeekPair, pair)) return;
    final l10n = context.l10n;
    final first = outcome.second == null ? null : outcome.first;
    if (first == null) {
      twoWeekPair = null;
      SnackBarUtils.clearAll(context);
      SnackBarUtils.showInfo(
        context,
        notFilledAfterAllText(l10n, outcome, pair, clock.now()),
      );
      return;
    }
    _showTwoWeekReceipt(
      twoWeeksText(
        l10n,
        TwoWeekOutcome(TwoWeekEnd.placed, pair: pair, first: first),
        now: clock.now(),
      ),
      pair,
      [first],
    );
  }

  /// BUT-2157: "Avbryt planeringen" puts the earlier screen back and hands
  /// focus to the prompt, the way on from there.
  void cancelPlanning() {
    _twoWeekRun?.cancel();
    context.read<MenuViewModel>().cancelGeneration();
    // The prompt is switched off while planning; it takes focus once the
    // rebuild has switched it on again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) promptFocusNode.requestFocus();
    });
  }

  /// Nothing placed skips the receipt: the overflow tray explains it
  /// better. A suggestion that asked for boxes and could not read them says
  /// so on its own line (BUT-2486 part 6).
  ///
  /// Ändra efter förslaget = A (Malin 2026-12-07): the receipt's Ångra takes
  /// the whole placement back, the week as it was on [base], through the
  /// same rewind as Fyll i resten. Without [base] there is nothing to go
  /// back to, so the receipt has no action.
  void showAutoPlacedToast(
    int placed, {
    WeeklyMenuPlan? base,
    MenuPartialOutcome? partial,
    WishTallies? tallies,
  }) {
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();
    final boxes = calendarVm.lastStockLunchCount;
    final plan = calendarVm.plan;
    final l10n = context.l10n;
    // The receipt clears the snackbars, so the unreadable line queues
    // behind it instead of going first.
    if (placed > 0 || boxes > 0) {
      final message = autoPlacedText(
        l10n,
        placed: placed,
        boxes: boxes,
        partial: partial,
        tallies: tallies,
        leftoverEvenings: calendarVm.lastLeftovers.placed.length,
        leftovers: calendarVm.lastLeftovers,
      );
      if (base == null || plan == null) {
        SnackBarUtils.showInfo(context, message);
      } else {
        undoWeekPlacement(
          message,
          WeekRewind(before: base, publishedRevId: plan.revId),
        );
      }
    }
    if (calendarVm.lastStockLunchReadFailed) {
      SnackBarUtils.showInfo(context, l10n.menuStockLunchesUnreadable);
    }
  }

  /// "Jag placerar själv" = A (Malin 2026-12-07): no page of its own. The
  /// suggestion's dishes go into the tray above the calendar, which lights
  /// the free places they fit; nothing is written to the week until a dish
  /// is placed.
  Future<void> placeSelf() async {
    if (!mounted) return;
    final menuVm = context.read<MenuViewModel>();
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();
    if (!menuVm.hasMenu) return;
    // Hand placement saves no swap and does not drop a dish whose saved
    // choice fails to free it, so the dishes that rest on one stay out.
    final inTray = await calendarVm.trayForPlacingSelf(
      menuVm.menuWithoutChoiceAdmitted,
    );
    if (!mounted) return;
    if (inTray == null) {
      SnackBarUtils.showInfo(
        context,
        context.l10n.weeklyMenuPlaceSelfUnchecked,
      );
      return;
    }
    // Every dish was left out, and the week menu's notice says how many.
    if (inTray == 0) return;
    // The suggestion lives in the tray now, which outlasts a restart, so it
    // is no longer a draft (BUT-2157).
    unawaited(menuVm.markDraftSaved());
    final plan = calendarVm.plan;
    if (plan != null) rememberWeekWish(plan, menuVm.lastPrompt, adds: true);
    markSuggestionPlaced(true);
    await setViewMode(VeckomenyViewMode.kalender);
  }

  /// Asks about each word of the wish that may be an allergy the app did not
  /// read (Malin 2026-12-04: stanna och fråga), and returns the phrases the
  /// user answered for. Null means no menu is made.
  Future<Set<String>?> answerAllergyDoubts(MenuViewModel menuVm) async {
    final answered = <String>{};
    var mayOffer = true;
    // A yes is added to the wish, which is then read again. No phrase is
    // asked about twice, so the questions come to an end.
    while (true) {
      final doubts = await menuVm.allergyDoubtsFor(promptController.text);
      if (!mounted) return null;
      final open = doubts.where((d) => !answered.contains(d.phrase));
      if (open.isEmpty) return answered;
      final doubt = open.first;
      final answer = await askAboutAllergyDoubt(context, doubt);
      if (!mounted || answer == AllergyDoubtAnswer.editWish) return null;
      answered.add(doubt.phrase);
      if (answer == AllergyDoubtAnswer.useSuggestion) {
        final wish = promptController.text;
        promptController.text = rewriteWishForAllergen(wish, doubt);
        final allergen = doubt.suggestedAllergen;
        if (allergen == null || !mayOffer) continue;
        mayOffer = await OwnAllergenOffer.show(context, allergen);
        if (!mounted) return null;
      }
    }
  }
}
