/// Fills two weeks from one wish (BUT-2548): the same pass over one week and
/// then the next, each with its own fixed days, trips, eaters and allergies.
/// Decides the order, what belongs to each week and what became of it; the
/// passes and the reads are handed in.
library;

import 'dart:async';

import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/viewmodels/menu/menu_run_reads.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';

/// A wish that filled two weeks, kept while its text stands in the field, so
/// a later press treats each week as the run did.
class TwoWeekPair {
  const TwoWeekPair({
    required this.text,
    required this.first,
    required this.passes,
  });

  final String text;

  /// Monday of the first week.
  final DateTime first;
  final ({MenuWeekPass first, MenuWeekPass second}) passes;

  DateTime get second => weekAfter(first);

  bool holds(DateTime week) => week == first || week == second;

  MenuWeekPass passOf(DateTime week) =>
      week == first ? passes.first : passes.second;

  static DateTime weekAfter(DateTime monday) =>
      DateTime(monday.year, monday.month, monday.day + DateTime.daysPerWeek);
}

enum TwoWeekEnd {
  /// Neither week had an open meal, so nothing was generated.
  bothFull,

  /// Nothing was placed. With a [TwoWeekOutcome.pair] it was the second week,
  /// alone, that failed; without one the pass has said why.
  stopped,

  /// At least one week got its dishes.
  placed,
}

class TwoWeekOutcome {
  const TwoWeekOutcome(
    this.end, {
    this.pair,
    this.first,
    this.second,
    this.cancelled = false,
    this.firstWasFull = false,
    this.secondWasFull = false,
    this.unsaved,
    this.guestDaysKept = const {},
  });

  final TwoWeekEnd end;
  final TwoWeekPair? pair;
  final WeekPlacement? first;
  final WeekPlacement? second;
  final bool cancelled;
  final bool firstWasFull;
  final bool secondWasFull;

  /// Weekdays the wish named guests for whose meal was planned already.
  final Set<DayOfWeek> guestDaysKept;

  /// The last placed week's pass while the server has not answered for its
  /// save: the second's, or the first's when the run went no further.
  final Future<WeekPassEnd>? unsaved;

  List<WeekPlacement> get placements => [?first, ?second];

  /// Both weeks have what the wish asked for, filled now or before it.
  bool get bothPlanned =>
      end == TwoWeekEnd.placed &&
      (first != null || firstWasFull) &&
      (second != null || secondWasFull);

  /// The second week was to be filled and was not, though nobody stopped it.
  bool get secondFailed =>
      end == TwoWeekEnd.placed &&
      second == null &&
      !secondWasFull &&
      !cancelled;
}

typedef _Filled = ({
  WeekPassEnd end,
  WeekPlacement? placement,
  Future<WeekPassEnd>? unsaved,
});

class TwoWeekRun {
  TwoWeekRun({
    required this.runPass,
    required this.loadWeek,
    required this.shownWeek,
    required this.shownPlan,
    required this.readWeek,
    required this.stateOf,
    required this.scopeOf,
    required this.keepScreen,
    required this.keepTray,
    this.reads,
    this.savePatience = const Duration(seconds: 10),
  });

  final Future<WeekPassEnd> Function(WeekPassRequest request) runPass;
  final Future<void> Function(DateTime week) loadWeek;
  final DateTime Function() shownWeek;
  final WeeklyMenuPlan? Function() shownPlan;

  /// Null when the week could not be read.
  final Future<WeeklyMenuPlan?> Function(DateTime week) readWeek;
  final WeekFillState Function(WeeklyMenuPlan plan) stateOf;
  final MenuWeekScope Function(WeekAction action, WeeklyMenuPlan plan) scopeOf;

  /// Remembers the suggestion on screen; the answer puts it back.
  final void Function() Function() keepScreen;

  /// Remembers the dishes the week on screen had no room for. The answer with
  /// `adds` adds them to the next week's, which would otherwise take their
  /// place, and answers in turn with what undoes that week's tray.
  final void Function() Function({required bool adds}) Function() keepTray;

  /// What the run's passes share.
  final MenuRunReads? reads;

  /// How long the first week may wait for its save before the run ends without
  /// it: with no connection the server never answers. The second is never
  /// waited for, as a suggestion for one week is not; a refusal is told of
  /// through [TwoWeekOutcome.unsaved].
  final Duration savePatience;

  bool _cancelled = false;
  void cancel() => _cancelled = true;

  /// Fills [first] and the week after it, and shows [startWeek] again.
  ///
  /// [passes] are those of an earlier run of the same wish, so filling what is
  /// open again keeps each week's part of it.
  Future<TwoWeekOutcome> fill({
    required DateTime first,
    required DateTime startWeek,
    required String typed,
    required ParsedMenuRequest wish,
    bool pantryFocus = false,
    Set<String> answeredDoubts = const {},
    ({MenuWeekPass first, MenuWeekPass second})? passes,
  }) async {
    final second = TwoWeekPair.weekAfter(first);
    await loadWeek(first);
    final firstPlan = shownPlan();
    if (firstPlan == null || shownWeek() != first) {
      return const TwoWeekOutcome(TwoWeekEnd.stopped);
    }
    final secondPlan = await readWeek(second);
    final firstState = stateOf(firstPlan);
    final secondState = secondPlan == null
        ? WeekFillState.unknown
        : stateOf(secondPlan);
    final firstIsFull = firstState == WeekFillState.full;
    final secondIsFull = secondState == WeekFillState.full;
    if (firstIsFull && secondIsFull) {
      await _show(startWeek, from: first);
      return const TwoWeekOutcome(
        TwoWeekEnd.bothFull,
        firstWasFull: true,
        secondWasFull: true,
      );
    }

    final firstScope = scopeOf(_actionFor(firstState), firstPlan);
    final secondScope = secondPlan == null
        ? null
        : scopeOf(_actionFor(secondState), secondPlan);
    final shares =
        passes ?? _sharesOf(firstScope, firstPlan, secondScope, secondPlan);
    // A week without room for any of the dishes it shares gets none of them.
    final firstFull =
        firstIsFull || _isLeftOut(wish, shares.first, firstState, firstScope);
    final secondFull =
        secondIsFull ||
        _isLeftOut(wish, shares.second, secondState, secondScope);
    final pair = TwoWeekPair(text: typed.trim(), first: first, passes: shares);
    final guestDays = _guestDaysKept(
      wish,
      shares.first,
      firstPlan: firstPlan,
      secondPlan: secondPlan,
      firstFull: firstFull,
      secondFull: secondFull,
    );
    WeekPassRequest request({
      required DateTime week,
      required WeekFillState state,
      required MenuWeekPass pass,
      required Iterable<WeeklyMenuPlanEntry> beside,
      required bool quiet,
      required bool Function(WeekPlacement) onPlaced,
    }) => WeekPassRequest(
      action: _actionFor(state),
      typed: typed,
      pantryFocus: pantryFocus,
      answeredDoubts: answeredDoubts,
      week: week,
      pass: pass,
      repeatRecipeIds: {for (final dish in beside) dish.recipeId},
      quiet: quiet,
      keepsTray: wish.sharesDishes,
      isCancelled: () => _cancelled,
      onPlaced: onPlaced,
      reads: reads,
    );

    _Filled? firstFilled;
    if (!firstFull) {
      firstFilled = await _filled(
        (onPlaced) => request(
          week: first,
          state: firstState,
          pass: shares.first,
          beside: secondPlan?.entries ?? const [],
          quiet: false,
          onPlaced: onPlaced,
        ),
        awaitsSave: true,
      );
      if (firstFilled.placement == null) {
        if (_cancelled) await _show(startWeek, from: first);
        return TwoWeekOutcome(TwoWeekEnd.stopped, cancelled: _cancelled);
      }
    }

    TwoWeekOutcome placed([_Filled? secondFilled]) => TwoWeekOutcome(
      TwoWeekEnd.placed,
      pair: pair,
      first: firstFilled?.placement,
      second: secondFilled?.placement,
      cancelled: _cancelled,
      firstWasFull: firstFull,
      secondWasFull: secondFull,
      unsaved: secondFilled?.unsaved ?? firstFilled?.unsaved,
      guestDaysKept: guestDays,
    );

    // A week still waiting for its save refuses the next placement.
    final goesOn =
        !secondFull &&
        !_cancelled &&
        firstFilled?.unsaved == null &&
        shownWeek() == first;
    if (!goesOn) {
      await _show(startWeek, from: first);
      return placed();
    }

    final putScreenBack = keepScreen();
    final addTray = keepTray();
    final secondFilled = await _filled(
      (onPlaced) => request(
        week: second,
        state: secondState,
        pass: shares.second,
        beside: firstFilled?.placement?.published.entries ?? firstPlan.entries,
        // Its own message and retry belong to the week on screen, which is not
        // this one once the run is back where it began.
        quiet: true,
        onPlaced: onPlaced,
      ),
      awaitsSave: false,
    );
    putScreenBack();
    final undoTray = addTray(adds: firstFilled != null);
    if (secondFilled.unsaved case final save?) {
      unawaited(_ifRefused(save, undoTray));
    }
    await _show(startWeek, from: second);
    if (firstFilled != null || secondFilled.placement != null) {
      return placed(secondFilled);
    }
    return TwoWeekOutcome(
      TwoWeekEnd.stopped,
      pair: _cancelled ? null : pair,
      cancelled: _cancelled,
    );
  }

  // A week the user has moved to meanwhile stays on screen.
  Future<void> _show(DateTime week, {required DateTime from}) async {
    if (week != from && shownWeek() == from) await loadWeek(week);
  }

  static WeekAction _actionFor(WeekFillState state) =>
      state == WeekFillState.empty ? WeekAction.suggest : WeekAction.fillRest;

  ({MenuWeekPass first, MenuWeekPass second}) _sharesOf(
    MenuWeekScope firstScope,
    WeeklyMenuPlan firstPlan,
    MenuWeekScope? secondScope,
    WeeklyMenuPlan? secondPlan,
  ) {
    MenuWeekPass pass({required bool isFirst}) => MenuWeekPass(
      isFirst: isFirst,
      firstWeekFrom: firstScope.fromWeekday,
      openInFirst: firstScope.dinnerDays.length,
      openInSecond: secondScope?.dinnerDays.length ?? DateTime.daysPerWeek,
      lunchesInFirst: _openLunches(firstScope, firstPlan),
      lunchesInSecond: secondScope == null || secondPlan == null
          ? DateTime.daysPerWeek
          : _openLunches(secondScope, secondPlan),
    );
    return (first: pass(isFirst: true), second: pass(isFirst: false));
  }

  static int _openLunches(MenuWeekScope scope, WeeklyMenuPlan plan) =>
      scope.dinnerDays.isEmpty
      ? 0
      : DayOfWeek.values
            .where(
              (day) =>
                  day.isoWeekday >= scope.fromWeekday &&
                  !plan.isOccupied(day, MealSlot.lunch),
            )
            .length;

  /// Whether [wish] leaves nothing for the week of [pass], which would else be
  /// filled as if nothing had been counted. A week with only lunchboxes open
  /// is asked for no dishes anyway.
  static bool _isLeftOut(
    ParsedMenuRequest wish,
    MenuWeekPass pass,
    WeekFillState state,
    MenuWeekScope? scope,
  ) {
    if (!wish.sharesDishes || scope == null) return false;
    if (scope.dinnerDays.isEmpty && state != WeekFillState.empty) return false;
    return wish.forPass(pass).isEmpty;
  }

  static Set<DayOfWeek> _guestDaysKept(
    ParsedMenuRequest wish,
    MenuWeekPass firstPass, {
    required WeeklyMenuPlan firstPlan,
    required WeeklyMenuPlan? secondPlan,
    required bool firstFull,
    required bool secondFull,
  }) {
    final kept = <DayOfWeek>{};
    for (final count in wish.eaterCounts) {
      final inFirst = firstPass.takesGuestsOn(count.weekdayIndex);
      final plan = inFirst ? firstPlan : secondPlan;
      if (plan == null) continue;
      final day = DayOfWeek.values[count.weekdayIndex - 1];
      // A party takes the dish that stands there as its main one.
      final planned =
          !count.isParty &&
          plan.isOccupied(day, mapMealTypeToSlot(count.mealType));
      if (planned || (inFirst ? firstFull : secondFull)) kept.add(day);
    }
    return kept;
  }

  static Future<void> _ifRefused(
    Future<WeekPassEnd> save,
    void Function() then,
  ) async {
    if (await refused(save)) then();
  }

  /// Whether the pass [save] belongs to ended without its week being saved.
  static Future<bool> refused(Future<WeekPassEnd> save) async {
    try {
      return await save != WeekPassEnd.placed;
    } catch (_) {
      return true;
    }
  }

  /// One week's pass: answered when its save is, or after [savePatience]; not
  /// [awaitsSave], as soon as the dishes are in the week.
  Future<_Filled> _filled(
    WeekPassRequest Function(bool Function(WeekPlacement) onPlaced) request, {
    required bool awaitsSave,
  }) {
    final answer = Completer<_Filled>();
    WeekPlacement? placement;
    Timer? patience;
    late final Future<WeekPassEnd> pass;
    pass = runPass(
      request((placed) {
        // A later "Försök igen" answers for itself.
        if (answer.isCompleted) return false;
        placement = placed;
        void goOn() {
          if (answer.isCompleted) return;
          answer.complete((
            end: WeekPassEnd.placed,
            placement: placed,
            unsaved: pass,
          ));
        }

        // Not at once: the pass is still putting the week on screen.
        awaitsSave
            ? patience = Timer(savePatience, goOn)
            : scheduleMicrotask(goOn);
        return true;
      }),
    );
    unawaited(
      pass.then(
        (end) {
          patience?.cancel();
          if (answer.isCompleted) return;
          answer.complete((
            end: end,
            placement: end == WeekPassEnd.placed ? placement : null,
            unsaved: null,
          ));
        },
        onError: (Object error, StackTrace stack) {
          patience?.cancel();
          if (!answer.isCompleted) answer.completeError(error, stack);
        },
      ),
    );
    return answer.future;
  }
}
