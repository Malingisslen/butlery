// lib/viewmodels/hem/hem_week_review_controller.dart
//
// "Hur gick veckan" on Hem (hushållet del 8): what the card, the sheet and
// the band show, and the actions behind them. The rules (which week, when
// it settles silently) live in WeekReviewService; this only asks it.
library;

import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/next_week_mark.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';

/// Whether today's Sunday dinner is already cooked, as far as Hem knows: the
/// hero is tonight's Sunday dinner and its recipe was cooked today. A
/// household cooked mark is not read here, because Hem keeps no copy of the
/// week; the service then counts the dinner as open.
bool hemSundayDinnerCooked(HemViewModel hem) {
  final now = clock.now();
  final hero = hem.hero;
  final entry = hero?.entry;
  if (hero == null || entry == null || !hero.isTonight) return false;
  if (now.weekday != DateTime.sunday || entry.day != DayOfWeek.sun) {
    return false;
  }
  final cooked = hero.recipe?.lastCookedAt;
  return cooked != null &&
      cooked.year == now.year &&
      cooked.month == now.month &&
      cooked.day == now.day;
}

class HemWeekReviewController extends BaseViewModel {
  HemWeekReviewController({
    required WeekReviewService? service,
    required bool Function() sundayDinnerCooked,
  }) : _service = service,
       _sundayDinnerCooked = sundayDinnerCooked;

  factory HemWeekReviewController.fromServices(HemViewModel hem) =>
      HemWeekReviewController(
        service: ServiceLocator.tryGet<WeekReviewService>(),
        sundayDinnerCooked: () => hemSundayDinnerCooked(hem),
      );

  final WeekReviewService? _service;
  final bool Function() _sundayDinnerCooked;
  StreamSubscription<String>? _refusals;

  WeekReviewState _state = const WeekReviewNone();
  bool _busy = false;
  bool _failed = false;
  bool _retryLater = false;
  int _generation = 0;

  WeekReviewState get state => _state;

  /// An answer or Ångra is being written.
  bool get busy => _busy;

  /// The last answer or Ångra could not be written; the card or band stays.
  bool get failed => _failed;

  /// Ångra was asked before the settling reached the server: the button
  /// stays and the band asks to try again in a while.
  bool get retryLater => _retryLater;

  bool get enabled => _service?.isEnabled ?? false;

  /// Reads what to show now. Safe to call whenever Hem comes back into view;
  /// a later call wins over an earlier one still running.
  Future<void> refresh() async {
    final service = _service;
    if (service == null) return;
    _refusals ??= service.lateRefusals.listen((_) => unawaited(refresh()));
    final generation = ++_generation;
    try {
      final next = await service.check(
        sundayDinnerCooked: _sundayDinnerCooked(),
      );
      if (isDisposed || generation != _generation) return;
      _state = next;
      notifyListeners();
    } catch (e) {
      AppLogger.warning('Hem week review not read (${e.runtimeType})');
    }
  }

  /// "Stämmer" or the sheet's Spara: [cookedEntryIds] are the dinners cooked,
  /// [nextWeekEntryIds] those not cooked that are asked for next week. The
  /// band's Ångra takes both back. Returns how each of the latter ended; a
  /// dish that did not stand ([NextWeekMark.stands]) is not asked for.
  Future<List<NextWeekMark>> answer(
    WeekReviewCard card,
    Set<String> cookedEntryIds, {
    Set<String> nextWeekEntryIds = const {},
  }) async {
    var marks = const <NextWeekMark>[];
    await _write(() async {
      marks = await _service!.answer(
        card,
        cookedEntryIds,
        nextWeekEntryIds: nextWeekEntryIds,
      );
    }, then: refresh);
    return marks;
  }

  /// Whether the sheet offers "Ta med nästa vecka" on [dinner].
  bool canTakeNextWeek(WeekReviewCard card, WeekReviewDinner dinner) =>
      _service?.canTakeNextWeek(card, dinner) ?? false;

  /// The card's cross: hides it on this phone, nothing is deducted.
  Future<void> hide(WeekReviewCard card) async {
    final service = _service;
    if (service == null) return;
    _generation++;
    _state = const WeekReviewNone();
    notifyListeners();
    try {
      await service.hide(card);
    } catch (e) {
      AppLogger.warning('Hem week review not hidden (${e.runtimeType})');
    }
  }

  /// True when the groceries were put back and the band went.
  Future<bool> undo() async {
    final service = _service;
    if (service == null || _busy) return false;
    _busy = true;
    _failed = false;
    _retryLater = false;
    notifyListeners();
    var done = false;
    try {
      await service.undo();
      _generation++;
      _state = const WeekReviewNone();
      done = true;
    } on StateError {
      _retryLater = true;
    } catch (e) {
      AppLogger.warning('Hem week review not undone (${e.runtimeType})');
      _failed = true;
    } finally {
      _busy = false;
      if (!isDisposed) notifyListeners();
    }
    return done;
  }

  Future<void> closeBand(WeekReviewBand band) async {
    final service = _service;
    if (service == null) return;
    _generation++;
    _state = const WeekReviewNone();
    notifyListeners();
    try {
      await service.closeBand(band);
    } catch (e) {
      AppLogger.warning('Hem week review band not closed (${e.runtimeType})');
    }
  }

  Future<void> _write(
    Future<void> Function() write, {
    Future<void> Function()? then,
  }) async {
    if (_service == null || _busy) return;
    _busy = true;
    _failed = false;
    notifyListeners();
    try {
      await write();
      if (then != null) await then();
    } catch (e) {
      AppLogger.warning('Hem week review not saved (${e.runtimeType})');
      _failed = true;
    } finally {
      _busy = false;
      if (!isDisposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(_refusals?.cancel());
    super.dispose();
  }
}
