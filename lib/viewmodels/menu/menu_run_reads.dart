import 'dart:async';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';

/// The weeks and the pantry one run over two weeks has read, so neither week
/// waits for what the run already holds (BUT-2548). Made for one run and
/// dropped with it.
///
/// Never what an allergy decision reads: the household's allergens, who is
/// home and the trips are read anew for each week.
class MenuRunReads {
  MenuRunReads(this._service) {
    _subscriptions = [
      _service.revisions.listen(_onRevision),
      _service.weekWrites.listen(_onWritten),
    ];
  }

  final WeeklyMenuPlanService _service;
  late final List<StreamSubscription<Object?>> _subscriptions;
  final Map<DateTime, WeeklyMenuPlan> _known = {};
  final Map<DateTime, Future<WeeklyMenuPlanRead>> _reading = {};
  List<PantryItem>? _pantry;

  /// The week of [date], read at most once. A failed read is not kept, so the
  /// next caller asks again.
  Future<WeeklyMenuPlanRead> week(DateTime date) {
    final monday = IsoWeekUtils.weekStartOf(date);
    if (_known[monday] case final plan?) {
      return Future.value(WeeklyMenuPlanRead(plan: plan, readFailed: false));
    }
    return _reading[monday] ?? _read(monday);
  }

  Future<WeeklyMenuPlanRead> _read(DateTime monday) {
    late final Future<WeeklyMenuPlanRead> mine;
    // Saved or written meanwhile: this answer may be the week before that,
    // and a later read may be under way in its place.
    bool stands() => identical(_reading[monday], mine);
    Future<WeeklyMenuPlanRead> ask() async {
      try {
        final read = await _service.readWeek(monday);
        if (stands() && !read.readFailed) _known[monday] = read.plan;
        return read;
      } finally {
        if (stands()) unawaited(_reading.remove(monday));
      }
    }

    return _reading[monday] = mine = ask();
  }

  /// [plan] is its week as it is now.
  void know(WeeklyMenuPlan plan) =>
      _known[IsoWeekUtils.weekStartOf(plan.weekStartDate)] = plan;

  void _onRevision(WeekRevision revision) {
    final monday = IsoWeekUtils.weekStartOf(revision.to.weekStartDate);
    unawaited(_reading.remove(monday));
    // A person's own week and the household's share their Monday.
    if (_known[monday]?.id == revision.to.id) _known[monday] = revision.to;
  }

  void _onWritten(String? weekId) {
    _reading.clear();
    _known.removeWhere((_, plan) => weekId == null || plan.id == weekId);
  }

  /// The pantry as the run's first [read] found it.
  Future<List<PantryItem>> pantry(
    Future<List<PantryItem>> Function() read,
  ) async => _pantry ??= await read();

  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }
}
