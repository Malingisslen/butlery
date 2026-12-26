import 'package:clock/clock.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_notices.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_rewind_flow.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:butlery/widgets/menu/calendar/week_wish_of.dart';
import 'package:butlery/widgets/menu/placement_receipt_text.dart';
import 'package:butlery/widgets/menu/planning_reminder_offer_sheet.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';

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
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();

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

    // The suggestion goes into the week on screen, so its who's-home weighs
    // the dishes of that week.
    await calendarVm.loadWeek(
      WeekFillRest.targetWeek(calendarVm.currentWeekStart, clock.now()),
    );
    if (!mounted) return;
    // Hushållet del 5b: who is away on a trip weighs the suggestion too, read
    // now rather than when the week opened (Malin, kort A1).
    await calendarVm.refreshTrips();
    final plan = calendarVm.plan;
    if (!mounted || plan == null) return;

    // A week that got dishes meanwhile is filled, never overwritten.
    final effective = action == WeekAction.suggest && plan.isNotEmpty
        ? WeekAction.fillRest
        : action;
    var scope = WeekFillRest.scopeFor(
      effective,
      plan,
      now: clock.now(),
      dinnerDays: usualDinnerDays,
    );
    final previousAction = lastWeekAction;
    lastWeekAction = effective;

    // Only lunchboxes are open: nothing to suggest, so the boxes alone go in.
    if (scope.dinnerDays.isEmpty && effective != WeekAction.suggest) {
      await applyGeneratedToCalendar(
        skipConfirm: true,
        action: effective,
        boxesOnly: true,
        onPublished: _publishedHandler(effective, boxesOnly: true, wish: ''),
      );
      return;
    }

    final typed = promptController.text;
    final asked = typed.trim().isNotEmpty;
    final dinners = math.max(1, scope.dinnerDays.length);
    var promptText = asked ? typed : WeekFillRest.defaultWish(dinners);
    if (effective == WeekAction.fillRest) {
      // The rest follows the week's wish; what is typed now wins over its
      // diet and time, never over what it was to be without.
      final wish = await weekWishOf(plan);
      if (!mounted) return;
      if (!asked) {
        final inWeek = weekDishesOf(plan);
        promptText = WeekFillRest.restWish(dinners, wish.thrift, inWeek);
      }
      scope = scope.admitting(
        (r) => wish.joins(r, MealSlot.middag, asked: asked),
      );
    }
    // BUT-2157: a cancelled run places nothing, so the week stays as it was.
    final end = await menuVm.generateMenu(
      promptText,
      pantryFocus: wantPantry,
      answeredDoubts: answeredDoubts,
      scope: scope,
      admission: () => calendarVm.admissionFor(
        WeekFillRest.baseFor(effective, plan, clock.now()),
      ),
    );
    if (!mounted) return;
    if (end != MenuGenerationEnd.completed) {
      // The suggestion still on screen was made for the earlier action.
      lastWeekAction = previousAction;
      return;
    }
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
      // BUT-2129: announced at the publish, not at the ack. Reading the return
      // value left this path silent offline — the save never acks, so the
      // confirmation never arrived over a week the user could already see.
      await applyGeneratedToCalendar(
        skipConfirm: true,
        action: effective,
        onPublished: _publishedHandler(
          effective,
          unmatchedNotice: unmatchedNotice,
          wish: typed.trim(),
        ),
      );
    }

    // An empty field is no wish to remember.
    if (produced && mounted && typed.trim().isNotEmpty) {
      await afterMenuGenerated(text: promptText, pantryFocus: wantPantry);
    }
  }

  // Whether the placement under way has put its wish on the week.
  bool _wishRecorded = false;

  /// What happens the moment the suggestion is in the week on screen.
  void Function(int, WeeklyMenuPlan?) _publishedHandler(
    WeekAction? action, {
    String? unmatchedNotice,
    bool boxesOnly = false,
    String? wish,
  }) {
    final menuVm = context.read<MenuViewModel>();
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();
    return (placed, base) {
      // BUT-2157: once the suggestion is in the week it is no longer a draft.
      unawaited(menuVm.markDraftSaved());
      final plan = calendarVm.plan;
      if (plan != null) {
        rememberWeekWish(
          plan,
          wish ?? menuVm.lastPrompt,
          adds: boxesOnly || action == WeekAction.fillRest,
        );
        _wishRecorded = true;
      }
      if (!mounted) return;
      markSuggestionPlaced(true);
      // The saved week is drawn in Kalender, where Till inköpslista is.
      unawaited(setViewMode(VeckomenyViewMode.kalender));
      if (action == WeekAction.fillRest) calendarVm.discardOverflow();
      final tallies = menuVm.wishTalliesWithout(
        calendarVm.lastLeftovers.replacedRecipeIds,
      );
      if (action == null || action == WeekAction.suggest) {
        showAutoPlacedToast(
          placed,
          base: base,
          partial: menuVm.partialOutcome,
          tallies: tallies,
        );
      } else {
        showWeekReceipt(
          action: action,
          placed: placed,
          base: base,
          partial: menuVm.partialOutcome,
          tallies: tallies,
        );
      }
      if (unmatchedNotice != null) _showUnmatchedNotice(unmatchedNotice);
      if (placed > 0) unawaited(offerPlanningReminderIfDue(context));
    };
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

  /// BUT-1241: auto-distribute the generated menu onto the week on screen —
  /// the same week the calendar opens on. Confirms overwrite when a loaded
  /// suggestion goes over a week that already has entries, threads the parsed
  /// day pins, and surfaces failures here (lista mode never renders the
  /// calendar VM's error state). Returns the placed count, or null when
  /// cancelled / failed / nothing to place.
  ///
  /// [action] is what the suggestion was made for; null is a loaded one.
  /// [boxesOnly] places the week's lunchboxes without any generated dish.
  Future<int?> applyGeneratedToCalendar({
    bool skipConfirm = false,
    WeekAction? action,
    bool boxesOnly = false,
    void Function(int placed, WeeklyMenuPlan? base)? onPublished,
  }) async {
    final menuVm = context.read<MenuViewModel>();
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();
    if (!menuVm.hasMenu && !boxesOnly) return null;
    await calendarVm.loadWeek(
      WeekFillRest.targetWeek(calendarVm.currentWeekStart, clock.now()),
    );
    if (!mounted) return null;
    final what = action ?? lastWeekAction;
    if (!skipConfirm && calendarVm.hasEntries && what != WeekAction.fillRest) {
      final confirmed = await confirmOverwrite();
      if (!confirmed || !mounted) return null;
    }
    var parsed = boxesOnly ? null : await menuVm.parsedRequestForLastPrompt();
    if (!mounted) return null;
    final plan = calendarVm.plan;
    if (parsed != null && what != null && plan != null) {
      final now = clock.now();
      parsed = WeekFillRest.narrow(
        parsed,
        WeekFillRest.baseFor(what, plan, now),
        WeekFillRest.scopeFor(
          what,
          plan,
          now: now,
          dinnerDays: usualDinnerDays,
        ),
      );
    }
    _wishRecorded = false;
    final placed = await calendarVm.applyGeneratedMenu(
      boxesOnly ? const {} : menuVm.menu,
      replaceExisting: what != WeekAction.fillRest,
      parsedRequest: parsed,
      lunchboxDays: lunchboxDaysFor(parsed),
      onPublished: onPublished,
      choiceAdmitted: boxesOnly ? null : menuVm.choiceAdmitted,
      dishSwaps: boxesOnly ? const {} : menuVm.dishSwaps,
      dishWishes: boxesOnly ? null : menuVm.lastDishWishes,
    );
    if (placed == null &&
        _wishRecorded &&
        calendarVm.lastApplyLeftWeekUnchanged) {
      forgetWeekWish(plan);
    }
    if (placed == null && mounted) {
      final error = calendarVm.error;
      if (error != null) {
        showWeekPlacementFailure(
          context,
          what: error,
          weekUnchanged: calendarVm.lastApplyLeftWeekUnchanged,
          // The retry asks again whenever a week with entries is to be
          // replaced. The first confirmation covered the week as it was then;
          // by now the user may have changed it (the rollback is skipped when
          // they moved on), or an empty week may have been filled.
          onRetry: () => unawaited(
            applyGeneratedToCalendar(
              action: what,
              boxesOnly: boxesOnly,
              onPublished: onPublished,
            ),
          ),
        );
      }
    }
    return placed;
  }

  /// Footer primary action: auto-place, switch to kalender, offer Ångra.
  ///
  /// BUT-2124: both happen at PUBLISH, not at the save's ack. Offline the ack
  /// never comes, so the old order left the user in list mode watching a
  /// spinner while the week sat finished underneath it.
  Future<void> onPlaceAutomatically() async {
    await applyGeneratedToCalendar(
      onPublished: _publishedHandler(lastWeekAction),
    );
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
}
