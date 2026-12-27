import 'dart:collection';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/menu/household_week_removed_people.dart';

/// What an Ångra after "Rensa veckan" could not lay back.
typedef RefusedUndo = ({
  List<WeeklyMenuPlanEntry> entries,
  WeekParties? parties,
});

extension RefusedUndoSum on RefusedUndo {
  RefusedUndo and(List<WeeklyMenuPlanEntry> more, WeekParties? moreParties) => (
    entries: [...entries, ...more],
    parties: moreParties == null
        ? parties
        : {
            ...?parties,
            for (final MapEntry(key: day, value: needs) in moreParties.entries)
              day: {...?parties?[day], ...needs},
          },
  );
}

/// The dishes Ångra after "Rensa veckan" lays back, and the saves doing it.
typedef UndoInMerge = ({List<WeeklyMenuPlanEntry> entries, List<String> by});

/// BUT-2215: a refused save of the week. [local] is the copy the user's edit
/// produced, [remote] the week the server kept.
class WeekConflict {
  const WeekConflict({required this.local, required this.remote});

  final WeeklyMenuPlan local;
  final WeeklyMenuPlan remote;
}

/// A save of the household week met someone else's save first and was laid
/// on top of it (BUT-2561). [before] is my week as I saved it, [after] the
/// week that now stands.
class HouseholdMerge {
  const HouseholdMerge({
    required this.outcome,
    required this.before,
    required this.after,
    this.overridden = const [],
    this.lost = const [],
  });

  final HouseholdMergeOutcome outcome;
  final WeeklyMenuPlan before;
  final WeeklyMenuPlan after;

  /// Their dishes my edit replaced.
  final List<WeeklyMenuPlanEntry> overridden;

  /// My dishes that did not come along.
  final List<WeeklyMenuPlanEntry> lost;
}

/// A save of the household week replaced the one on screen.
class HouseholdWeekChange {
  const HouseholdWeekChange({
    required this.before,
    required this.after,
    this.savedHere = false,
  });

  final WeeklyMenuPlan before;
  final WeeklyMenuPlan after;

  /// [after] is a merge this week menu saved while another revision was on
  /// screen, so it is not someone else's change.
  final bool savedHere;
}

/// What `WeekConflictManager` reads and does on the week menu's view model.
class WeekConflictHost {
  const WeekConflictHost({
    required this.shown,
    required this.show,
    required this.isDisposed,
    required this.publishThenSave,
    required this.clearError,
    required this.setError,
    required this.refresh,
    required this.suitsLunchbox,
    required this.readRosterIds,
    this.recipeFor,
  });

  final WeeklyMenuPlan? Function() shown;

  /// Puts a week on screen.
  final void Function(WeeklyMenuPlan plan) show;
  final bool Function() isDisposed;
  final Future<void> Function(WeeklyMenuPlan updated, WeeklyMenuPlan previous)
  publishThenSave;
  final void Function() clearError;
  final void Function(String message) setError;

  /// Reads the week on screen again, quietly, when [weekId] is it or null.
  final void Function(String? weekId) refresh;
  final bool Function(String recipeId) suitsLunchbox;
  final Recipe? Function(String recipeId)? recipeFor;

  /// Everyone in the household, read now; null when it cannot be read.
  final Future<List<String>?> Function() readRosterIds;
}

/// The people one merge of a household week must not bring back (BUT-2729).
/// The roster is read at most once, and only when somebody's name is gone
/// from the server's week. Unread or empty, it removes nobody: a name may
/// then come back, but nobody who lives there disappears.
class RemovedFromWeek {
  RemovedFromWeek(this._readRosterIds);

  final Future<List<String>?> Function() _readRosterIds;
  Future<Set<String>>? _roster;
  final Set<String> gone = {};

  Future<void> look(WeeklyMenuPlan? base, WeeklyMenuPlan theirs) async {
    if (base == null) return;
    final missing = HouseholdWeekRemovedPeople.candidates(
      base: base,
      theirs: theirs,
    )..removeAll(gone);
    if (missing.isEmpty) return;
    final roster = await (_roster ??= _read());
    if (roster.isNotEmpty) gone.addAll(missing.difference(roster));
  }

  Future<Set<String>> _read() async {
    try {
      // The user's edit is unsaved meanwhile, so never wait long.
      final ids = await _readRosterIds().timeout(rosterPatience);
      return {...?ids};
    } catch (e) {
      AppLogger.warning('Merge roster unreadable (${e.runtimeType})');
      return const {};
    }
  }
}

/// [week] as it was before anything was planned in it: what a first save of a
/// week not stored yet was built on.
WeeklyMenuPlan unplannedWeek(WeeklyMenuPlan week) => week.copyWith(
  entries: const [],
  presenceBySlot: const {},
  awayBySlot: const {},
  lunchboxes: const {},
  eaterCounts: const {},
  usualEaters: const {},
  parties: const {},
);

/// The last few revision ids seen, oldest dropped first.
class RecentRevisions {
  static const int _cap = 64;
  final Queue<String> _order = Queue();
  final Set<String> _ids = {};

  void add(String? revId) {
    if (revId == null || !_ids.add(revId)) return;
    _order.add(revId);
    if (_order.length > _cap) _ids.remove(_order.removeFirst());
  }

  bool contains(String? revId) => revId != null && _ids.contains(revId);
}
