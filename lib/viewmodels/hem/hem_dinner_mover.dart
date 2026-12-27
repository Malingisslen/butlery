// lib/viewmodels/hem/hem_dinner_mover.dart
//
// "Inte i kväll": moves tonight's dinner to another day, and keeps the move
// for the band that offers Ändra and Ångra for the rest of the evening.
library;

import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/menu/pick_new_dinner_day.dart';
import 'package:butlery/viewmodels/hem/hem_dinner_move.dart';
import 'package:butlery/viewmodels/hem/hem_dish_swap.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';
import 'package:butlery/viewmodels/hem/hem_lunch_leftovers.dart';
import 'package:butlery/viewmodels/menu/guest_questions.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';

export 'package:butlery/viewmodels/hem/hem_dinner_move.dart';

class HemDinnerMover extends ChangeNotifier {
  HemDinnerMover({
    required HemMoveDinner? write,
    required HemStrikeDinner? strike,
    required bool Function(WeeklyMenuPlanEntry dish) fitsTonight,
    required bool Function() enabled,
    required WeeklyMenuPlan? Function() plan,
    required HemHero? Function() hero,
    required Set<DayOfWeek> Function() fixedDays,
    required bool Function() isAdult,
    required Future<void> Function() reload,
    required DateTime Function() now,
    required Recipe? Function(String recipeId) recipeById,
    NextWeekService? Function()? nextWeek,
  }) : _write = write,
       _recipeById = recipeById,
       _nextWeek = nextWeek,
       _strike = strike,
       _fitsTonight = fitsTonight,
       _enabled = enabled,
       _plan = plan,
       _hero = hero,
       _fixedDays = fixedDays,
       _isAdult = isAdult,
       _reload = reload,
       _now = now;

  final HemMoveDinner? _write;
  final Recipe? Function(String recipeId) _recipeById;
  final HemStrikeDinner? _strike;
  final bool Function(WeeklyMenuPlanEntry dish) _fitsTonight;
  final bool Function() _enabled;
  final WeeklyMenuPlan? Function() _plan;
  final HemHero? Function() _hero;
  final Set<DayOfWeek> Function() _fixedDays;
  final bool Function() _isAdult;
  final Future<void> Function() _reload;
  final DateTime Function() _now;
  final NextWeekService? Function()? _nextWeek;

  bool _busy = false;
  bool _disposed = false;
  HemDinnerMove? _moved;
  HemDinnerStrike? _struck;
  DayOfWeek? _origin;
  DateTime? _movedOn;
  DateTime? _freedOn;
  String? _freedRecipeId;
  Map<BoxSlot, Lunchbox> _boxesBefore = const {};

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Tonight's dinner can move: the switch is on, it is tonight's planned
  /// dish, and the person may write the week (a teen cannot write a household
  /// week).
  bool get canMove {
    final hero = _hero();
    final plan = _plan();
    if (_write == null || plan == null || !_enabled()) return false;
    if (hero == null || hero.entry == null || !hero.isTonight) return false;
    return plan.householdId == null || _isAdult();
  }

  /// "Nästa vecka" is offered for tonight's dinner. Never for an evening of
  /// leftovers, which has no dish of its own to ask for.
  bool get canTakeNextWeek {
    final entry = _hero()?.entry;
    final plan = _plan();
    if (!canMove || _strike == null || entry == null || plan == null) {
      return false;
    }
    return _nextWeek?.call()?.canMarkEntry(plan, entry) ?? false;
  }

  /// Ändra also offers "Nästa vecka" for the dinner just moved.
  bool get canTakeMovedNextWeek {
    final move = moved;
    final plan = _plan();
    final service = _nextWeek?.call();
    if (move == null || plan == null || service == null || _strike == null) {
      return false;
    }
    return plan.entries.any(
      (e) => e.id == move.entryId && service.canMarkEntry(plan, e),
    );
  }

  /// The move taken back first, then as [takeNextWeek].
  Future<HemMoveResult> takeMovedNextWeek() async {
    final back = await undo();
    if (back.status != HemMoveStatus.moved) return back;
    return takeNextWeek();
  }

  bool _isToday(DateTime? on) {
    final now = _now();
    return on != null &&
        on.year == now.year &&
        on.month == now.month &&
        on.day == now.day;
  }

  /// The move made this evening, for the band; null on any other day.
  HemDinnerMove? get moved => _isToday(_movedOn) ? _moved : null;

  /// The dinner struck this evening, for the band; null on any other day.
  HemDinnerStrike? get struck => _isToday(_movedOn) ? _struck : null;

  /// The recipe moved or struck from tonight this evening. Closing the band
  /// keeps it; Ångra clears it.
  String? get freedRecipeId => _isToday(_freedOn) ? _freedRecipeId : null;

  /// The days whose lunch was leftovers from the moved or struck dinner and
  /// no longer is.
  List<DayOfWeek> get lostLunchDays => [
    for (final at in _lostLeftovers().keys)
      if (at.slot == MealSlot.lunch) at.day,
  ]..sort((a, b) => a.index.compareTo(b.index));

  Map<BoxSlot, Lunchbox> _lostLeftovers() {
    final plan = _plan();
    if (plan == null) return const {};
    final strike = struck;
    if (strike != null) {
      return hemLostLeftovers(
        strike.lunchboxes,
        plan,
        entryId: strike.entry.id,
        dinnerDay: strike.entry.day,
      );
    }
    final move = moved;
    final origin = _origin;
    if (move == null || origin == null) return const {};
    return hemLostLeftovers(
      _boxesBefore,
      plan,
      entryId: move.entryId,
      dinnerDay: origin,
    );
  }

  /// The days a person may pick by hand when the app finds none: the later
  /// days that are not fixed.
  List<DayOfWeek> get pickableDays => laterFreeOfRules(
    today: DayOfWeek.values[_now().weekday - 1],
    fixedDays: _fixedDays(),
  );

  /// The days Ändra offers: every other day of the week still ahead. A dinner
  /// leaving a party it was put on trades with the day it goes to, and guests
  /// are never served leftovers.
  List<DayOfWeek> get otherDays {
    final move = moved;
    if (move == null) return const [];
    final today = DayOfWeek.values[_now().weekday - 1];
    final plan = _plan();
    final entry = _movedEntry;
    final leaves = plan != null && entry != null && _leavesParty(plan, entry);
    return [
      for (final d in DayOfWeek.values)
        if (d.index > today.index &&
            d != move.to &&
            !(leaves && plan.hasBoxAt(d, MealSlot.middag)))
          d,
    ];
  }

  WeeklyMenuPlanEntry? get _movedEntry {
    final id = moved?.entryId;
    return _plan()?.entries.where((e) => e.id == id).firstOrNull;
  }

  /// What to ask before tonight's dinner is picked by hand for [day]: every
  /// dish that comes before guests with needs, at their party or in a box.
  List<GuestDish> guestQuestions(DayOfWeek day) =>
      _guestQuestions(_hero()?.entry, day);

  /// [guestQuestions] for Ändra, about the dinner already moved.
  List<GuestDish> movedGuestQuestions(DayOfWeek day) =>
      _guestQuestions(_movedEntry, day);

  /// [guestQuestions] for Ångra: a dish planned tonight since the move takes
  /// the moved dinner's place, which can be a party's.
  List<GuestDish> undoGuestQuestions() {
    final origin = _origin;
    return origin == null ? const [] : movedGuestQuestions(origin);
  }

  List<GuestDish> _guestQuestions(
    WeeklyMenuPlanEntry? entry,
    DayOfWeek day,
  ) {
    final plan = _plan();
    if (plan == null || entry == null || entry.day == day) return const [];
    GuestDish? ask(WeeklyMenuPlanEntry dish, Set<String> needs) => needs.isEmpty
        ? null
        : (dish: PlacedDish.ofEntry(dish, _recipeById), needs: needs);

    final there = plan.entryAt(day, MealSlot.middag);
    final own = plan.needsOn(day);
    final placed = PartyNeedsVerdict.needsToPlace(plan, day, MealSlot.middag);
    return [
      ?ask(entry, {
        if (_joinsParty(plan, entry, day)) ...own,
        // A box made from an empty evening gets the dish that comes there.
        if (there == null) ...placed.difference(own),
      }),
      if (there != null && _leavesParty(plan, entry))
        ?ask(there, plan.needsOn(entry.day)),
    ];
  }

  /// [entry] was put on the party of its day, which then stays there when the
  /// dish goes on.
  bool _leavesParty(WeeklyMenuPlan plan, WeeklyMenuPlanEntry entry) {
    final move = moved;
    return move != null &&
        move.entryId == entry.id &&
        move.joinsParty &&
        plan.isPartyOn(entry.day);
  }

  bool _joinsParty(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    DayOfWeek day,
  ) =>
      entry.day != day &&
      plan.isPartyOn(day) &&
      // Both parties stay where they are, also when the dishes trade.
      (_leavesParty(plan, entry) ||
          (plan.entryAt(day, MealSlot.middag) == null &&
              // A dinner with a party of its own trades the two instead.
              !plan.isPartyOn(entry.day)));

  /// "Inte i kväll": the app picks the day, or [day] when the person chose
  /// one by hand.
  Future<HemMoveResult> moveTonight({DayOfWeek? day}) async {
    final entry = _hero()?.entry;
    final plan = _plan();
    if (_busy) return const HemMoveResult(HemMoveStatus.busy);
    if (!canMove || entry == null || plan == null) {
      return const HemMoveResult(HemMoveStatus.unchanged);
    }
    final target =
        day ??
        pickNewDinnerDay(
          plan: plan,
          today: DayOfWeek.values[_now().weekday - 1],
          fixedDays: _fixedDays(),
          recipeFor: _recipeById,
          fitsTonight: _fitsTonight,
        )?.day;
    if (target == null) return const HemMoveResult(HemMoveStatus.noDay);
    final move = HemDinnerMove(
      weekOf: plan.weekStartDate,
      entryId: entry.id,
      title: entry.recipeTitle,
      from: entry.day,
      to: target,
      joinsParty: _joinsParty(plan, entry, target),
    );
    final result = await _freeing(entry.recipeId, () => _run(move));
    if (result.status == HemMoveStatus.moved) {
      _boxesBefore = plan.lunchboxes;
      _origin = move.from;
      _struck = null;
      _moved = move;
      _movedOn = _now();
      _notify();
    }
    return result;
  }

  /// Ändra: the same dish to [day] instead.
  Future<HemMoveResult> moveTo(DayOfWeek day) async {
    final current = moved;
    final origin = _origin;
    if (_busy) return const HemMoveResult(HemMoveStatus.busy);
    if (current == null || origin == null) {
      return const HemMoveResult(HemMoveStatus.unchanged);
    }
    final plan = _plan();
    final entry = plan?.entries
        .where((e) => e.id == current.entryId)
        .firstOrNull;
    final result = await _run(
      current.movedTo(
        day,
        joins: plan != null && entry != null && _joinsParty(plan, entry, day),
      ),
    );
    if (result.status == HemMoveStatus.moved) {
      final move = result.move!;
      _moved = day == origin ? null : move;
      _notify();
    }
    return result;
  }

  /// Ångra: the dish back on the day it left.
  Future<HemMoveResult> undo() async {
    final strike = struck;
    if (strike != null) return _undoStrike(strike);
    final current = moved;
    final origin = _origin;
    if (_busy) return const HemMoveResult(HemMoveStatus.busy);
    if (current == null || origin == null) {
      return const HemMoveResult(HemMoveStatus.unchanged);
    }
    final result = await _run(
      current.movedTo(origin, restore: _lostLeftovers()),
    );
    if (result.status == HemMoveStatus.moved) {
      _freedOn = null;
      _moved = null;
      _notify();
    }
    return result;
  }

  /// "Stryk": tonight's dinner leaves the week; Ångra puts it back.
  Future<HemMoveResult> strikeTonight() async {
    final entry = _hero()?.entry;
    final plan = _plan();
    if (_busy) return const HemMoveResult(HemMoveStatus.busy);
    if (!canMove || entry == null || plan == null || _strike == null) {
      return const HemMoveResult(HemMoveStatus.unchanged);
    }
    return _strikeEntry(entry, plan);
  }

  /// "Nästa vecka": the dish is asked for next week and tonight's dinner
  /// leaves the week; [undo] takes both back. Asked for first, so the dish is
  /// never gone from the week without being asked for.
  Future<HemMoveResult> takeNextWeek() async {
    final entry = _hero()?.entry;
    final plan = _plan();
    final service = _nextWeek?.call();
    if (_busy) return const HemMoveResult(HemMoveStatus.busy);
    if (!canTakeNextWeek || entry == null || plan == null || service == null) {
      return const HemMoveResult(HemMoveStatus.unchanged);
    }
    _busy = true;
    final NextWeekMark mark;
    try {
      mark = await service.markEntry(plan, entry);
    } finally {
      _busy = false;
    }
    if (!mark.stands) {
      return HemMoveResult(HemMoveStatus.saveFailed, null, mark);
    }
    final result = await _strikeEntry(entry, plan, nextWeek: mark);
    if (result.status != HemMoveStatus.moved) await service.undo(mark);
    return result;
  }

  Future<HemMoveResult> _strikeEntry(
    WeeklyMenuPlanEntry entry,
    WeeklyMenuPlan plan, {
    NextWeekMark? nextWeek,
  }) async {
    final strike = HemDinnerStrike(
      weekOf: plan.weekStartDate,
      entry: entry,
      lunchboxes: plan.lunchboxes,
      nextWeek: nextWeek,
    );
    final status = (await _freeing(
      entry.recipeId,
      () async => HemMoveResult(await _runStrike(strike, undo: false)),
    )).status;
    if (status == HemMoveStatus.moved) {
      _moved = null;
      _struck = strike;
      _movedOn = _now();
      _notify();
    }
    return HemMoveResult(status, null, nextWeek);
  }

  Future<HemMoveResult> _undoStrike(HemDinnerStrike strike) async {
    if (_busy) return const HemMoveResult(HemMoveStatus.busy);
    final status = await _runStrike(strike, undo: true);
    if (status != HemMoveStatus.moved) return HemMoveResult(status);
    _freedOn = null;
    _struck = null;
    _notify();
    final mark = strike.nextWeek;
    final service = _nextWeek?.call();
    if (mark == null || service == null) return HemMoveResult(status);
    final back = await service.undo(mark) == NextWeekUndo.undone;
    return HemMoveResult(status, null, null, back ? null : mark);
  }

  Future<HemMoveStatus> _runStrike(
    HemDinnerStrike strike, {
    required bool undo,
  }) async {
    final write = _strike;
    if (write == null) return HemMoveStatus.unchanged;
    _busy = true;
    HemMoveStatus status;
    try {
      status = switch (await write(strike, undo: undo)) {
        HemDishWrite.saved => HemMoveStatus.moved,
        HemDishWrite.changed => HemMoveStatus.unchanged,
        HemDishWrite.readFailed => HemMoveStatus.readFailed,
      };
    } catch (e) {
      AppLogger.warning('Hem dinner strike not saved (${e.runtimeType})');
      status = HemMoveStatus.saveFailed;
    } finally {
      _busy = false;
    }
    if (!_disposed) await _reload();
    return status;
  }

  /// Runs [write], which takes [recipeId] off tonight. Set before the write,
  /// as its reload already reads the freed evening.
  Future<HemMoveResult> _freeing(
    String recipeId,
    Future<HemMoveResult> Function() write,
  ) async {
    final on = _freedOn;
    final id = _freedRecipeId;
    _freedOn = _now();
    _freedRecipeId = recipeId;
    final result = await write();
    if (result.status != HemMoveStatus.moved) {
      _freedOn = on;
      _freedRecipeId = id;
    }
    return result;
  }

  /// The band is closed without undoing.
  void dismiss() {
    _moved = null;
    _struck = null;
    _notify();
  }

  Future<HemMoveResult> _run(HemDinnerMove move) async {
    final write = _write;
    if (write == null) return const HemMoveResult(HemMoveStatus.unchanged);
    _busy = true;
    HemMoveStatus status;
    try {
      status = switch (await write(move)) {
        HemDishWrite.saved => HemMoveStatus.moved,
        HemDishWrite.changed => HemMoveStatus.unchanged,
        HemDishWrite.readFailed => HemMoveStatus.readFailed,
      };
    } catch (e) {
      AppLogger.warning('Hem dinner move not saved (${e.runtimeType})');
      status = HemMoveStatus.saveFailed;
    } finally {
      _busy = false;
    }
    if (!_disposed) await _reload();
    return HemMoveResult(status, status == HemMoveStatus.moved ? move : null);
  }
}
