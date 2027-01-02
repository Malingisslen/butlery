import 'dart:async';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/viewmodels/menu/two_week_run.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

enum WeekRewindEnd {
  restored,

  /// The week was changed after the suggestion, so it stays as it is.
  changed,

  /// The week could not be read or saved, so it stays as it is.
  failed,
}

/// Ångra for a suggestion over two weeks (BUT-2548): each week comes back
/// whole, dishes, boxes, who eats and parties, or stays untouched.
///
/// The two saves are not one transaction, so each week has its own answer.
class TwoWeekRewind {
  TwoWeekRewind({
    required this.rewinds,
    required WeeklyMenuPlanViewModel planVm,
    required WeeklyMenuPlanService service,
    WeekWishes? wishes,
    this.unsaved,
    this.onLateRefusal,
    this.savePatience = const Duration(seconds: 2),
  }) : _planVm = planVm,
       _service = service,
       _wishes = wishes;

  final List<WeekRewind> rewinds;
  final WeeklyMenuPlanViewModel _planVm;
  final WeeklyMenuPlanService _service;
  final WeekWishes? _wishes;

  /// The suggestion's own save of the last of [rewinds], while it has not been
  /// answered: that week cannot be told from a changed one until it is.
  final Future<WeekPassEnd>? unsaved;

  /// With no connection a save waits in the queue and is not answered until
  /// it is back; the week counts as restored meanwhile, as it is on screen.
  final Duration savePatience;

  /// A week counted as restored was refused after [savePatience].
  final void Function(WeekRewind rewind, WeekRewindEnd end)? onLateRefusal;

  final Map<WeekRewind, WeekRewindEnd> _ends = Map.identity();
  FilledWeekPair? _pair;

  /// What became of each of [rewinds], in their order.
  Future<List<WeekRewindEnd>> undo() {
    _pair = rewinds.isEmpty
        ? null
        : _planVm.forgetWeekPair(rewinds.first.before);
    return Future.wait([
      for (final rewind in rewinds)
        (_planVm.plan?.id == rewind.before.id && !_planVm.isDisposed
                ? _onScreen(rewind)
                : _offScreen(rewind))
            .then((end) => _noted(rewind, end)),
    ]);
  }

  /// One week back is enough to end the pair: the two are no longer one wish.
  /// With none back, also when that is known only after [savePatience], they
  /// still are.
  WeekRewindEnd _noted(WeekRewind rewind, WeekRewindEnd end) {
    _ends[rewind] = end;
    if (_ends.length == rewinds.length &&
        !_ends.containsValue(WeekRewindEnd.restored)) {
      _planVm.keepWeekPair(_pair);
      _pair = null;
    }
    return end;
  }

  Future<WeekRewindEnd> _onScreen(WeekRewind rewind) async =>
      rewind.armedOn(_planVm.plan)
      ? _saved(rewind, _rewindShown(rewind))
      : WeekRewindEnd.changed;

  Future<WeekRewindEnd> _rewindShown(WeekRewind rewind) async {
    if (await _planVm.rewindWeek(rewind)) return WeekRewindEnd.restored;
    // A conflict sets no error. The week is as it was before Ångra, so there
    // is nothing for the calendar to show in its place.
    final failed = _planVm.error != null;
    if (failed) _planVm.clearError();
    return failed ? WeekRewindEnd.failed : WeekRewindEnd.changed;
  }

  /// Whether the suggestion never got into [rewind]'s stored week, which is
  /// then as Ångra would leave it. Waits at most [savePatience].
  Future<bool> _neverSaved(WeekRewind rewind) async {
    final save = unsaved;
    if (save == null || !identical(rewind, rewinds.last)) return false;
    final refused = await TwoWeekRun.refused(
      save,
    ).timeout(savePatience, onTimeout: () => false);
    if (!refused) return false;
    final read = await _service.readWeek(rewind.before.weekStartDate);
    return !read.readFailed && read.plan.revId == rewind.before.revId;
  }

  Future<WeekRewindEnd> _offScreen(WeekRewind rewind) async {
    if (await _neverSaved(rewind)) return WeekRewindEnd.restored;
    final read = await _service.readWeek(rewind.before.weekStartDate);
    if (read.readFailed) return WeekRewindEnd.failed;
    return rewind.armedOn(read.plan)
        ? _saved(rewind, _saveOver(read.plan, rewind))
        : WeekRewindEnd.changed;
  }

  Future<WeekRewindEnd> _saveOver(
    WeeklyMenuPlan current,
    WeekRewind rewind,
  ) async {
    try {
      // With [current], so a box taken from the fridge or freezer is given
      // back in the same save.
      await _service.saveRevision(
        rewind.restoredOn(current).nextRevision(),
        previous: current,
      );
      return WeekRewindEnd.restored;
    } on WeekPlanConflictException {
      return await _neverSaved(rewind)
          ? WeekRewindEnd.restored
          : WeekRewindEnd.changed;
    } catch (e, stack) {
      if (await _neverSaved(rewind)) return WeekRewindEnd.restored;
      AppLogger.error('Ångra for a week off screen', e, 'TwoWeekRewind', stack);
      return WeekRewindEnd.failed;
    }
  }

  Future<WeekRewindEnd> _saved(
    WeekRewind rewind,
    Future<WeekRewindEnd> save,
  ) {
    var waiting = true;
    final settled = save.then((end) async {
      // Not before the save stands: what the week was to be without holds for
      // as long as its dishes do.
      if (end == WeekRewindEnd.restored) {
        await _wishes?.undo(rewind.before.weekStartDate);
      } else if (!waiting) {
        _noted(rewind, end);
        onLateRefusal?.call(rewind, end);
      }
      return end;
    });
    return settled.timeout(
      savePatience,
      onTimeout: () {
        waiting = false;
        return WeekRewindEnd.restored;
      },
    );
  }
}
