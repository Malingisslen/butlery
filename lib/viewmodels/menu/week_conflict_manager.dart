import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/household_put_back.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/week_conflict_types.dart';

export 'package:butlery/viewmodels/menu/week_conflict_types.dart';

/// The week menu's saves meeting saves made elsewhere first.
///
/// A person's own week keeps BUT-2215: the server's week goes on screen and
/// "Behåll min" ([keepMine]) can write mine over it. A household week is
/// merged instead: my edit is laid on top of theirs
/// ([HouseholdWeekMerge.merge]) and saved on it, at most [maxAttempts] times
/// within [retryBudget], then "Veckan kunde inte sparas" (BUT-2132).
///
/// On a household week the listener's copies come here too. One with a new
/// revision replaces the week on screen; while a save of mine is unsent, only
/// the newest is held and taken once the save is answered, so a copy that
/// arrives before my save's refusal cannot put my edit off screen unsaved.
class WeekConflictManager {
  WeekConflictManager({
    required WeeklyMenuPlanService service,
    required WeekConflictHost host,
    HouseholdWeekLiveService? live,
    this.maxAttempts = 3,
    this.retryBudget = const Duration(seconds: 8),
  }) : _service = service,
       _host = host,
       _live = live {
    _lateSub = service.lateConflicts.listen(_onLateConflict);
    _serverSub = live?.serverWeeks.listen(
      _onServerWeek,
      onError: (Object e) =>
          AppLogger.warning('Household week listener ended: ${e.runtimeType}'),
    );
    live?.hold();
  }

  final int maxAttempts;
  final Duration retryBudget;

  final WeeklyMenuPlanService _service;
  final WeekConflictHost _host;
  final HouseholdWeekLiveService? _live;
  late final StreamSubscription<LateWeekConflict> _lateSub;
  StreamSubscription<WeeklyMenuPlan>? _serverSub;

  final StreamController<WeekConflict> _conflicts =
      StreamController<WeekConflict>.broadcast();
  final StreamController<HouseholdMerge> _merges =
      StreamController<HouseholdMerge>.broadcast();
  final StreamController<HouseholdWeekChange> _changes =
      StreamController<HouseholdWeekChange>.broadcast();

  /// My household week saves not yet answered, oldest first, each built on
  /// the one before.
  final List<WeeklyMenuPlan> _unsent = [];

  /// The revision the oldest of [_unsent] was built on, pinned until they
  /// are answered; null when it is not known here.
  WeeklyMenuPlan? _pinnedBase;

  /// The newest copy someone else saved while one of mine was unsent.
  WeeklyMenuPlan? _held;

  /// The listener's copy of the revision on screen, with its author stamps.
  WeeklyMenuPlan? _stamped;

  /// Revisions older than the one on screen, mine included: a copy carrying
  /// one is an echo or a step back, never taken over.
  final RecentRevisions _past = RecentRevisions();

  /// My saves a merge already took in.
  final RecentRevisions _absorbed = RecentRevisions();

  /// Ångra after "Rensa veckan" in [_unsent]: the dishes each laid back.
  final Map<String, List<WeeklyMenuPlanEntry>> _undoneIn = {};

  /// Those of them refused because a save made first touched a cleared meal.
  final RecentRevisions _refusedUndos = RecentRevisions();

  /// What refused Ångra held, not yet taken by [takeRefusedUndo].
  RefusedUndo _refused = _nothing;
  static const RefusedUndo _nothing = (entries: [], parties: null);

  /// Revisions this week menu saved, for telling its own merge from
  /// someone else's save when the listener brings it back.
  final RecentRevisions _savedHere = RecentRevisions();

  Future<bool>? _merging;

  /// The queued saves refused so far, taken into a merge one at a time.
  Future<void> _late = Future.value();

  /// BUT-2215: a save of the visible own week lost to a save made elsewhere
  /// first. Shown as the 30 s conflict snackbar with "Behåll min".
  Stream<WeekConflict> get weekConflicts => _conflicts.stream;

  /// Each merge of a household week save (BUT-2561 del 2c shows them).
  Stream<HouseholdMerge> get householdMerges => _merges.stream;

  /// Each household week save that replaced the one on screen.
  Stream<HouseholdWeekChange> get householdChanges => _changes.stream;

  /// The week menu shows the week of [weekStart].
  void showWeek(DateTime weekStart) {
    _refused = _nothing;
    _live?.wake();
    _live?.show(weekStart);
  }

  /// The week menu shows the person's own week in place of the household's
  /// ("Min resa"): the household week's listener rests.
  void showOwnWeek() {
    _refused = _nothing;
    _live?.rest();
  }

  /// Saves [plan], the revision on screen, as [WeeklyMenuPlanService
  /// .saveRevision] does. A refusal as a conflict is thrown for the caller
  /// to hand to [onConflict]. [undoing] names the dishes an Ångra after
  /// "Rensa veckan" lays back: on a household week a save made first that
  /// put something at one of their meals refuses that Ångra rather than
  /// being merged under it.
  Future<void> save(
    WeeklyMenuPlan plan, {
    WeeklyMenuPlan? previous,
    List<WeeklyMenuPlanEntry>? undoing,
  }) async {
    if (plan.householdId == null || _live == null) {
      return _service.saveRevision(plan, previous: previous);
    }
    if (_unsent.isEmpty || _unsent.first.id != plan.id) {
      _unsent.clear();
      _undoneIn.clear();
      _pinnedBase = _baseOf(plan);
    }
    _unsent.add(plan);
    _savedHere.add(plan.revId);
    if (undoing != null && plan.revId != null) {
      _undoneIn[plan.revId!] = undoing;
    }
    try {
      await _service.saveRevision(plan, previous: previous);
    } on WeekPlanConflictException {
      rethrow;
    } catch (_) {
      _settled(plan, landed: false);
      rethrow;
    }
    _settled(plan, landed: true);
  }

  /// [sent] was refused because another save landed first. On a household
  /// week the two are merged and saved; true when that save stands, or when
  /// [sent] was already taken into one, unless [sent] was an Ångra that
  /// save refused. Otherwise the server's week goes on screen while [sent]
  /// is still shown, and it is reported on [weekConflicts].
  Future<bool> onConflict(
    WeeklyMenuPlan sent,
    WeekPlanConflictException e,
  ) async {
    if (sent.householdId == null || _live == null) {
      _adopt(sent, e.remote);
      return false;
    }
    // Read before the unsent edits are taken in, so one made meanwhile goes
    // along and the listener's copy keeps waiting.
    await _late;
    final removed = RemovedFromWeek(_host.readRosterIds);
    await removed.look(_pinnedBase, e.remote);
    if (!_unsent.any((p) => p.revId == sent.revId)) {
      // The merge that took [sent] in decides whether its Ångra stands.
      await _merging;
      return _absorbed.contains(sent.revId) &&
          !_refusedUndos.contains(sent.revId);
    }
    final mine = _unsent.last;
    final base = _pinnedBase;
    final undoing = _absorbAll();
    final stands = await (_merging = _mergeAndSave(
      base: base,
      mine: mine,
      theirs: e.remote,
      removed: removed,
      undoing: undoing,
    ));
    return stands && !_refusedUndos.contains(sent.revId);
  }

  /// BUT-2215: "Behåll min". Writes [conflict]'s week over the server's
  /// week, keeping the server's `createdAt` (the rules refuse a changed one)
  /// and naming as its base the week it builds on: the one on
  /// screen when the user is still on it, else the server's.
  ///
  /// Returns false when this save lost to yet another save while the week is
  /// on screen; that one is on [weekConflicts] already. Throws otherwise when
  /// the save fails.
  Future<bool> keepMine(WeekConflict conflict) async {
    if (_host.isDisposed()) return false;
    final shown = _host.shown();
    final onScreen = shown != null && shown.id == conflict.remote.id;
    final base = onScreen ? shown : conflict.remote;
    final mine = base.withContentOf(conflict.local);
    if (!onScreen) {
      // Nothing on screen to update or to report a new conflict on, so any
      // failure here, a conflict included, is the snackbar's to report.
      await _service.saveRevision(mine.nextRevision(), previous: base);
      return true;
    }
    _host.clearError();
    try {
      await _host.publishThenSave(mine, base);
      return true;
    } on WeekPlanConflictException {
      return false;
    }
  }

  /// Notes [entries] and [parties] as an Ångra that could not be done.
  void refuseUndo(List<WeeklyMenuPlanEntry> entries, WeekParties? parties) =>
      _refused = _refused.and(entries, parties);

  /// The Ångra refused since the last call, then forgotten.
  RefusedUndo takeRefusedUndo() {
    final taken = _refused;
    _refused = _nothing;
    return taken;
  }

  void dispose() {
    _live?.release();
    unawaited(_lateSub.cancel());
    unawaited(_serverSub?.cancel());
    unawaited(_conflicts.close());
    unawaited(_merges.close());
    unawaited(_changes.close());
  }

  /// BUT-2215: the server's week replaces [sent] on screen, and the user is
  /// told, only while [sent] is still what the calendar shows. Otherwise the
  /// user has left the week or a later edit superseded this one, and that
  /// later save reports for itself, so only the last refused save of a run
  /// says anything.
  void _adopt(WeeklyMenuPlan sent, WeeklyMenuPlan remote) {
    if (_host.isDisposed() || !identical(_host.shown(), sent)) return;
    _host.show(remote);
    _conflicts.add(WeekConflict(local: sent, remote: remote));
  }

  /// BUT-2289: a save another caller left queued was refused as a conflict.
  /// On a person's own week "Behåll min" can still write it over the
  /// server's week. On a household week it is merged with the server's: on
  /// top of the week on screen when that was built on it (a rebase), else on
  /// its own.
  void _onLateConflict(LateWeekConflict c) {
    if (_host.isDisposed()) return;
    if (c.sent.householdId == null || _live == null) {
      _conflicts.add(WeekConflict(local: c.sent, remote: c.remote));
      _host.refresh(c.remote.id);
      return;
    }
    _late = _late.then((_) => _mergeLate(c));
  }

  Future<void> _mergeLate(LateWeekConflict c) async {
    final base = _baseOf(c.sent);
    final removed = RemovedFromWeek(_host.readRosterIds);
    await removed.look(base, c.remote);
    final shown = _host.shown();
    final builtOnSent =
        shown != null &&
        shown.id == c.sent.id &&
        (shown.revId == c.sent.revId ||
            (_unsent.isNotEmpty && _unsent.first.baseRevId == c.sent.revId));
    final undoing = builtOnSent ? _absorbAll() : null;
    _merging = _mergeAndSave(
      base: base,
      mine: builtOnSent ? shown : c.sent,
      theirs: c.remote,
      removed: removed,
      undoing: undoing,
    );
  }

  Future<bool> _mergeAndSave({
    required WeeklyMenuPlan? base,
    required WeeklyMenuPlan mine,
    required WeeklyMenuPlan theirs,
    required RemovedFromWeek removed,
    UndoInMerge? undoing,
  }) => _live!.traceMerge(() async {
    final started = clock.now();
    var b = base, m = mine, t = theirs, undo = undoing, refused = false;
    for (var attempt = 1; ; attempt++) {
      final onScreen = !_host.isDisposed() && identical(_host.shown(), m);
      final shownMine = m;
      if (undo != null &&
          HouseholdPutBack.restoreOnTop(t, undo.entries) == null) {
        // Their save put something at a cleared meal: the Ångra goes, and
        // is never merged over what they put there.
        undo.by.forEach(_refusedUndos.add);
        final left = HouseholdPutBack.takenOff(
          m,
          undo.entries,
          standing: [?b, t],
        );
        refuseUndo(undo.entries, m.partiesWhere((d) => !left.isPartyOn(d)));
        m = left;
        undo = null;
        refused = true;
      }
      final result = HouseholdWeekMerge.merge(
        base: b,
        mine: m,
        theirs: t,
        suitsLunchbox: _host.suitsLunchbox,
        recipeFor: _host.recipeFor,
        gone: removed.gone,
      );
      if (HouseholdWeekMerge.sameContent(result.plan, t)) {
        // Nothing of mine is left to write: theirs is the week.
        if (onScreen) _takeOver(shownMine, t, quietly: !refused);
        if (!refused) _report(result, before: m, after: t);
        return result.outcome != HouseholdMergeOutcome.lost;
      }
      final merged = result.plan.nextRevision();
      if (onScreen) _host.show(merged);
      try {
        await save(merged, previous: t, undoing: undo?.entries);
        _report(result, before: m, after: merged);
        return true;
      } on WeekPlanConflictException catch (again) {
        await removed.look(t, again.remote);
        // An edit made on top of [merged] meanwhile goes along: its own
        // refusal finds it taken in here.
        final tip = _unsent.isEmpty ? merged : _unsent.last;
        final more = _absorbAll();
        if (more != null) {
          undo = (
            entries: [...?undo?.entries, ...more.entries],
            by: [...?undo?.by, ...more.by],
          );
        }
        final spent = clock.now().difference(started) >= retryBudget;
        if (attempt >= maxAttempts || spent) {
          return _giveUp(tip, again.remote, 'budget');
        }
        b = t;
        m = tip;
        t = again.remote;
      } catch (e) {
        return _giveUp(merged, t, e.runtimeType.toString());
      }
    }
  });

  bool _giveUp(WeeklyMenuPlan shown, WeeklyMenuPlan server, String why) {
    AppLogger.warning('Household week merge not saved: $why');
    _unsent.clear();
    _undoneIn.clear();
    _pinnedBase = null;
    if (!_host.isDisposed()) {
      if (identical(_host.shown(), shown)) _takeOver(shown, server);
      _host.setError(AppLocale.current.weeklyMenuSaveFailed);
    }
    return false;
  }

  void _report(
    WeekMergeResult result, {
    required WeeklyMenuPlan before,
    required WeeklyMenuPlan after,
  }) {
    _live?.logMerged(result.outcome);
    if (_merges.isClosed) return;
    _merges.add(
      HouseholdMerge(
        outcome: result.outcome,
        before: before,
        after: after,
        overridden: result.overridden,
        lost: result.lost,
      ),
    );
  }

  void _onServerWeek(WeeklyMenuPlan remote) {
    if (_host.isDisposed()) return;
    final shown = _host.shown();
    if (shown == null || remote.id != shown.id) return;
    if (remote.revId == shown.revId) {
      _stamped = remote;
      if (_unsent.isEmpty) _takeStamps();
      return;
    }
    if (_past.contains(remote.revId)) return;
    if (_unsent.isNotEmpty && _unsent.first.id == remote.id) {
      _held = remote;
      return;
    }
    _takeOver(shown, remote);
  }

  /// My own save is shown without the stamps the repository wrote at it.
  void _takeStamps() {
    final stored = _stamped, shown = _host.shown();
    _stamped = null;
    if (stored == null ||
        shown == null ||
        stored.revId != shown.revId ||
        !HouseholdWeekMerge.sameContent(shown, stored)) {
      return;
    }
    _host.show(stored);
  }

  /// [remote] replaces [shown]. With the same content only its revision
  /// and stamps are taken, without a word, or the next save would be
  /// refused as built on a stale copy.
  void _takeOver(
    WeeklyMenuPlan shown,
    WeeklyMenuPlan remote, {
    bool quietly = false,
  }) {
    _past.add(shown.revId);
    _host.show(remote);
    if (quietly || HouseholdWeekMerge.sameContent(shown, remote)) return;
    if (!_changes.isClosed) {
      _changes.add(
        HouseholdWeekChange(
          before: shown,
          after: remote,
          savedHere: _savedHere.contains(remote.revId),
        ),
      );
    }
  }

  void _settled(WeeklyMenuPlan plan, {required bool landed}) {
    final at = _unsent.indexWhere((p) => p.revId == plan.revId);
    if (at == -1) return;
    if (landed) {
      for (final p in _unsent.take(at + 1)) {
        _past.add(p.baseRevId);
        _undoneIn.remove(p.revId);
      }
      _unsent.removeRange(0, at + 1);
      _pinnedBase = _unsent.isEmpty ? null : plan;
    } else {
      _undoneIn.remove(_unsent.removeAt(at).revId);
      if (_unsent.isEmpty) _pinnedBase = null;
    }
    if (_unsent.isNotEmpty) return;
    _takeStamps();
    final held = _held;
    _held = null;
    if (held != null) _onServerWeek(held);
  }

  /// Takes every unsent save into the merge about to run, returning the
  /// Ångra among them, if any.
  UndoInMerge? _absorbAll() {
    final entries = <WeeklyMenuPlanEntry>[];
    final by = <String>[];
    for (final p in _unsent) {
      _absorbed.add(p.revId);
      final laidBack = _undoneIn.remove(p.revId);
      if (laidBack != null) {
        entries.addAll(laidBack);
        by.add(p.revId!);
      }
    }
    _unsent.clear();
    _pinnedBase = null;
    return by.isEmpty ? null : (entries: entries, by: by);
  }

  /// The revision [plan] was built on: an empty week when it names none
  /// (the week was not stored yet), else the copy kept for a merge.
  WeeklyMenuPlan? _baseOf(WeeklyMenuPlan plan) {
    final baseRevId = plan.baseRevId;
    if (baseRevId == null) return unplannedWeek(plan);
    return _live?.knownRevision(plan.id, baseRevId);
  }
}
