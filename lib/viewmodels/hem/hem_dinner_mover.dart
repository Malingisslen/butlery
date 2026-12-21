// lib/viewmodels/hem/hem_dinner_mover.dart
//
// "Inte i kväll": moves tonight's dinner to another day, and keeps the move
// for the band that offers Ändra and Ångra for the rest of the evening.
library;

import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/pick_new_dinner_day.dart';
import 'package:butlery/viewmodels/hem/hem_dinner_move.dart';
import 'package:butlery/viewmodels/hem/hem_dish_swap.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';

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
  }) : _write = write,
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
  final HemStrikeDinner? _strike;
  final bool Function(WeeklyMenuPlanEntry dish) _fitsTonight;
  final bool Function() _enabled;
  final WeeklyMenuPlan? Function() _plan;
  final HemHero? Function() _hero;
  final Set<DayOfWeek> Function() _fixedDays;
  final bool Function() _isAdult;
  final Future<void> Function() _reload;
  final DateTime Function() _now;

  bool _busy = false;
  bool _disposed = false;
  HemDinnerMove? _moved;
  HemDinnerStrike? _struck;
  DayOfWeek? _origin;
  DateTime? _movedOn;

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

  /// The move made this evening, for the band; null on any other day.
  HemDinnerMove? get moved {
    final on = _movedOn;
    final now = _now();
    if (_moved == null ||
        on == null ||
        on.year != now.year ||
        on.month != now.month ||
        on.day != now.day) {
      return null;
    }
    return _moved;
  }

  /// The dinner struck this evening, for the band; null on any other day.
  HemDinnerStrike? get struck {
    final on = _movedOn;
    final now = _now();
    if (_struck == null ||
        on == null ||
        on.year != now.year ||
        on.month != now.month ||
        on.day != now.day) {
      return null;
    }
    return _struck;
  }

  /// The days a person may pick by hand when the app finds none: the later
  /// days that are not fixed.
  List<DayOfWeek> get pickableDays => laterFreeOfRules(
    today: DayOfWeek.values[_now().weekday - 1],
    fixedDays: _fixedDays(),
  );

  /// The days Ändra offers: every other day of the week still ahead.
  List<DayOfWeek> get otherDays {
    final move = moved;
    if (move == null) return const [];
    final today = DayOfWeek.values[_now().weekday - 1];
    return [
      for (final d in DayOfWeek.values)
        if (d.index > today.index && d != move.to) d,
    ];
  }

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
          fitsTonight: _fitsTonight,
        )?.day;
    if (target == null) return const HemMoveResult(HemMoveStatus.noDay);
    final move = HemDinnerMove(
      weekOf: plan.weekStartDate,
      entryId: entry.id,
      title: entry.recipeTitle,
      from: entry.day,
      to: target,
    );
    final result = await _run(move);
    if (result.status == HemMoveStatus.moved) {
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
    final result = await _run(current.movedTo(day));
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
    final result = await _run(current.movedTo(origin));
    if (result.status == HemMoveStatus.moved) {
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
    final strike = HemDinnerStrike(
      weekOf: plan.weekStartDate,
      entry: entry,
      lunchboxes: plan.lunchboxes,
    );
    final status = await _runStrike(strike, undo: false);
    if (status == HemMoveStatus.moved) {
      _moved = null;
      _struck = strike;
      _movedOn = _now();
      _notify();
    }
    return HemMoveResult(status);
  }

  Future<HemMoveResult> _undoStrike(HemDinnerStrike strike) async {
    if (_busy) return const HemMoveResult(HemMoveStatus.busy);
    final status = await _runStrike(strike, undo: true);
    if (status == HemMoveStatus.moved) {
      _struck = null;
      _notify();
    }
    return HemMoveResult(status);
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
