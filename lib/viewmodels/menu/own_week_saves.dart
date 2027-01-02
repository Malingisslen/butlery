import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/menu/household_week_removed_people.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/week_conflict_types.dart';

/// The week menu's saves of a person's own week meeting a week stored
/// meanwhile, for `WeekConflictManager`.
class OwnWeekSaves {
  OwnWeekSaves({
    required WeeklyMenuPlanService service,
    required WeekConflictHost host,
    required void Function(WeekConflict conflict) report,
  }) : _service = service,
       _host = host,
       _report = report;

  static const int maxAttempts = 3;

  final WeeklyMenuPlanService _service;
  final WeekConflictHost _host;
  final void Function(WeekConflict conflict) _report;
  final OwnWeekBases _bases = OwnWeekBases();

  Future<void> save(WeeklyMenuPlan plan, WeeklyMenuPlan? previous) async {
    _bases.sending(plan, previous);
    try {
      await _service.saveRevision(plan, previous: previous);
    } on WeekPlanConflictException {
      rethrow;
    } catch (_) {
      _bases.forget(plan);
      rethrow;
    }
    _bases.landed(plan);
  }

  /// [sent] laid on [remote] ([OwnWeekBases.onTopOf]), null when it is not
  /// on screen any more: a later edit then reports for itself.
  WeeklyMenuPlan? onServersWrite(WeeklyMenuPlan sent, WeeklyMenuPlan remote) {
    if (_host.isDisposed() || !identical(_host.shown(), sent)) return null;
    return _bases.onTopOf(
      remote,
      sent,
      suitsLunchbox: _host.suitsLunchbox,
      recipeFor: _host.recipeFor,
    );
  }

  /// [sent] was refused because [remote] is stored. When only the server wrote
  /// [remote], [sent]'s edit is saved on top without a word; true when that
  /// save stands. Otherwise the stored week is shown and reported, also when
  /// [maxAttempts] saves on top were refused, or one was though nothing had
  /// been stored since: trying again would then go on for ever.
  ///
  /// With [onElsewhere] it gets the report, also when another week is on
  /// screen; that one then stays there.
  Future<bool> onConflict(
    WeeklyMenuPlan sent,
    WeeklyMenuPlan remote, {
    void Function(WeekConflict conflict)? onElsewhere,
    int attempt = 1,
  }) async {
    final onTop = attempt > maxAttempts ? null : onServersWrite(sent, remote);
    _bases.forget(sent);
    if (onTop == null) {
      _adopt(sent, remote, onElsewhere);
      return false;
    }
    if (HouseholdWeekMerge.sameContent(onTop, remote)) {
      _host.show(remote);
      return true;
    }
    final merged = onTop.nextRevision();
    _host.show(merged);
    try {
      await save(merged, remote);
      return true;
    } on WeekPlanConflictException catch (again) {
      final sameWeek = again.remote.revId == remote.revId;
      return onConflict(
        merged,
        again.remote,
        onElsewhere: onElsewhere,
        attempt: sameWeek ? maxAttempts + 1 : attempt + 1,
      );
    } catch (e) {
      AppLogger.warning('Own week merge not saved: ${e.runtimeType}');
      if (!_host.isDisposed()) {
        if (identical(_host.shown(), merged)) _host.show(remote);
        _host.setError(AppLocale.current.weeklyMenuSaveFailed);
      }
      return false;
    }
  }

  /// BUT-2215: "Behåll min". Writes [conflict]'s week over the server's
  /// week without the people the server took out of it who no longer live in
  /// the household (BUT-2738). It keeps the server's `createdAt` (the rules
  /// refuse a changed one) and names as its base the week it builds on: the
  /// one on screen when the user is still on it, else the server's.
  ///
  /// Returns false when this save lost to yet another save while the week is
  /// on screen; that one is reported already. Throws otherwise when the save
  /// fails.
  Future<bool> keepMine(WeekConflict conflict) async {
    if (_host.isDisposed()) return false;
    final removed = RemovedFromWeek(_host.readRosterIds);
    await removed.look(conflict.local, conflict.remote);
    // Closed while the roster was read: the choice is made, so save it.
    final shown = _host.isDisposed() ? null : _host.shown();
    final onScreen = shown != null && shown.id == conflict.remote.id;
    final base = onScreen ? shown : conflict.remote;
    final mine = base.withContentOf(
      HouseholdWeekRemovedPeople.without(conflict.local, removed.gone),
    );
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

  /// BUT-2215: the server's week replaces [sent] on screen, and the user is
  /// told, only while [sent] is still what the calendar shows. Otherwise the
  /// user has left the week or a later edit superseded this one, and that
  /// later save reports for itself, so only the last refused save of a run
  /// says anything.
  ///
  /// A save with [onElsewhere] was left for another week on purpose, so there
  /// only a later edit of its own week silences it.
  void _adopt(
    WeeklyMenuPlan sent,
    WeeklyMenuPlan remote,
    void Function(WeekConflict conflict)? onElsewhere,
  ) {
    if (_host.isDisposed()) return;
    final shown = _host.shown();
    final isShown = identical(shown, sent);
    // The same week read again is a copy of either revision.
    final edited =
        shown?.id == sent.id &&
        shown?.revId != sent.revId &&
        shown?.revId != remote.revId;
    if (!isShown && (onElsewhere == null || edited)) return;
    if (isShown) _host.show(remote);
    (onElsewhere ?? _report)(WeekConflict(local: sent, remote: remote));
  }
}

/// What each unsent save of a person's own week was built on, so an edit can
/// go on top of a write the server made alone, as when it takes somebody who
/// left out of the week (BUT-2738). In memory only.
class OwnWeekBases {
  final Map<String, WeeklyMenuPlan> _byRevision = {};

  /// [plan] is on its way, built on [previous] or on an unsent save.
  void sending(WeeklyMenuPlan plan, WeeklyMenuPlan? previous) {
    final revId = plan.revId, builtOn = plan.baseRevId;
    if (revId == null || builtOn == null) return;
    final base =
        _byRevision[builtOn] ??
        (previous?.id == plan.id && previous?.revId == builtOn
            ? previous
            : null);
    if (base != null) _byRevision[revId] = base;
  }

  /// [plan] is stored, so the saves made on top of it build on it now.
  void landed(WeeklyMenuPlan plan) {
    forget(plan);
    _byRevision.updateAll((_, base) => base.id == plan.id ? plan : base);
  }

  void forget(WeeklyMenuPlan plan) => _byRevision.remove(plan.revId);

  /// [sent]'s edit laid on [remote], as [remote]'s revision, when only the
  /// server's clean-ups wrote [remote] since the week [sent] was built on:
  /// they leave `updatedAt`. Null when it moved, or the base is not known here.
  WeeklyMenuPlan? onTopOf(
    WeeklyMenuPlan remote,
    WeeklyMenuPlan sent, {
    required bool Function(String recipeId) suitsLunchbox,
    Recipe? Function(String recipeId)? recipeFor,
  }) {
    final base = _byRevision[sent.revId];
    if (base == null ||
        base.id != remote.id ||
        base.updatedAt.millisecondsSinceEpoch !=
            remote.updatedAt.millisecondsSinceEpoch) {
      return null;
    }
    // No roster is asked: nobody unticked them, so the server removed them.
    return HouseholdWeekMerge.merge(
      base: base,
      mine: sent,
      theirs: remote,
      suitsLunchbox: suitsLunchbox,
      recipeFor: recipeFor,
      gone: HouseholdWeekRemovedPeople.candidates(base: base, theirs: remote),
    ).plan;
  }
}
