/// Owns the today-anchored auto-distribution algorithm that converts
/// `MenuGenerator.generateMenuFromPrompt` output (a `Map<mealType, List<Recipe>>`)
/// into a `WeeklyMenuPlan` with one recipe per (day, slot) for lunch/middag
/// and stacked entries for the multi-recipe `övrigt` slot.
library;

import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/services/menu/leftover_dinner_follow.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';
import 'package:butlery/services/menu/leftover_evening_copy.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/next_week_mark_store.dart';
import 'package:butlery/repositories/interfaces/fresh_week_reader.dart';
import 'package:butlery/repositories/interfaces/own_week_reader.dart';
import 'package:butlery/repositories/interfaces/week_plan_watcher.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/day_pin_placement.dart';
import 'package:butlery/services/menu/last_party.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/next_week_takes.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/services/menu/recurring_rule_pins.dart';
import 'package:butlery/services/menu/own_week_choices.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// Result of [WeeklyMenuPlanService.distributeFromGeneratedMenu]: the new
/// plan plus any recipes that didn't fit (rendered in the overflow tray).
class WeeklyMenuDistributionResult {
  final WeeklyMenuPlan plan;
  final List<Recipe> overflow;

  /// P5-U23: the meal type each overflowed recipe was generated for, keyed by
  /// recipe id. The tray needs it to distribute the rest into next week.
  final Map<String, String> overflowMealTypes;

  /// P5-U23: why the rest did not fit. Null
  /// when nothing overflowed, or when the caller built the result by hand.
  final WeeklyMenuOverflowReason? overflowReason;

  const WeeklyMenuDistributionResult({
    required this.plan,
    required this.overflow,
    this.overflowMealTypes = const {},
    this.overflowReason,
  });
}

/// P5-U23: why recipes did not fit (the tray "säger
/// *varför* resten inte fick plats").
///
/// A recipe overflows only when its kind of place has no free place left in
/// [weekStart] from the anchor on: lunch and middag take one each, övrigt one
/// per day (distributeFromGeneratedMenu). When [weekStart] is the current
/// week the anchor is today, so days that have passed were never offered;
/// [pastDaysSkipped] says so, because that is part of the reason.
@immutable
class WeeklyMenuOverflowReason {
  const WeeklyMenuOverflowReason({
    required this.weekStart,
    this.pastDaysSkipped = false,
    this.nextWeekOffered = true,
    this.allergenBlocked = false,
  });

  /// Monday of the week that had no room.
  final DateTime weekStart;

  /// Days before today were skipped (only in the current week).
  final bool pastDaysSkipped;

  /// Whether the tray may offer the following week.
  final bool nextWeekOffered;

  /// BUT-2362: at least one dish stayed out because someone eating at every
  /// meal left for it cannot eat it, not for want of a free place.
  final bool allergenBlocked;

  /// Monday of the week the tray offers next.
  DateTime get nextWeekStart => weekStart.add(const Duration(days: 7));

  WeeklyMenuOverflowReason copyWith({bool? nextWeekOffered}) =>
      WeeklyMenuOverflowReason(
        weekStart: weekStart,
        pastDaysSkipped: pastDaysSkipped,
        nextWeekOffered: nextWeekOffered ?? this.nextWeekOffered,
        allergenBlocked: allergenBlocked,
      );

  Map<String, Object?> toJson() => {
    'weekStart': weekStart.toIso8601String(),
    'pastDaysSkipped': pastDaysSkipped,
    'nextWeekOffered': nextWeekOffered,
    'allergenBlocked': allergenBlocked,
  };

  static WeeklyMenuOverflowReason? fromJson(Object? json) {
    if (json is! Map) return null;
    final week = DateTime.tryParse('${json['weekStart']}');
    if (week == null) return null;
    return WeeklyMenuOverflowReason(
      weekStart: IsoWeekUtils.weekStartOf(week),
      pastDaysSkipped: json['pastDaysSkipped'] == true,
      nextWeekOffered: json['nextWeekOffered'] != false,
      allergenBlocked: json['allergenBlocked'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WeeklyMenuOverflowReason &&
      other.weekStart == weekStart &&
      other.pastDaysSkipped == pastDaysSkipped &&
      other.nextWeekOffered == nextWeekOffered &&
      other.allergenBlocked == allergenBlocked;

  @override
  int get hashCode => Object.hash(
    weekStart,
    pastDaysSkipped,
    nextWeekOffered,
    allergenBlocked,
  );
}

/// P5-U24: what the overflow tray keeps on the device between sessions.
///
/// Recipes are kept by id and resolved again on restore, so a recipe deleted
/// in the meantime does not come back.
@immutable
class WeeklyMenuOverflowTraySnapshot {
  const WeeklyMenuOverflowTraySnapshot({
    required this.recipeIds,
    required this.mealTypes,
    required this.total,
    required this.savedAt,
    this.reason,
  });

  /// The tray's recipes, in tray order.
  final List<String> recipeIds;

  /// Meal type per recipe id (see [WeeklyMenuDistributionResult]).
  final Map<String, String> mealTypes;

  /// How many recipes the distribution was given (placed plus overflow).
  final int total;

  /// Last change. The tray lives 30 days from here.
  final DateTime savedAt;

  final WeeklyMenuOverflowReason? reason;

  Map<String, Object?> toJson() => {
    'recipeIds': recipeIds,
    'mealTypes': mealTypes,
    'total': total,
    'savedAt': savedAt.toIso8601String(),
    'reason': reason?.toJson(),
  };

  static WeeklyMenuOverflowTraySnapshot? fromJson(Object? json) {
    if (json is! Map) return null;
    final ids = json['recipeIds'];
    final savedAt = DateTime.tryParse('${json['savedAt']}');
    if (ids is! List || savedAt == null) return null;
    final types = json['mealTypes'];
    final total = json['total'];
    return WeeklyMenuOverflowTraySnapshot(
      recipeIds: [for (final id in ids) '$id'],
      mealTypes: types is Map
          ? {for (final e in types.entries) '${e.key}': '${e.value}'}
          : const {},
      total: total is int ? total : ids.length,
      savedAt: savedAt,
      reason: WeeklyMenuOverflowReason.fromJson(json['reason']),
    );
  }
}

/// P5-U24: keeps the overflow tray on this device, per person, 30 days.
///
/// Logout: [clearAll] is the hook. Decision 2026-09-23 (PQ-12 = A) keeps
/// device drafts through an AUTOMATIC logout and deletes them
/// only when the user logs out herself, so the call belongs in the manual
/// sign-out path only (`AuthService.signOut`).
///
/// Best-effort like `AutoSaveManager`: a storage error is logged and never
/// breaks placing a recipe.
class WeeklyMenuOverflowTrayStore {
  WeeklyMenuOverflowTrayStore({
    Future<SharedPreferences> Function()? prefsProvider,
  }) : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefsProvider;

  /// Every key this store writes starts with this.
  static const String keyPrefix = 'weekly_menu_overflow_tray_v1:';

  /// How long an untouched tray is kept.
  static const Duration lifetime = Duration(days: 30);

  static String keyFor(String userId) => '$keyPrefix$userId';

  /// The kept tray for [userId], or null when there is none, when it is
  /// older than [lifetime] (it is then deleted), or when it cannot be read.
  Future<WeeklyMenuOverflowTraySnapshot?> load(String userId) async {
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(keyFor(userId));
      if (raw == null || raw.isEmpty) return null;
      final snapshot = WeeklyMenuOverflowTraySnapshot.fromJson(
        jsonDecode(raw),
      );
      if (snapshot == null ||
          snapshot.recipeIds.isEmpty ||
          clock.now().difference(snapshot.savedAt) > lifetime) {
        await prefs.remove(keyFor(userId));
        return null;
      }
      return snapshot;
    } catch (e) {
      AppLogger.warning('WeeklyMenuOverflowTrayStore: load failed ($e)');
      return null;
    }
  }

  /// Keeps [snapshot] for [userId]; an empty or null snapshot deletes it.
  Future<void> save(
    String userId,
    WeeklyMenuOverflowTraySnapshot? snapshot,
  ) async {
    try {
      final prefs = await _prefsProvider();
      if (snapshot == null || snapshot.recipeIds.isEmpty) {
        await prefs.remove(keyFor(userId));
        return;
      }
      await prefs.setString(keyFor(userId), jsonEncode(snapshot.toJson()));
    } catch (e) {
      AppLogger.warning('WeeklyMenuOverflowTrayStore: save failed ($e)');
    }
  }

  /// The manual-logout hook: deletes the kept tray of [userId], the person
  /// logging out. Another account's tray on the same device stays, since an
  /// automatic logout is meant to keep it (PQ-12 = A). Without a [userId]
  /// every kept tray on the device goes.
  static Future<void> clearAll({
    String? userId,
    Future<SharedPreferences> Function()? prefsProvider,
  }) async {
    try {
      final prefs = await (prefsProvider ?? SharedPreferences.getInstance)();
      if (userId != null) {
        await prefs.remove(keyFor(userId));
        return;
      }
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(keyPrefix)) await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('WeeklyMenuOverflowTrayStore: clearAll failed ($e)');
    }
  }
}

/// Outcome of a weekly-plan read (BUT-1928).
///
/// [plan] is always usable — the saved week, or an empty plan when the week has
/// none. [readFailed] is the part a bare [WeeklyMenuPlan] cannot carry: an empty
/// plan means "nothing saved yet" AND "the fetch never answered".
/// Display may ignore the flag; anything that WRITES must not.
///
/// Measured 2026-08-27: saving on top of the second one does NOT overwrite a
/// STORED week. An empty plan carries a fresh `createdAt` and the update limb
/// refuses a changed one — pinned by W2 in
/// `functions/src/__tests__/weekly-menu-plans-rules.test.ts`. The create limb
/// carries no such conjunct, so on a week with no document the same save is a
/// create and lands.
class WeeklyMenuPlanRead {
  final WeeklyMenuPlan plan;
  final bool readFailed;

  const WeeklyMenuPlanRead({required this.plan, required this.readFailed});
}

/// The refusal message shown when [WeeklyMenuPlanRead.readFailed] said the week
/// could not be read (BUT-1939).
///
/// One string rather than one per surface: the refusal is the same event everywhere,
/// and two spellings of it drift. It names the retry because the failure is a read
/// that did not answer, which the next attempt may well survive — unlike the
/// generic fallback, which tells the user nothing they can act on.
///
/// BUT-1984: the text lives in the ARB files now, not in this file. `AppLocale`
/// rather than `context.l10n` because three of the five call sites are a
/// viewmodel or a service with no `BuildContext` — the same accessor
/// `BaseService` already uses for its own user-facing errors. It stays a single
/// symbol so the one-string decision above survives the move.
String get weeklyPlanReadFailedMessage =>
    AppLocale.current.weeklyPlanReadFailed;

/// BUT-2289: a queued week save the server refused as a conflict: [sent] is
/// the week this device saved, [remote] the week the server kept.
typedef LateWeekConflict = ({WeeklyMenuPlan sent, WeeklyMenuPlan remote});

/// A household week the server has taken, and the dishes that save put in it
/// ([WeekSaveTake.added]).
typedef SavedHouseholdWeek = ({
  WeeklyMenuPlan week,
  List<WeeklyMenuPlanEntry> added,
});

/// One [WeeklyMenuPlanService.saveRevision]: [to] stands where [from] did.
/// [takenBack] when the save was refused and [to] is the week before it.
typedef WeekRevision = ({
  WeeklyMenuPlan from,
  WeeklyMenuPlan to,
  bool takenBack,
});

class WeeklyMenuPlanService extends BaseService {
  final WeeklyMenuPlanRepository _repository;
  final OwnProfileReader _userService;

  /// BUT-2541: a week that takes a dish marked "Ta med nästa vecka" takes its
  /// mark off in the same write.
  final NextWeekTakes _nextWeek;

  /// BUT-2483 D3: a recipe already in memory, for the choices on a copied
  /// week's dishes. Without it they get none.
  final Recipe? Function(String recipeId)? _recipeById;

  WeeklyMenuPlanService({
    required WeeklyMenuPlanRepository repository,
    required OwnProfileReader userService,
    Recipe? Function(String recipeId)? recipeById,
    NextWeekMarks? nextWeekMarks,
  }) : _repository = repository,
       _userService = userService,
       _nextWeek = NextWeekTakes(marks: nextWeekMarks),
       _recipeById = recipeById;

  /// BUT-2483 D3: [next] with choices on the dishes it adds to [previous]
  /// ([OwnWeekChoices]).
  WeeklyMenuPlan _withChoices(
    WeeklyMenuPlan next,
    WeeklyMenuPlan? previous, [
    List<Recipe> recipes = const [],
  ]) => OwnWeekChoices.apply(
    next,
    previous: previous,
    profile: _userService.currentUserProfile,
    recipes: recipes,
    recipeById: _recipeById,
  );

  @override
  String get serviceName => 'WeeklyMenuPlanService';

  String? get _currentUserId => _userService.currentUserProfile?.uid;

  final StreamController<String?> _weekWrites =
      StreamController<String?>.broadcast();

  /// BUT-2215: the id of a week this service saved for a caller that does not
  /// hold the week itself (another screen, the poll winner, the recipe-delete
  /// scrub), or null when the write may have touched any week. The week menu
  /// re-reads the week it shows, so its next edit builds on that save instead
  /// of being refused as one from another device. Not emitted for
  /// [saveRevision] or [saveRevisionQueued].
  Stream<String?> get weekWrites => _weekWrites.stream;

  final _savedWeeks =
      StreamController<({DateTime week, bool ownWeek})>.broadcast();

  /// Kärnflöde 8B: the start of every week [saveRevision] or
  /// [saveRevisionQueued] saved, once the save is on the device, so the
  /// week's shopping list can follow it. Emitted for the week menu's own
  /// edits as well, unlike [weekWrites].
  Stream<DateTime> get savedWeeks => _savedWeeks.stream.map((e) => e.week);

  /// Keep the destination of the actual save, even when the user has left
  /// "Min resa" by the time the shopping list catches up.
  Stream<DateTime> savesForList({required bool ownWeek}) => _savedWeeks.stream
      .where((event) => event.ownWeek == ownWeek)
      .map((event) => event.week);

  /// One event for each of [weekWrites] and [savedWeeks]: a week may have
  /// changed, whoever saved it.
  Stream<void> get savedOrWritten => Stream<void>.multi((events) {
    final subscriptions = [
      weekWrites.listen((_) => events.add(null)),
      savedWeeks.listen((_) => events.add(null)),
    ];
    events.onCancel = () async {
      for (final s in subscriptions) {
        await s.cancel();
      }
    };
  });

  final StreamController<WeekRevision> _revisions =
      StreamController<WeekRevision>.broadcast();

  /// The weeks [saveRevision] is saving, told before the server answers, so
  /// another screen showing the same week follows without reading it again.
  Stream<WeekRevision> get revisions => _revisions.stream;

  void _tellRevision(
    WeeklyMenuPlan from,
    WeeklyMenuPlan to, {
    bool takenBack = false,
  }) {
    if (_revisions.isClosed) return;
    _revisions.add((from: from, to: to, takenBack: takenBack));
  }

  final StreamController<SavedHouseholdWeek> _savedHouseholdWeeks =
      StreamController<SavedHouseholdWeek>.broadcast();

  /// Hushållet del 6b: every household week [saveRevision] saved, once the
  /// server has taken it. Not [saveRevisionQueued], which may return before.
  Stream<SavedHouseholdWeek> get savedHouseholdWeeks =>
      _savedHouseholdWeeks.stream;

  final StreamController<DateTime> _plannedWeeks =
      StreamController<DateTime>.broadcast();

  /// The start of every week saved with at least one dish in it, so the
  /// planning reminder for that week can be dropped. An emptied week is not
  /// announced: it still needs planning.
  Stream<DateTime> get plannedWeeks => _plannedWeeks.stream;

  void _announceSaved(WeeklyMenuPlan plan) {
    if (!_savedWeeks.isClosed) {
      _savedWeeks.add((
        week: plan.weekStartDate,
        ownWeek: plan.householdId == null,
      ));
    }
    if (plan.entries.isNotEmpty && !_plannedWeeks.isClosed) {
      _plannedWeeks.add(plan.weekStartDate);
    }
  }

  final StreamController<LateWeekConflict> _lateConflicts =
      StreamController<LateWeekConflict>.broadcast();

  /// BUT-2289: a queued save ([save], [saveRevisionQueued]) that the server
  /// refused as a conflict after its caller had been answered.
  Stream<LateWeekConflict> get lateConflicts => _lateConflicts.stream;

  @override
  Future<void> onDispose() async {
    await _weekWrites.close();
    await _savedWeeks.close();
    await _revisions.close();
    await _savedHouseholdWeeks.close();
    await _plannedWeeks.close();
    await _lateConflicts.close();
  }

  /// P5-U24: whose overflow tray this device keeps (null when signed out).
  String? get overflowTrayOwnerId => _currentUserId;

  /// Loads the saved plan for the ISO week containing [date], or returns
  /// an empty plan if none exists.
  ///
  /// A failed read is reported as an empty plan here, which is fine for display
  /// and unsafe for a caller about to save.
  Future<WeeklyMenuPlan> getWeek(DateTime date) async {
    return (await readWeek(date)).plan;
  }

  /// [getWeek] plus the one bit it cannot return: whether the fetch actually
  /// answered (BUT-1928).
  ///
  /// `readFailed` is true when the wrapped read did not answer — a throwing
  /// repository or a failed auth pre-flight — because either leaves the caller
  /// holding an empty plan that does not describe what is saved. A repository
  /// that maps an unreachable week to null rather than throwing is NOT covered:
  /// that route reports `readFailed: false` and is indistinguishable here from
  /// a week with nothing saved.
  Future<WeeklyMenuPlanRead> readWeek(DateTime date) => _read(date);

  /// [readWeek] of the signed-in person's own week, whatever week they plan
  /// in otherwise: "Min resa" (hushållet del 5b). A repository that does not
  /// route between weeks holds only the person's own, so it is read as is.
  Future<WeeklyMenuPlanRead> readOwnWeek(DateTime date) =>
      _read(date, own: true);

  /// [readWeek] for a caller that must not take this phone's copy for the week
  /// as it is (BUT-2761): asks the server first, and `readFailed` is true also
  /// when only a copy answered. The plan is then that copy. Never for a write.
  Future<WeeklyMenuPlanRead> readWeekFromServer(DateTime date) =>
      _read(date, fresh: true);

  /// "Senast ni bjöd" (BUT-2546), kept here so that every screen shares the
  /// one search. It asks the server: a cached "nothing that week" would make an
  /// older party look like the latest.
  late final LastPartyReader lastParties = LastPartyReader(readWeekFromServer);

  /// This phone's copy at once, for a caller [readWeekFromServer] did not
  /// answer in time. `readFailed` is true: a copy never says how the week is.
  Future<WeeklyMenuPlanRead> readWeekCopy(DateTime date) =>
      _read(date, fresh: true, copyOnly: true);

  Future<WeeklyMenuPlanRead> _read(
    DateTime date, {
    bool own = false,
    bool fresh = false,
    bool copyOnly = false,
  }) async {
    final weekStart = IsoWeekUtils.weekStartOf(date);
    final read = await executeServiceOperation<WeeklyMenuPlanRead>(
      () async {
        final userId = _currentUserId;
        if (userId == null) {
          throw StateError('No authenticated user for readWeek');
        }
        final (week: saved, :fromServer) = switch (_repository) {
          final FreshWeekReader weeks when fresh => await weeks.fetchFreshWeek(
            userId: userId,
            weekStart: weekStart,
            copyOnly: copyOnly,
          ),
          final OwnWeekReader ownWeeks when own => (
            week: await ownWeeks.fetchOwnWeek(
              userId: userId,
              weekStart: weekStart,
            ),
            fromServer: false,
          ),
          final weeks => (
            week: await weeks.fetchForWeek(
              userId: userId,
              weekStart: weekStart,
            ),
            fromServer: false,
          ),
        };
        final week =
            saved ?? WeeklyMenuPlan.empty(userId: userId, date: weekStart);
        _nextWeek.know(week);
        return WeeklyMenuPlanRead(
          plan: week,
          readFailed: fresh && !fromServer,
        );
      },
      operationName: 'readWeek',
    );
    return read ??
        WeeklyMenuPlanRead(
          plan: WeeklyMenuPlan.empty(
            userId: _currentUserId ?? 'anonymous',
            date: weekStart,
          ),
          readFailed: true,
        );
  }

  /// Persist [plan] (upsert by deterministic doc ID).
  ///
  /// Deliberately NOT wrapped in `executeServiceOperation`, which answers a
  /// failure with a default value. For a READ that is a usable fallback; for a
  /// write there is no default, so it made a refused save indistinguishable
  /// from a completed one and the user was told nothing at all (BUT-1962).
  ///
  /// A failure therefore propagates. Where the caller routes it through
  /// `BaseViewModel.executeAsyncVoid`, that catches and calls `setError`,
  /// which is how a Swedish error prefix reaches the screen. Not every caller
  /// does — the onboarding seed deliberately shows nothing at all — so read the
  /// call site rather than assuming this surfaces.
  ///
  /// BUT-2215: saves [plan] as a new revision built on it, for a caller that
  /// read the week and saves once. A caller that keeps the saved plan (the
  /// week menu shows it, and builds the next edit on it) uses [saveRevision]
  /// instead.
  ///
  /// BUT-2289: waits for the server at most [queuedWritePatience], then
  /// returns with the write left in Firestore's queue, so a save made without
  /// a connection does not hold its caller until the connection is back.
  Future<void> save(WeeklyMenuPlan plan) async {
    final next = plan.nextRevision();
    await saveRevisionQueued(next);
    if (!_weekWrites.isClosed) _weekWrites.add(next.id);
  }

  /// BUT-2289: [saveRevision] for a caller that moves on once the week is
  /// saved on the device. A refusal inside the patience is thrown as before;
  /// a conflict after it goes to [lateConflicts], anything else to the log.
  Future<void> saveRevisionQueued(WeeklyMenuPlan plan) async {
    await _saveQueued(plan);
    _announceSaved(plan);
  }

  Future<void> _saveQueued(WeeklyMenuPlan plan) => awaitOrLeaveQueued(
    _write(plan),
    what: 'week ${IsoWeekUtils.weekKeyOf(plan.weekStartDate)}',
    onLateRefusal: (e, stack) {
      // With nobody listening (the week menu not open) it is logged instead.
      if (e is WeekPlanConflictException &&
          _lateConflicts.hasListener &&
          !_lateConflicts.isClosed) {
        _lateConflicts.add((sent: plan, remote: e.remote));
        return;
      }
      AppLogger.error(
        'Queued week save refused when sent',
        e,
        'WeeklyMenuPlanService',
        stack,
      );
    },
  );

  /// Saves [plan] and answers the dishes the save puts in the week.
  Future<List<WeeklyMenuPlanEntry>> _write(
    WeeklyMenuPlan plan, {
    WeeklyMenuPlan? previous,
  }) async {
    if (!_nextWeek.knowsBaseOf(plan)) _learnBaseOf(plan, previous);
    final take = _nextWeek.saving(plan, currentUserId: _currentUserId);
    final takes = previous == null
        ? const <MealBoxTake>[]
        : MealBoxTake.between(previous, plan);
    try {
      switch (_repository) {
        case final NextWeekMarkStore store when take.marks.isNotEmpty:
          await store.saveWithNextWeekMarks(plan, takes, take.marks);
        case final weeks when takes.isNotEmpty:
          await weeks.saveWithMealBoxTakes(plan, takes);
        case final weeks:
          await weeks.save(plan);
      }
    } catch (e) {
      _nextWeek.refused(
        take,
        stored: e is WeekPlanConflictException ? e.remote : null,
      );
      rethrow;
    }
    return take.added;
  }

  /// The household week's listener brings weeks this service never read.
  void _learnBaseOf(WeeklyMenuPlan plan, WeeklyMenuPlan? previous) {
    final baseRevId = plan.baseRevId;
    if (previous != null &&
        previous.id == plan.id &&
        previous.revId == baseRevId) {
      _nextWeek.know(previous);
      return;
    }
    final base = switch (_repository) {
      final WeekPlanWatcher watcher when baseRevId != null =>
        watcher.knownRevision(plan.id, baseRevId),
      _ => null,
    };
    if (base != null) _nextWeek.know(base);
  }

  /// BUT-2215: saves exactly [plan], which the caller has already made a new
  /// revision with `nextRevision()`. The week menu publishes that copy before
  /// it saves, so a second quick edit builds on the new revision.
  ///
  /// [previous] is the week this one replaces on screen. Its lunchboxes are
  /// compared with [plan]'s, and a lunch taken from or given back to a fridge
  /// or freezer box is written in the same batch (BUT-2486 part 5). Without
  /// it nothing is compared and no box is touched.
  Future<void> saveRevision(
    WeeklyMenuPlan plan, {
    WeeklyMenuPlan? previous,
  }) async {
    if (previous != null) _tellRevision(previous, plan);
    final List<WeeklyMenuPlanEntry> added;
    try {
      added = await _write(plan, previous: previous);
    } catch (_) {
      if (previous != null) _tellRevision(plan, previous, takenBack: true);
      rethrow;
    }
    _announceSaved(plan);
    if (plan.householdId != null && !_savedHouseholdWeeks.isClosed) {
      _savedHouseholdWeeks.add((week: plan, added: added));
    }
  }

  /// BUT-996: copy every entry from [fromWeekStart] into [toWeekStart].
  ///
  /// Additive, not destructive — entries already on the destination week
  /// are preserved. Matches the user mental model "use last week as a
  /// starting point, then tweak", and means a misclick can't wipe a
  /// half-built menu the user already started for next week.
  ///
  /// Duplicate detection: an entry is skipped if the destination already
  /// has an entry with the same (day, slot, recipeId) triple. Lets the
  /// caller invoke copyWeek twice safely without inflating the plan with
  /// dupes.
  ///
  /// Each copied entry gets a fresh UUID via `WeeklyMenuPlanEntry.create`
  /// so the two weeks share recipes-by-id but never share an entry-id.
  ///
  /// Returns the count of entries actually copied. Throws if either read
  /// THROWS (BUT-1972) — the caller must be able to tell that from a returned
  /// 0, which means "there was nothing to copy". A `null` read is not a throw:
  /// it still means "week absent", which offline is a true absence
  /// (BUT-1961's `acceptCachedAbsence`) and returns 0.
  ///
  /// Signed out throws too (BUT-1993), for the same reason: returning 0 there
  /// spent the caller's "nothing to copy" answer on a week nobody read, and
  /// the view rendered it as "allt finns redan nästa vecka".
  ///
  /// BUT-2540: an evening of leftovers follows when its middag was copied and
  /// [leftoverRules], asked for the week copied into, says it holds there.
  /// Without rules, or when they cannot be read, the evening is left open.
  Future<int> copyWeek({
    required DateTime fromWeekStart,
    required DateTime toWeekStart,
    Future<LeftoverDinnerRules?> Function(WeeklyMenuPlan week)? leftoverRules,
  }) async {
    final userId = _currentUserId;
    if (userId == null) {
      throw StateError('No authenticated user for copyWeek');
    }
    final normalizedFrom = IsoWeekUtils.weekStartOf(fromWeekStart);
    final normalizedTo = IsoWeekUtils.weekStartOf(toWeekStart);
    if (normalizedFrom == normalizedTo) return 0;

    // BUT-1972: the two reads sit OUTSIDE the wrapper, for the same reason the
    // save was moved out in BUT-1962. Inside it, a throwing read came back as
    // `null`, `copyWeek` returned 0, and the view rendered that as "everything
    // was already there" — the user was told a copy succeeded that never read
    // the week. A throw now reaches the caller, which shows an error instead.
    //
    // A `null` from either read is a different answer and still means what it
    // says: the week is absent. `fetchForWeek` passes `acceptCachedAbsence`, so
    // offline that is a TRUE "nothing to copy" (BUT-1961) and must keep its
    // success message.
    final source = await _repository.fetchForWeek(
      userId: userId,
      weekStart: normalizedFrom,
    );
    if (source == null) return 0;
    // Presence can be set BEFORE a menu is generated, so a source week with no
    // entries but explicit presence must still carry that presence forward.
    //
    // This check must stay BEFORE the destination read. Two reasons, and the
    // second is the one that bites: it saves a Firestore read on every
    // "nothing to copy" tap, and — since a read that throws now reaches the
    // caller — reading the destination first would turn a cleared source week
    // into an ERROR when the destination read fails, where "Inget kopierades"
    // is the true answer. That is the inverse of the defect BUT-1972 fixes.
    if (source.entries.isEmpty &&
        source.presenceBySlot.isEmpty &&
        source.eaterCounts.isEmpty) {
      return 0;
    }

    final destFetched = await _repository.fetchForWeek(
      userId: userId,
      weekStart: normalizedTo,
    );

    var dest =
        destFetched ?? WeeklyMenuPlan.empty(userId: userId, date: normalizedTo);
    _nextWeek.know(dest);

    final newEntries = <WeeklyMenuPlanEntry>[];
    for (final src in source.entries) {
      // A party is not copied: its main dish comes along as an ordinary one.
      if (src.course != null) continue;
      final duplicate = dest.entries.any(
        (e) =>
            e.day == src.day &&
            e.slot == src.slot &&
            e.recipeId == src.recipeId,
      );
      if (duplicate || dest.hasBoxAt(src.day, src.slot)) continue;
      newEntries.add(
        WeeklyMenuPlanEntry.create(
          day: src.day,
          slot: src.slot,
          recipeId: src.recipeId,
          recipeTitle: src.recipeTitle,
          recipeImageUrl: src.recipeImageUrl,
          recipeOwnerId: dest.householdId == null ? null : src.recipeOwnerId,
        ),
      );
    }

    // BUT-1611: presence travels with the week. The destination keeps any
    // explicit selection it already had; the source only fills empty slots.
    final (mergedPresence, presenceAdded) = _mergePresenceForward(
      dest.presenceBySlot,
      source.presenceBySlot,
    );

    final (mergedCounts, countsAdded) = _mergeCountsForward(
      dest.eaterCounts,
      {
        for (final MapEntry(key: day, value: bySlot)
            in source.eaterCounts.entries)
          day: {
            for (final MapEntry(key: slot, value: count) in bySlot.entries)
              if (slot != MealSlot.middag || !source.isPartyOn(day))
                slot: count,
          },
      },
    );

    if (newEntries.isEmpty && !presenceAdded && !countsAdded) return 0;

    dest = LeftoverDinnerFollow.withoutChanged(
      dest.copyWith(
        entries: [...dest.entries, ...newEntries],
        presenceBySlot: mergedPresence,
        awayBySlot: _awayForward(dest, source),
        eaterCounts: mergedCounts,
      ),
      before: dest,
    );
    // Every step above is now outside `executeServiceOperation`. Nothing
    // between the two reads and this save can fail in a way the caller should
    // not hear about: the reads were hoisted out by BUT-1972, the save by
    // BUT-1962, and what is left in between is pure computation over values
    // already in hand. A wrapper here would only be able to swallow.
    await save(
      await _withCopiedEvenings(
        _withChoices(dest, destFetched),
        LeftoverEveningCopy.wantedFrom(
          source,
          copiedAs: {
            for (final e in newEntries)
              if (e.slot == MealSlot.middag) e.day: e.id,
          },
        ),
        leftoverRules,
      ),
    );
    return newEntries.length;
  }

  static Future<WeeklyMenuPlan> _withCopiedEvenings(
    WeeklyMenuPlan week,
    List<WantedEvening> wanted,
    Future<LeftoverDinnerRules?> Function(WeeklyMenuPlan week)? leftoverRules,
  ) async {
    if (wanted.isEmpty || leftoverRules == null) return week;
    try {
      final rules = await leftoverRules(week);
      return rules == null
          ? week
          : LeftoverEveningCopy.place(week, wanted, rules: rules);
    } catch (e) {
      AppLogger.warning('Copied week without leftovers (${e.runtimeType})');
      return week;
    }
  }

  /// Deep-merges [source] presence into [dest], with dest winning on any
  /// (day, slot) it already holds. Returns the merged map and whether any
  /// source slot was actually copied in.
  static (Map<DayOfWeek, Map<MealSlot, List<String>>>, bool)
  _mergePresenceForward(
    Map<DayOfWeek, Map<MealSlot, List<String>>> dest,
    Map<DayOfWeek, Map<MealSlot, List<String>>> source,
  ) {
    final merged = {
      for (final entry in dest.entries)
        entry.key: {
          for (final slot in entry.value.entries)
            slot.key: List<String>.unmodifiable(slot.value),
        },
    };
    var added = false;
    source.forEach((day, bySlot) {
      final target = merged.putIfAbsent(day, () => <MealSlot, List<String>>{});
      bySlot.forEach((slot, memberIds) {
        if (target.containsKey(slot)) return; // dest wins
        target[slot] = List<String>.unmodifiable(memberIds);
        added = true;
      });
    });
    return (merged, added);
  }

  /// Eater counts travel like presence: the destination keeps its own, the
  /// source only fills (day, slot) pairs the destination has no count for.
  static (Map<DayOfWeek, Map<MealSlot, int>>, bool) _mergeCountsForward(
    Map<DayOfWeek, Map<MealSlot, int>> dest,
    Map<DayOfWeek, Map<MealSlot, int>> source,
  ) {
    var merged = dest;
    var added = false;
    source.forEach((day, bySlot) {
      bySlot.forEach((slot, count) {
        if (dest[day]?.containsKey(slot) ?? false) return;
        merged = withSlotCount(merged, day, slot, count);
        added = true;
      });
    });
    return (merged, added);
  }

  /// BUT-2362: the away lists that belong to the merged presence — the
  /// destination's for every slot it already held, the source's for the
  /// slots the source filled.
  static Map<DayOfWeek, Map<MealSlot, List<String>>> _awayForward(
    WeeklyMenuPlan dest,
    WeeklyMenuPlan source,
  ) {
    var away = dest.awayBySlot;
    source.presenceBySlot.forEach((day, bySlot) {
      for (final slot in bySlot.keys) {
        if (dest.presentMemberIdsFor(day, slot) != null) continue;
        away = _withSlotPresence(
          away,
          day,
          slot,
          source.awayBySlot[day]?[slot],
        );
      }
    });
    return away;
  }

  /// BUT-1043: move multiple entries to the same (toDay, toSlot) in one
  /// persisted write. Loops the in-memory [moveEntry] primitive over
  /// [entryIds] against a single loaded plan, then saves once — never one
  /// write per entry.
  ///
  /// Entry ids that aren't present on the loaded plan are skipped (a stale
  /// selection — e.g. an entry deleted by a parallel edit — must not abort
  /// the whole move). Returns the number of entries actually moved; 0 short-
  /// circuits without touching the repository.
  ///
  /// Single-slot swap semantics from [moveEntry] still apply per entry, so
  /// moving several entries onto one lunch/middag cell behaves like repeated
  /// drops: the last one wins the cell and earlier occupants get shuffled to
  /// the moved entries' vacated cells. The realistic caller (bulk-move to
  /// övrigt, or to a free cell) avoids that; the contract is documented for
  /// completeness.
  Future<int> bulkMoveEntries({
    required DateTime weekStart,
    required List<String> entryIds,
    required DayOfWeek toDay,
    required MealSlot toSlot,
    WeeklyMenuPlan Function(WeeklyMenuPlan before, WeeklyMenuPlan after)?
    adjust,
  }) async {
    if (entryIds.isEmpty) return 0;
    final userId = _currentUserId;
    if (userId == null) {
      throw StateError('No authenticated user for bulkMoveEntries');
    }
    final loaded = await _loadPlanForWrite(
      userId: userId,
      weekStart: weekStart,
    );
    final (:plan, :moved) = movedTogether(
      plan: loaded,
      entryIds: entryIds,
      toDay: toDay,
      toSlot: toSlot,
    );
    // [adjust] sees the whole move at once, so the step 3c lunchbox follow
    // judges where every middag ended up, not each step of the loop.
    if (moved > 0) await save(adjust?.call(loaded, plan) ?? plan);
    return moved;
  }

  /// [plan] after [bulkMoveEntries], with nothing saved, and how many moved.
  ({WeeklyMenuPlan plan, int moved}) movedTogether({
    required WeeklyMenuPlan plan,
    required List<String> entryIds,
    required DayOfWeek toDay,
    required MealSlot toSlot,
  }) {
    var week = plan;
    var moved = 0;
    for (final entryId in entryIds) {
      if (!week.entries.any((e) => e.id == entryId)) continue;
      // A box swap stays a single move: this save passes no `previous`, so a
      // fridge or freezer box moved here would keep its take on the old day.
      if (week.hasBoxAt(toDay, toSlot)) continue;
      final updated = moveEntry(
        plan: week,
        entryId: entryId,
        toDay: toDay,
        toSlot: toSlot,
      );
      if (identical(updated, week)) continue; // self-drop no-op
      week = updated;
      moved++;
    }
    return (plan: week, moved: moved);
  }

  /// BUT-893: scrub [recipeId] from every weekly plan owned by the current
  /// user. Returns the number of plans actually changed. Safe to call on a
  /// recipe that was never on any plan (returns 0). Designed to be invoked
  /// fire-and-forget from the recipe-delete cascade — failures are logged
  /// but never thrown, so the user's delete never fails because of menu
  /// cleanup glitches.
  Future<int> removeRecipeFromAllPlans(String recipeId) async {
    final userId = _currentUserId;
    if (userId == null) return 0;
    final result = await executeServiceOperation<int>(
      () => _repository.removeRecipeFromAllPlans(
        userId: userId,
        recipeId: recipeId,
      ),
      operationName: 'removeRecipeFromAllPlans',
    );
    if ((result ?? 0) > 0 && !_weekWrites.isClosed) _weekWrites.add(null);
    return result ?? 0;
  }

  /// Auto-distribute the result of `MenuGenerator.generateMenuFromPrompt`
  /// onto a weekly plan using the today-anchored chronological algorithm.
  ///
  /// **Anchor:** if [weekStart] is the current ISO week, the anchor is today
  /// (no recipes on past days). For any other week, the anchor is Monday.
  ///
  /// **Lunch/middag:** one entry per cell. Skips days where the slot is
  /// already occupied in [existing]. Walks anchor → Sunday.
  ///
  /// **Övrigt:** unlimited entries per cell. Walks anchor → Sunday adding
  /// one per day; pre-existing övrigt entries are not removed but the
  /// algorithm still places one per day in chronological order. Anything
  /// that doesn't fit lands in [WeeklyMenuDistributionResult.overflow].
  ///
  /// **Dislikes (BUT-1625):** with [dislikes], a lunch/middag recipe first
  /// takes the earliest free day where nobody at home dislikes it. Recipes no
  /// such day is left for take the remaining free days in order, so a
  /// dislike decides where a dish goes, never whether it is placed.
  ///
  /// **Allergens (BUT-2362):** with [allowedAt], a dish only goes where it
  /// answers true, in every pass and for day pins too; a dish with no such
  /// place left goes to the overflow tray. Unlike a dislike, this decides
  /// whether a dish is placed.
  ///
  /// **Saved weekly rules (BUT-2490):** see [DayPinPlacement.place]; a rule's
  /// dish is placed on its day or dropped, and the dishes a placed rule
  /// pushes out of a full week do not go to the tray.
  ///
  /// **Usual week (meny-inkop 3d):** with [dinnerDays] (ISO weekdays), the
  /// fill puts a middag only on those days; a day pin the user typed is
  /// still placed where it asks.
  ///
  /// **Min resa (hushållet del 5b):** with [fillDays], nothing is placed on
  /// another day, day pins and övrigt included.
  ///
  /// [now] is injected for testability — defaults to the ambient clock.
  WeeklyMenuDistributionResult distributeFromGeneratedMenu({
    required Map<String, List<Recipe>> generated,
    required DateTime weekStart,
    WeeklyMenuPlan? existing,
    DateTime? now,
    List<DayPin> dayPins = const [],
    MealDislikes? dislikes,
    bool Function(Recipe recipe, DayOfWeek day, MealSlot slot)? allowedAt,
    Set<int>? dinnerDays,
    Set<DayOfWeek>? fillDays,
  }) {
    final allowed = RecurringRulePins.guardAllowed(
      (recipe, day, slot) => allowedAt?.call(recipe, day, slot) ?? true,
      dayPins,
    );
    bool outsideFill(DayOfWeek day) => !(fillDays?.contains(day) ?? true);
    bool offDay(DayOfWeek day, MealSlot slot) =>
        outsideFill(day) ||
        (slot == MealSlot.middag &&
            !(dinnerDays?.contains(day.isoWeekday) ?? true));
    var allergenBlocked = false;

    final userId = _currentUserId ?? 'anonymous';
    final evaluationTime = now ?? clock.now();
    final normalizedWeekStart = IsoWeekUtils.weekStartOf(weekStart);
    final currentWeekStart = IsoWeekUtils.weekStartOf(evaluationTime);
    final anchorIsToday = normalizedWeekStart == currentWeekStart;

    // Anchor index: 0 = Mon. For current week, start from today's weekday;
    // otherwise start from Monday.
    final anchorIndex = anchorIsToday
        ? DayOfWeek.fromDateTime(evaluationTime).index
        : 0;

    final base =
        existing ??
        WeeklyMenuPlan.empty(userId: userId, date: normalizedWeekStart);
    final mutableEntries = List<WeeklyMenuPlanEntry>.from(base.entries);
    final overflow = <Recipe>[];
    final overflowMealTypes = <String, String>{};

    // Day pins (tacofredag, saved weekly rules) claim their weekday before
    // the generic chronological fill.
    final pinning = DayPinPlacement.place(
      pins: dayPins,
      generated: generated,
      entries: mutableEntries,
      anchorIndex: anchorIndex,
      allowed: (recipe, day, slot) =>
          !outsideFill(day) && allowed(recipe, day, slot),
      slotBlocked: base.hasBoxAt,
      entryFor: (day, slot, recipe) =>
          _entryFor(day: day, slot: slot, recipe: recipe, plan: base),
    );
    final pinnedRecipeIds = pinning.consumedIds;

    for (final entry in generated.entries) {
      final slot = mapMealTypeToSlot(entry.key);
      final recipes = entry.value;

      if (slot.isMulti) {
        // Övrigt — one per day Mon→Sun starting at anchor, no skip.
        var dayCursor = anchorIndex;
        for (final recipe in recipes) {
          if (pinnedRecipeIds.contains(recipe.id)) continue;
          while (dayCursor <= DayOfWeek.sun.index &&
              outsideFill(DayOfWeek.values[dayCursor])) {
            dayCursor += 1;
          }
          if (dayCursor > DayOfWeek.sun.index) {
            overflow.add(recipe);
            overflowMealTypes[recipe.id] = entry.key;
            continue;
          }
          if (!allowed(recipe, DayOfWeek.values[dayCursor], slot)) {
            allergenBlocked = true;
            overflow.add(recipe);
            overflowMealTypes[recipe.id] = entry.key;
            continue;
          }
          mutableEntries.add(
            _entryFor(
              day: DayOfWeek.values[dayCursor],
              slot: slot,
              recipe: recipe,
              plan: base,
            ),
          );
          dayCursor += 1;
        }
      } else {
        // Lunch / middag — fill empty cells chronologically from anchor.
        DayOfWeek? firstFreeDay(Recipe recipe, {required bool honourDislikes}) {
          for (var i = anchorIndex; i <= DayOfWeek.sun.index; i++) {
            final candidate = DayOfWeek.values[i];
            final occupied =
                offDay(candidate, slot) ||
                base.hasBoxAt(candidate, slot) ||
                mutableEntries.any((e) => e.day == candidate && e.slot == slot);
            if (occupied) continue;
            if (!allowed(recipe, candidate, slot)) continue;
            if (honourDislikes &&
                (dislikes?.avoids(recipe, candidate, slot) ?? false)) {
              continue;
            }
            return candidate;
          }
          return null;
        }

        final unplaced = <Recipe>[];
        for (final recipe in recipes) {
          if (pinnedRecipeIds.contains(recipe.id)) continue;
          final day = firstFreeDay(recipe, honourDislikes: true);
          if (day == null) {
            unplaced.add(recipe);
            continue;
          }
          mutableEntries.add(
            _entryFor(day: day, slot: slot, recipe: recipe, plan: base),
          );
        }
        for (final recipe in unplaced) {
          final day = firstFreeDay(recipe, honourDislikes: false);
          if (day == null) {
            if (_hasFreeDay(
              base,
              mutableEntries,
              slot,
              anchorIndex,
              offDay: offDay,
            )) {
              allergenBlocked = true;
            }
            overflow.add(recipe);
            overflowMealTypes[recipe.id] = entry.key;
            continue;
          }
          mutableEntries.add(
            _entryFor(day: day, slot: slot, recipe: recipe, plan: base),
          );
        }
      }
    }

    final newPlan = base.copyWith(entries: mutableEntries);
    final kept = DayPinPlacement.withoutRuleSurplus(
      overflow,
      overflowMealTypes,
      pinning.rulePinsPlaced,
    );
    final keptIds = {for (final r in kept) r.id};
    overflowMealTypes.removeWhere((id, _) => !keptIds.contains(id));
    return WeeklyMenuDistributionResult(
      plan: newPlan,
      overflow: kept,
      overflowMealTypes: overflowMealTypes,
      overflowReason: kept.isEmpty
          ? null
          : WeeklyMenuOverflowReason(
              weekStart: normalizedWeekStart,
              pastDaysSkipped: anchorIndex > 0,
              allergenBlocked: allergenBlocked,
            ),
    );
  }

  /// Whether [slot] still has a free day from [anchorIndex] on. A day whose
  /// [slot] is a box in [base] is not free, nor is a day [offDay] says
  /// gets no middag.
  static bool _hasFreeDay(
    WeeklyMenuPlan base,
    List<WeeklyMenuPlanEntry> entries,
    MealSlot slot,
    int anchorIndex, {
    required bool Function(DayOfWeek day, MealSlot slot) offDay,
  }) {
    for (var i = anchorIndex; i <= DayOfWeek.sun.index; i++) {
      final day = DayOfWeek.values[i];
      if (offDay(day, slot) || base.hasBoxAt(day, slot)) continue;
      if (!entries.any((e) => e.day == day && e.slot == slot)) return true;
    }
    return false;
  }

  /// BUT-1013: append multiple recipes to a weekly plan starting at
  /// (day, slot). Semantic differs by slot kind:
  ///
  /// **Multi-slot (övrigt)** — all recipes stack at (startDay, slot). No
  /// overflow possible (övrigt has no per-day capacity).
  ///
  /// **Single-slot (lunch/middag)** — walks forward day-by-day from
  /// `startDay`, placing one recipe per empty cell. Cells already occupied
  /// in the loaded plan are **skipped** (the existing entry is preserved
  /// — bulk-add must never silently overwrite a user's deliberate
  /// placement). Recipes that run out of empty days before Sunday count
  /// as `overflowed`.
  ///
  /// Loads + saves the plan via this service. Returns counts so the UI can
  /// render an accurate snackbar.
  Future<({int added, int overflowed})> bulkAssignRecipes({
    required DateTime weekStart,
    required DayOfWeek startDay,
    required MealSlot slot,
    required List<Recipe> recipes,
  }) async {
    if (recipes.isEmpty) {
      return (added: 0, overflowed: 0);
    }
    final userId = _currentUserId;
    if (userId == null) {
      throw StateError('No authenticated user for bulkAssignRecipes');
    }
    final loaded = await _loadPlanForWrite(
      userId: userId,
      weekStart: weekStart,
    );
    var plan = loaded;

    var added = 0;
    var overflowed = 0;
    if (slot.isMulti) {
      for (final recipe in recipes) {
        plan = addEntry(plan: plan, day: startDay, slot: slot, recipe: recipe);
        added++;
      }
    } else {
      var dayIdx = startDay.index;
      for (final recipe in recipes) {
        // Skip occupied cells without consuming a recipe slot; advance the
        // cursor until we find an empty day or fall off the end of the week.
        while (dayIdx <= DayOfWeek.sun.index) {
          final candidate = DayOfWeek.values[dayIdx];
          if (!plan.isOccupied(candidate, slot)) break;
          dayIdx++;
        }
        if (dayIdx > DayOfWeek.sun.index) {
          overflowed++;
          continue;
        }
        plan = addEntry(
          plan: plan,
          day: DayOfWeek.values[dayIdx],
          slot: slot,
          recipe: recipe,
        );
        added++;
        dayIdx++;
      }
    }
    if (added > 0) await save(_withChoices(plan, loaded, recipes));
    return (added: added, overflowed: overflowed);
  }

  /// BUT-999: place ONE recipe on multiple (day, slot) targets within the
  /// same week — the inverse of [bulkAssignRecipes] (N recipes → one start
  /// cell). All targets are applied in memory and persisted with a SINGLE
  /// batched save, never one write per target.
  ///
  /// Placement follows [addEntry] semantics per target: single-slot targets
  /// (lunch/middag) replace any existing occupant — the user explicitly
  /// tapped that cell in the picker, so replacement is deliberate — while
  /// övrigt targets append. Duplicate targets are applied once, and a lunch
  /// or middag that is a box is not placed (see [addEntry]).
  ///
  /// Returns the number of targets actually placed (0 short-circuits
  /// without touching the repository).
  Future<int> assignRecipeToTargets({
    required DateTime weekStart,
    required Recipe recipe,
    required List<SlotTarget> targets,
  }) async {
    if (targets.isEmpty) return 0;
    final userId = _currentUserId;
    if (userId == null) {
      throw StateError('No authenticated user for assignRecipeToTargets');
    }
    final loaded = await _loadPlanForWrite(
      userId: userId,
      weekStart: weekStart,
    );
    var plan = loaded;

    // toSet() dedupes record-equal targets, preserving first-seen order.
    final unique = targets.toSet();
    var placed = 0;
    for (final target in unique) {
      final updated = addEntry(
        plan: plan,
        day: target.day,
        slot: target.slot,
        recipe: recipe,
      );
      if (identical(updated, plan)) continue;
      plan = updated;
      placed++;
    }
    if (placed > 0) {
      plan = LeftoverDinnerFollow.withoutChanged(plan, before: loaded);
      await save(_withChoices(plan, loaded, [recipe]));
    }
    return placed;
  }

  /// BUT-1988: the presence merge, applied to a plan the CALLER already holds.
  /// The viewmodel publishes presence optimistically and
  /// must not re-implement the merge — two copies of the "no selection =
  /// everyone" invariant drift apart.
  ///
  /// [awayMemberIds] (BUT-2362) are the roster members left out of
  /// [memberIds]. They are stored with the selection and cleared with it; a
  /// caller that passes none leaves the allergen filter on the whole
  /// household for these meals.
  static WeeklyMenuPlan withPresence({
    required WeeklyMenuPlan plan,
    required DayOfWeek day,
    required List<MealSlot> slots,
    required List<String>? memberIds,
    List<String> awayMemberIds = const [],
  }) {
    var presence = plan.presenceBySlot;
    var away = plan.awayBySlot;
    final storedAway = memberIds == null || awayMemberIds.isEmpty
        ? null
        : awayMemberIds;
    for (final slot in slots) {
      presence = _withSlotPresence(presence, day, slot, memberIds);
      away = _withSlotPresence(away, day, slot, storedAway);
    }
    return plan.copyWith(presenceBySlot: presence, awayBySlot: away);
  }

  /// The wish's "vi blir 8 på lördag" counts written into [plan]. Count only:
  /// who is ticked stays as it is. A later pin for the same meal wins.
  static WeeklyMenuPlan withWishCounts(
    WeeklyMenuPlan plan,
    List<EaterCountPin> pins, {
    int? householdSize,
  }) {
    if (pins.isEmpty) return plan;
    var week = plan;
    for (final pin in pins) {
      if (pin.weekdayIndex < 1 || pin.weekdayIndex > 7) continue;
      final day = DayOfWeek.values[pin.weekdayIndex - 1];
      if (pin.isParty) {
        final home = householdSize ?? 1;
        final said = pin.count;
        final count = said == null
            ? week.eaterCountFor(day, MealSlot.middag) ?? home
            : pin.besideHousehold
            ? home + said
            : said;
        week = PartyEdits.make(
          week,
          day: day,
          count: count.clamp(kMinEaterCount, kMaxEaterCount),
        );
        continue;
      }
      final count = pin.count;
      if (count == null || !isValidEaterCount(count)) continue;
      final slot = pin.mealType == 'lunch' ? MealSlot.lunch : MealSlot.middag;
      week = week.copyWith(
        eaterCounts: withSlotCount(week.eaterCounts, day, slot, count),
      );
    }
    return week;
  }

  /// "Vilka äter?": [withPresence] plus the eater [count] for the same
  /// [slots]. A null [count] removes the stored one, so the count follows the
  /// ticked members again. The count never narrows the allergen check
  /// (`WeeklyMenuPlan.allergenAwayIdsFor`).
  static WeeklyMenuPlan withEaters({
    required WeeklyMenuPlan plan,
    required DayOfWeek day,
    required List<MealSlot> slots,
    required List<String>? memberIds,
    List<String> awayMemberIds = const [],
    required int? count,
  }) {
    final withWho = withPresence(
      plan: plan,
      day: day,
      slots: slots,
      memberIds: memberIds,
      awayMemberIds: awayMemberIds,
    );
    var counts = withWho.eaterCounts;
    final stored = count != null && isValidEaterCount(count) ? count : null;
    for (final slot in slots) {
      counts = withSlotCount(counts, day, slot, stored);
    }
    return withWho.copyWith(eaterCounts: counts);
  }

  /// Returns a copy of [presence] with [day]/[slot] set to [memberIds] (null
  /// removes the slot's explicit selection). Prunes a day whose inner map is
  /// left empty, so the "no selection = everyone" invariant round-trips.
  static Map<DayOfWeek, Map<MealSlot, List<String>>> _withSlotPresence(
    Map<DayOfWeek, Map<MealSlot, List<String>>> presence,
    DayOfWeek day,
    MealSlot slot,
    List<String>? memberIds,
  ) {
    final result = {
      for (final entry in presence.entries)
        entry.key: Map<MealSlot, List<String>>.from(entry.value),
    };
    final slots = result.putIfAbsent(day, () => <MealSlot, List<String>>{});
    if (memberIds == null) {
      slots.remove(slot);
    } else {
      slots[slot] = List.unmodifiable(memberIds);
    }
    if (slots.isEmpty) result.remove(day);
    return result;
  }

  /// Shared write-path loader: fetch the week's plan or start from an empty
  /// one. Normalizes [weekStart] to Monday.
  Future<WeeklyMenuPlan> _loadPlanForWrite({
    required String userId,
    required DateTime weekStart,
  }) async {
    final normalizedWeekStart = IsoWeekUtils.weekStartOf(weekStart);
    final fetched = await _repository.fetchForWeek(
      userId: userId,
      weekStart: normalizedWeekStart,
    );
    final week =
        fetched ??
        WeeklyMenuPlan.empty(userId: userId, date: normalizedWeekStart);
    _nextWeek.know(week);
    return week;
  }

  /// Add a single recipe to a (day, slot). For lunch/middag, replaces any
  /// existing entry; for övrigt, appends a new entry. A lunch or middag that
  /// is a box returns [plan] itself: the box is not replaced by a dish.
  WeeklyMenuPlan addEntry({
    required WeeklyMenuPlan plan,
    required DayOfWeek day,
    required MealSlot slot,
    required Recipe recipe,
  }) {
    if (plan.hasBoxAt(day, slot)) return plan;
    final updated = List<WeeklyMenuPlanEntry>.from(plan.entries);
    if (!slot.isMulti) {
      updated.removeWhere((e) => e.day == day && e.slot == slot);
    }
    updated.add(_entryFor(day: day, slot: slot, recipe: recipe, plan: plan));
    return plan.copyWith(entries: updated);
  }

  /// Move a single entry by id to a new (day, slot). For single-recipe
  /// targets, swaps with the occupant if any. Self-drop is a no-op. A dish
  /// dropped on a box at a lunch or middag swaps with the box ([moveBox]),
  /// unless the box may not stand where the dish was; then nothing moves.
  ///
  /// A party (BUT-2546) goes whole with its main dish to another middag; its
  /// main dish moved to a lunch or övrigt ends it ([PartyEdits.restore] is
  /// the way back), and another of its dishes moved becomes an ordinary one.
  /// Nothing moves when what the guests need would end with it
  /// ([WeeklyMenuPlanParties.moveEndsNeeds]), except for Ångra ([takingBack]).
  WeeklyMenuPlan moveEntry({
    required WeeklyMenuPlan plan,
    required String entryId,
    required DayOfWeek toDay,
    required MealSlot toSlot,
    bool takingBack = false,
  }) {
    final source = plan.entries.firstWhere(
      (e) => e.id == entryId,
      orElse: () => throw StateError('Entry $entryId not found'),
    );
    if (source.day == toDay && source.slot == toSlot) return plan;
    if (!takingBack && plan.moveEndsNeeds(source, toDay, toSlot)) return plan;
    if (plan.hasBoxAt(toDay, toSlot)) {
      final sourceAt = (day: source.day, slot: source.slot);
      if (!source.slot.isMulti) {
        return moveBox(
          plan: plan,
          from: (day: toDay, slot: toSlot),
          to: sourceAt,
          takingBack: takingBack,
        );
      }
      // From övrigt the dish must move itself, as a box joins övrigt's
      // dishes instead of trading with one; a box already at that övrigt
      // would be swapped in its place, so nothing moves then.
      if (plan.lunchboxes.containsKey(sourceAt)) return plan;
      final moved = moveBox(
        plan: plan,
        from: (day: toDay, slot: toSlot),
        to: sourceAt,
      );
      if (identical(moved, plan)) return plan;
      return moved.copyWith(
        entries: [
          for (final e in moved.entries)
            e.id == entryId
                ? e.copyWith(day: toDay, slot: toSlot).withCourse(null)
                : e,
        ],
      );
    }

    final updated = List<WeeklyMenuPlanEntry>.from(plan.entries);
    updated.removeWhere((e) => e.id == entryId);

    if (!toSlot.isMulti) {
      // Swap if target single-slot is occupied: occupant takes source's old
      // (day, slot), source takes the target.
      final occupantIndex = updated.indexWhere(
        (e) => e.day == toDay && e.slot == toSlot,
      );
      if (occupantIndex != -1) {
        final occupant = updated[occupantIndex];
        final traded = occupant.copyWith(day: source.day, slot: source.slot);
        // A party dish made the main one leaves its part to the dish it took
        // the place of. A dish at any other meal is not the party's.
        final staysAtParty =
            source.course != null &&
            source.day == toDay &&
            toSlot == MealSlot.middag;
        updated[occupantIndex] = staysAtParty
            ? traded.withCourse(source.course)
            : traded;
      }
    }
    updated.add(source.copyWith(day: toDay, slot: toSlot).withCourse(null));
    final moved = plan.copyWith(entries: updated);
    if (source.slot != MealSlot.middag) return moved;
    return toSlot == MealSlot.middag
        ? moved.withPartiesTraded(source.day, toDay)
        : moved.withoutParty(source.day);
  }

  /// Move the box at [from] to [to]; see
  /// [WeeklyMenuPlanLunchboxes.withBoxMoved].
  WeeklyMenuPlan moveBox({
    required WeeklyMenuPlan plan,
    required BoxSlot from,
    required BoxSlot to,
    bool takingBack = false,
  }) => plan.withBoxMoved(from, to, takingBack: takingBack);

  /// [moveBox] from [fromDay]'s lunch to [toDay]'s lunch.
  WeeklyMenuPlan moveLunchbox({
    required WeeklyMenuPlan plan,
    required DayOfWeek fromDay,
    required DayOfWeek toDay,
  }) => moveBox(
    plan: plan,
    from: BoxSlots.lunch(fromDay),
    to: BoxSlots.lunch(toDay),
  );

  /// Remove an entry by id. Returns the same plan unchanged if the id is
  /// missing, so the ViewModel can short-circuit via `identical` without
  /// triggering a no-op Firestore write.
  WeeklyMenuPlan removeEntry({
    required WeeklyMenuPlan plan,
    required String entryId,
  }) {
    final updated = plan.entries.where((e) => e.id != entryId).toList();
    if (updated.length == plan.entries.length) return plan;
    return plan.copyWith(entries: updated);
  }

  /// "Byt rätt": the entry [entryId] gets another recipe and keeps its id,
  /// day, slot and place in the list, so whatever follows the entry by id (a
  /// leftovers lunchbox) follows the new dish. The poll provenance names who
  /// voted the OLD dish in, so it is not carried over. The old recipe becomes
  /// the entry's previous one ("Bytt från"), and swapping to the previous one
  /// clears it. The old dish's choices and swaps go with it; [variants] is
  /// Ångra's way to put them back. [recipeOwnerId] names whose recipe it is
  /// when it is not in the user's own cache; only a household week keeps it.
  /// Returns [plan] itself for an unknown id or the recipe the entry already
  /// has.
  WeeklyMenuPlan replaceEntryRecipe({
    required WeeklyMenuPlan plan,
    required String entryId,
    required String recipeId,
    required String recipeTitle,
    String? recipeImageUrl,
    String? recipeOwnerId,
    List<EntryVariant> variants = const [],
  }) {
    final index = plan.entries.indexWhere((e) => e.id == entryId);
    if (index == -1) return plan;
    final old = plan.entries[index];
    if (old.recipeId == recipeId) return plan;
    final back = recipeId == old.previousRecipeId;
    final updated = List<WeeklyMenuPlanEntry>.from(plan.entries);
    updated[index] = WeeklyMenuPlanEntry(
      id: old.id,
      day: old.day,
      slot: old.slot,
      recipeId: recipeId,
      recipeTitle: recipeTitle,
      recipeImageUrl: recipeImageUrl,
      previousRecipeId: back ? null : old.recipeId,
      previousRecipeTitle: back ? null : old.recipeTitle,
      recipeOwnerId: plan.householdId == null
          ? null
          : recipeOwnerId ??
                _recipeById?.call(recipeId)?.invitation?.ownerId ??
                _currentUserId,
      // The cook cooks whatever the dish becomes (hushållet del 7).
      cookId: old.cookId,
      course: old.course,
      variants: variants,
    );
    return plan.copyWith(entries: updated);
  }

  /// [entryId] with [cookId] as its cook, on a household week only; [plan]
  /// itself when nothing would change.
  WeeklyMenuPlan setEntryCook({
    required WeeklyMenuPlan plan,
    required String entryId,
    required String? cookId,
  }) {
    final index = plan.entries.indexWhere((e) => e.id == entryId);
    if (plan.householdId == null || index == -1) return plan;
    if (plan.entries[index].cookId == cookId) return plan;
    final updated = List<WeeklyMenuPlanEntry>.from(plan.entries);
    updated[index] = updated[index].withCook(cookId);
    return plan.copyWith(entries: updated);
  }

  /// Ångra for [removeEntry]: puts [entry] back exactly as it was. Never
  /// overwrites: returns [plan] itself when an entry with that id is still
  /// there, or when its lunch or middag now holds another dish or a box.
  ///
  /// [lunchboxes] are the leftovers made from [entry]'s middag as they stood
  /// before the removal, which took them out or gave them another middag.
  /// Each comes back where its meal is free, or where that same box still
  /// stands with only its middag changed; any other box or dish there stays.
  WeeklyMenuPlan restoreEntry({
    required WeeklyMenuPlan plan,
    required WeeklyMenuPlanEntry entry,
    Map<BoxSlot, Lunchbox> lunchboxes = const {},
  }) {
    if (plan.entries.any((e) => e.id == entry.id)) return plan;
    if (!entry.slot.isMulti && plan.isOccupied(entry.day, entry.slot)) {
      return plan;
    }
    final restored = plan.copyWith(
      entries: [...plan.entries, PartyEdits.fitted(plan, entry)],
    );
    if (entry.slot != MealSlot.middag) return restored;
    return LunchboxFollow.restore(
      restored,
      fromDay: entry.day,
      boxes: lunchboxes,
    );
  }

  /// Clear every entry and party from the plan. No-op if already empty.
  WeeklyMenuPlan clearWeek(WeeklyMenuPlan plan) {
    if (plan.entries.isEmpty && !(plan.parties?.isNotEmpty ?? false)) {
      return plan;
    }
    return plan.copyWith(
      entries: const [],
      parties: plan.partiesWhere((_) => false),
    );
  }

  /// Restore [entries] onto [plan], replacing whatever is there now.
  /// Used by the undo path after clearWeek: the VM snapshots the pre-clear
  /// entries list and passes it here if the user taps "Ångra" within 7 s.
  /// A dish at a lunch or middag that became a box meanwhile stays out, so a
  /// box and a dish never share that meal (BUT-2486).
  WeeklyMenuPlan restoreWeek(
    WeeklyMenuPlan plan,
    List<WeeklyMenuPlanEntry> entries, {
    WeekParties? parties,
  }) {
    return plan.copyWith(
      entries: withoutStrayCourses([
        for (final e in entries)
          if (!plan.hasBoxAt(e.day, e.slot)) e,
      ], parties),
      parties: parties,
    );
  }

  /// A new row for [recipe], not yet in [plan], for [PartyEdits.addCourse].
  WeeklyMenuPlanEntry newDish({
    required WeeklyMenuPlan plan,
    required DayOfWeek day,
    required MealSlot slot,
    required Recipe recipe,
  }) => _entryFor(day: day, slot: slot, recipe: recipe, plan: plan);

  WeeklyMenuPlanEntry _entryFor({
    required DayOfWeek day,
    required MealSlot slot,
    required Recipe recipe,
    required WeeklyMenuPlan plan,
  }) {
    return WeeklyMenuPlanEntry.create(
      day: day,
      slot: slot,
      recipeId: recipe.id,
      recipeTitle: recipe.title,
      recipeImageUrl: recipe.primaryImageUrl,
      recipeOwnerId: _recipeOwnerFor(plan, recipe),
    );
  }

  /// Household weeks only. Every caller places a recipe from the user's own
  /// cache, so a recipe that names no owner is the user's own. One they are
  /// invited to names the person who invited them, who has not opened it to
  /// the household.
  String? _recipeOwnerFor(WeeklyMenuPlan plan, Recipe recipe) {
    if (plan.householdId == null) return null;
    return recipe.ownerUid ?? _currentUserId;
  }
}
