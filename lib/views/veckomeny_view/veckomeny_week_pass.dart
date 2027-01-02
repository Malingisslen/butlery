import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_notices.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_placement_flow.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:butlery/widgets/menu/calendar/week_wish_of.dart';
import 'package:butlery/widgets/menu/planning_reminder_offer_sheet.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:butlery/widgets/realtime/conflict_snackbar.dart';

/// One suggestion for one week: read the week, generate for its open places,
/// put the dishes there and say so.
extension VeckomenyWeekPass<T extends StatefulWidget>
    on VeckomenyPlacementFlow<T> {
  Future<WeekPassEnd> runPass(WeekPassRequest request) async {
    final WeekPassRequest(
      :action,
      :typed,
      :pantryFocus,
      :answeredDoubts,
      :reads,
    ) = request;
    var handedOver = false;
    final onPlaced = request.onPlaced == null
        ? null
        : (WeekPlacement placement) =>
              handedOver = request.onPlaced!(placement);
    bool isCancelled() => request.isCancelled?.call() ?? false;
    final menuVm = context.read<MenuViewModel>();
    final calendarVm = context.read<WeeklyMenuPlanViewModel>();

    // The suggestion goes into the week on screen, so its who's-home weighs
    // the dishes of that week.
    final week =
        request.week ??
        WeekFillRest.targetWeek(calendarVm.currentWeekStart, clock.now());
    await (reads == null
        ? calendarVm.loadWeek(week)
        : calendarVm.loadWeekFrom(reads, week));
    if (!mounted) return WeekPassEnd.notPlaced;
    // Hushållet del 5b: who is away on a trip weighs the suggestion too, read
    // now rather than when the week opened (Malin, kort A1).
    await calendarVm.refreshTrips();
    final plan = calendarVm.plan;
    if (!mounted ||
        plan == null ||
        isCancelled() ||
        !_shows(calendarVm, request.week)) {
      return WeekPassEnd.notPlaced;
    }

    // A week that got dishes meanwhile is filled, never overwritten.
    final effective = action == WeekAction.suggest && plan.isNotEmpty
        ? WeekAction.fillRest
        : action;
    var scope = WeekFillRest.scopeFor(
      effective,
      plan,
      now: clock.now(),
      dinnerDays: usualDinnerDays,
    ).besideWeek(request.pass, request.repeatRecipeIds);
    final previousAction = lastWeekAction;
    lastWeekAction = effective;

    // Only lunchboxes are open: nothing to suggest, so the boxes alone go in.
    if (scope.dinnerDays.isEmpty && effective != WeekAction.suggest) {
      final boxes = await applyGeneratedToCalendar(
        skipConfirm: true,
        action: effective,
        boxesOnly: true,
        quiet: request.quiet,
        onPublished: _publishedHandler(
          effective,
          boxesOnly: true,
          wish: '',
          notice: request.notice,
          onPlaced: onPlaced,
        ),
      );
      return boxes == null ? WeekPassEnd.notPlaced : WeekPassEnd.placed;
    }

    final asked = typed.trim().isNotEmpty;
    final dinners = math.max(1, scope.dinnerDays.length);
    var promptText = asked ? typed : WeekFillRest.defaultWish(dinners);
    if (effective == WeekAction.fillRest) {
      // The rest follows the week's wish; what is typed now wins over its
      // diet and time, never over what it was to be without.
      final wish = await weekWishOf(plan);
      if (!mounted) return WeekPassEnd.notPlaced;
      if (!asked) {
        final inWeek = weekDishesOf(plan);
        promptText = WeekFillRest.restWish(dinners, wish.thrift, inWeek);
      }
      scope = scope.admitting(
        (r) => wish.joins(r, MealSlot.middag, asked: asked),
        diets: asked ? const {} : wish.dietsAt(MealSlot.middag),
      );
    }
    // BUT-2157: a cancelled run places nothing, so the week stays as it was.
    final end = await menuVm.generateMenu(
      promptText,
      pantryFocus: pantryFocus,
      answeredDoubts: answeredDoubts,
      scope: scope,
      admission: () => calendarVm.admissionFor(
        WeekFillRest.baseFor(effective, plan, clock.now()),
      ),
      reads: reads,
    );
    if (!mounted) return WeekPassEnd.notPlaced;
    if (end != MenuGenerationEnd.completed) {
      // The suggestion still on screen was made for the earlier action.
      lastWeekAction = previousAction;
      return WeekPassEnd.notPlaced;
    }
    // BUT-2741: a failed generation keeps the earlier suggestion in the view
    // model, so hasMenu alone would put that one in the week.
    if (menuVm.hasError) {
      lastWeekAction = previousAction;
      // Lista is where the error is drawn.
      if (!request.quiet) await setViewMode(VeckomenyViewMode.lista);
      return WeekPassEnd.notPlaced;
    }
    if (request.quiet &&
        (!menuVm.hasMenu || !VeckomenyConnectivity.isOnlineNow())) {
      return WeekPassEnd.notPlaced;
    }
    markSuggestionPlaced(false);

    // P6-U01: "Inga recept matchar" is drawn in Lista, so a generation that
    // matched nothing goes there to say so. The week is untouched.
    if (menuVm.noMatchOutcome != null) {
      await setViewMode(VeckomenyViewMode.lista);
      return WeekPassEnd.notPlaced;
    }

    // P6-U01: offline during generation. The flow's "avbrutet, tidigare
    // vecka orörd": nothing is placed, the saved
    // week stays as it was, and the suggestion waits in Lista.
    if (menuVm.hasMenu && !VeckomenyConnectivity.isOnlineNow()) {
      await setViewMode(VeckomenyViewMode.lista);
      if (!mounted) return WeekPassEnd.notPlaced;
      SnackBarUtils.showInfo(
        context,
        context.l10n.menuGenerateOfflineStopped,
        showCloseButton: true,
      );
      return WeekPassEnd.notPlaced;
    }

    final pantryFoundNothing =
        pantryFocus && menuVm.hasMenu && menuVm.pantryFocusFoundNothing;
    if (pantryFoundNothing && onPlaced == null) {
      SnackBarUtils.showInfo(context, context.l10n.menuQuickPantryNothing);
    }

    final unmatchedNotice = menuVm.hasMenu
        ? recurringRuleUnmatchedNotice(
            context.l10n,
            menuVm.unmatchedRules,
            // Every day of a later week is still to come.
            request.week?.isAfter(clock.now()) ?? false
                ? DayOfWeek.mon
                : DayOfWeek.fromDateTime(clock.now()),
            lostToDiet: menuVm.rulesLostToDiet,
          )
        : null;
    // The placement receipt clears the snackbars, so the notice queues
    // behind it instead of going first.
    if (unmatchedNotice != null && !menuVm.hasMenu) {
      showUnmatchedNotice(unmatchedNotice);
    }

    final produced = menuVm.hasMenu;
    if (produced && onPlaced == null) {
      markRevealing();
    }

    var placed = false;
    if (menuVm.hasMenu) {
      // Cancelled, or another week chosen, after the dishes were found.
      if (isCancelled() || !_shows(calendarVm, request.week)) {
        return WeekPassEnd.notPlaced;
      }
      // BUT-2129: announced at the publish, not at the ack. Reading the return
      // value left this path silent offline — the save never acks, so the
      // confirmation never arrived over a week the user could already see.
      final dishes = await applyGeneratedToCalendar(
        skipConfirm: true,
        action: effective,
        quiet: request.quiet,
        onPublished: _publishedHandler(
          effective,
          unmatchedNotice: unmatchedNotice,
          wish: typed.trim(),
          pantryFoundNothing: pantryFoundNothing,
          notice: request.notice,
          keepsTray: request.keepsTray,
          onPlaced: onPlaced,
        ),
      );
      placed = dishes != null;
    }

    // An empty field is no wish to remember.
    if (produced &&
        mounted &&
        typed.trim().isNotEmpty &&
        (onPlaced == null || !placed) &&
        // A quiet week's caller went on when it took over.
        !(request.quiet && handedOver)) {
      await afterMenuGenerated(text: promptText, pantryFocus: pantryFocus);
    }
    return placed ? WeekPassEnd.placed : WeekPassEnd.notPlaced;
  }

  static bool _shows(WeeklyMenuPlanViewModel calendarVm, DateTime? week) =>
      week == null || calendarVm.currentWeekStart == week;

  /// What happens the moment the suggestion is in the week on screen.
  void Function(int, WeeklyMenuPlan?) _publishedHandler(
    WeekAction? action, {
    String? unmatchedNotice,
    bool boxesOnly = false,
    String? wish,
    bool pantryFoundNothing = false,
    String? notice,
    bool keepsTray = false,
    bool Function(WeekPlacement placement)? onPlaced,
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
        weekWishRecorded = true;
      }
      if (!mounted) return;
      markSuggestionPlaced(true);
      if (onPlaced != null && action != null && base != null && plan != null) {
        final taken = onPlaced(
          WeekPlacement(
            action: action,
            base: base,
            published: plan,
            leftovers: calendarVm.lastLeftovers,
            partial: boxesOnly ? null : menuVm.partialOutcome,
            tallies: boxesOnly
                ? (safe: null, cheap: null)
                : menuVm.wishTalliesWithout(
                    calendarVm.lastLeftovers.replacedRecipeIds,
                    whenMet: true,
                  ),
            boxesUnreadable: calendarVm.lastStockLunchReadFailed,
            pantryFoundNothing: pantryFoundNothing,
            unmatchedNotice: unmatchedNotice,
          ),
        );
        if (taken) {
          if (action == WeekAction.fillRest && !keepsTray) {
            calendarVm.discardOverflow();
          }
          return;
        }
      }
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
      if (notice != null) SnackBarUtils.showInfo(context, notice);
      if (unmatchedNotice != null) showUnmatchedNotice(unmatchedNotice);
      if (placed > 0) unawaited(offerPlanningReminderIfDue(context));
    };
  }

  void showUnmatchedNotice(String message) {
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

  /// BUT-1241: auto-distribute the generated menu onto the week on screen —
  /// the same week the calendar opens on. Confirms overwrite when a loaded
  /// suggestion goes over a week that already has entries, threads the parsed
  /// day pins, and surfaces failures here (lista mode never renders the
  /// calendar VM's error state). Returns the placed count, or null when
  /// cancelled / failed / nothing to place.
  ///
  /// [action] is what the suggestion was made for; null is a loaded one.
  /// [boxesOnly] places the week's lunchboxes without any generated dish.
  /// [quiet] leaves a failure to the caller.
  Future<int?> applyGeneratedToCalendar({
    bool skipConfirm = false,
    WeekAction? action,
    bool boxesOnly = false,
    bool quiet = false,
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
    weekWishRecorded = false;
    final placed = await calendarVm.applyGeneratedMenu(
      boxesOnly ? const {} : menuVm.menu,
      replaceExisting: what != WeekAction.fillRest,
      parsedRequest: parsed,
      lunchboxDays: lunchboxDaysFor(parsed),
      onPublished: onPublished,
      choiceAdmitted: boxesOnly ? null : menuVm.choiceAdmitted,
      dishSwaps: boxesOnly ? const {} : menuVm.dishSwaps,
      dishWishes: boxesOnly ? null : menuVm.lastDishWishes,
      onConflictElsewhere: quiet ? (c) => secondWeekConflict = c : null,
    );
    if (placed == null &&
        weekWishRecorded &&
        (calendarVm.lastApplyLeftWeekUnchanged ||
            // The run has gone back to its first week by then.
            (quiet && calendarVm.lastApplyRefused))) {
      forgetWeekWish(plan);
    }
    if (placed == null && mounted) {
      final error = calendarVm.error;
      if (quiet) {
        calendarVm.clearError();
      } else if (error != null) {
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

  /// Asks about each word of the wish that may be an allergy the app did not
  /// read (Malin 2026-12-04: stanna och fråga), and returns the phrases the
  /// user answered for. Null means no menu is made.
  Future<Set<String>?> answerAllergyDoubts(MenuViewModel menuVm) =>
      runAllergyDoubtLoop(
        context: context,
        menuVm: menuVm,
        controller: promptController,
        isMounted: () => mounted,
      );

  /// "Behåll min" for a week that is not on screen, after the receipt there.
  void offerToKeepMine(WeekConflict conflict) {
    final planVm = context.read<WeeklyMenuPlanViewModel>();
    ConflictSnackBar.showWeekSavedElsewhere(
      context,
      onKeepMine: () => planVm.keepMine(conflict),
      waitsItsTurn: true,
    );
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
}
