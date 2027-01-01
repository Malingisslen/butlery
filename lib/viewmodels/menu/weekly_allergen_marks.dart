// lib/viewmodels/menu/weekly_allergen_marks.dart

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

/// What the calendar says about one day's lunchbox (BUT-2486).
enum LunchboxVerdict {
  /// Judged, and everyone taking the box can eat it.
  safe,

  /// Someone taking the box cannot eat it.
  unsafe,

  /// Not judged: no dish, a dish missing from the library, or no allergen
  /// answer for the box's takers yet. Never drawn as safe.
  unjudged,
}

/// BUT-2362: which dishes on the week on screen someone eating that meal
/// cannot eat. Kept for every week whether or not the per-meal choice is on,
/// so a dish added by hand, or a change to who is home after placement, is
/// marked whatever path put it there.
///
/// Never persisted or logged: the marks hold nothing but entry ids and days.
class WeeklyAllergenMarks {
  WeeklyAllergenMarks({
    required Future<MealAllergenScope> Function(WeeklyMenuPlan plan) resolve,
    required Recipe? Function(String recipeId) recipeFor,
    required void Function() onChanged,
    required bool Function() scopeOn,
    String Function(WeeklyMenuPlan plan)? tripKeyFor,
    OwnProfileReader? profile,
  }) : _resolve = resolve,
       _recipeFor = recipeFor,
       _onChanged = onChanged,
       _scopeOn = scopeOn,
       _tripKeyFor = tripKeyFor,
       _profile = profile ?? ServiceLocator.tryGet<OwnProfileReader>() {
    _ownRead = _isOwnRead;
    if (!_ownRead) _profile?.addListener(_onProfile);
  }

  /// A week judged before the user's own allergens were loaded is judged
  /// again when they are: until then no dish of it is known to be fine.
  final OwnProfileReader? _profile;
  bool _ownRead = false;

  bool get _isOwnRead => _profile?.currentUserProfile?.settingsMerged ?? false;

  void _onProfile() {
    if (_disposed || _ownRead || !_isOwnRead) return;
    _ownRead = true;
    _profile?.removeListener(_onProfile);
    final isDone = _resolvedKey != null && (_scope?.isComplete ?? false);
    if (isDone || (_pendingKey ?? _scopeKey) == null) return;
    invalidate();
    _onChanged();
  }

  final Future<MealAllergenScope> Function(WeeklyMenuPlan plan) _resolve;
  final Recipe? Function(String recipeId) _recipeFor;
  final void Function() _onChanged;
  final bool Function() _scopeOn;

  /// The trips laid over the week (hushållet del 5b), as `tripKey`.
  final String Function(WeeklyMenuPlan plan)? _tripKeyFor;

  MealAllergenScope? _scope;
  String? _scopeKey;

  /// The key [_scope] was read for. A box is judged only by a scope read for
  /// the week as it is now: an older scope may name other takers, and a
  /// failed read leaves no answer at all.
  String? _resolvedKey;
  String? _pendingKey;
  int _loads = 0;
  Set<String> _unsafe = const {};
  Set<String> _unchecked = const {};
  ({Set<String> unsafe, Set<String> unchecked}) _household = _noMarks;

  /// The last read of the scope failed, so no dish is known to be fine.
  bool _failed = false;

  static const ({Set<String> unsafe, Set<String> unchecked}) _noMarks = (
    unsafe: {},
    unchecked: {},
  );
  Set<BoxSlot> _unsafeBoxes = const {};
  Set<BoxSlot> _unjudgedBoxes = const {};
  bool _disposed = false;

  bool isUnsafe(String entryId) => _unsafe.contains(entryId);

  /// An allergen of the dish, or the dish itself, could not be checked.
  bool isUnchecked(String entryId) => _unchecked.contains(entryId);

  /// Whether what the household avoids has been asked for and answered,
  /// "could not be read" included, for the week last given to [refresh].
  bool get isAnswered => _failed || _resolvedKey != null;

  /// What the household's own allergens say of a dish, without what a
  /// party's guests need: [LunchboxVerdict.unsafe], [LunchboxVerdict.unjudged],
  /// or null when there is nothing to say.
  LunchboxVerdict? householdMark(String entryId) =>
      _household.unsafe.contains(entryId)
      ? LunchboxVerdict.unsafe
      : _household.unchecked.contains(entryId)
      ? LunchboxVerdict.unjudged
      : null;

  /// The verdict on [day]'s lunchbox, or null when the day has none.
  LunchboxVerdict? lunchboxVerdict(WeeklyMenuPlan? plan, DayOfWeek day) =>
      boxVerdict(plan, BoxSlots.lunch(day));

  /// The verdict on the box at [at], or null when there is none. Until the
  /// week's scope is read it is never safe: [LunchboxVerdict.unsafe] when it
  /// breaks a guest's need (BUT-2546), else [LunchboxVerdict.unjudged].
  LunchboxVerdict? boxVerdict(WeeklyMenuPlan? plan, BoxSlot at) {
    if (plan?.lunchboxes[at] == null) return null;
    if (_unsafeBoxes.contains(at)) return LunchboxVerdict.unsafe;
    if (_unjudgedBoxes.contains(at)) return LunchboxVerdict.unjudged;
    return LunchboxVerdict.safe;
  }

  /// BUT-2483: the scope already in memory, for [plan]'s meals: per meal
  /// when it was read for [plan] as it is now, else the whole household's.
  /// Null until a read has landed. Never reads.
  MealAllergenScope? scopeFor(WeeklyMenuPlan plan) {
    final scope = _scope;
    if (scope == null || _resolvedKey == _keyFor(plan)) return scope;
    return MealAllergenScope(
      household: scope.household,
      isComplete: scope.isComplete,
      portions: scope.portions,
    );
  }

  /// Re-reads the scope on the next [refresh] even if the week is unchanged,
  /// for when someone's allergens may have changed.
  void invalidate() {
    _scopeKey = null;
    _resolvedKey = null;
    _pendingKey = null;
    _loads++;
  }

  /// Brings the marks up to date with [plan]. Synchronous when the week and
  /// who is home are as last resolved; otherwise the scope is read again and
  /// [onChanged] fires when it arrives. Until then a meal that followed fewer
  /// people is judged for the whole household.
  void refresh(WeeklyMenuPlan? plan) {
    if (_disposed) return;
    if (plan == null) {
      _unsafe = const {};
      _unchecked = const {};
      _household = _noMarks;
      _unsafeBoxes = const {};
      _unjudgedBoxes = const {};
      return;
    }
    final key = _keyFor(plan);
    if (key != _scopeKey && key != _pendingKey) {
      _pendingKey = key;
      // The scope kept below no longer answers for the boxes of any week,
      // not even this key's if the week comes back before the read lands.
      _resolvedKey = null;
      final interim = _scope;
      if (interim != null && interim.isScoped) {
        _scope = MealAllergenScope(
          household: interim.household,
          isComplete: interim.isComplete,
          portions: interim.portions,
        );
      }
      unawaited(_load(plan, key, ++_loads));
    }
    final home = _scope?.householdVerdicts(plan, _recipeFor) ?? _noMarks;
    _household = _failed
        ? (
            unsafe: home.unsafe,
            unchecked: {
              for (final e in plan.entries) e.id,
            }.difference(home.unsafe),
          )
        : home;
    // What a party's guests need is known without the household's scope.
    final guests = PartyNeedsVerdict.marks(plan, _recipeFor);
    _unsafe = {..._household.unsafe, ...guests.unsafe};
    _unchecked = {
      ..._household.unchecked,
      ...guests.unchecked,
    }.difference(_unsafe);
    final scope = _scope;
    if (scope != null && _resolvedKey == key) {
      final verdicts = scope.lunchboxVerdicts(plan, _recipeFor);
      _unsafeBoxes = verdicts.unsafe;
      _unjudgedBoxes = verdicts.unjudged;
    } else {
      _unsafeBoxes = PartyNeedsVerdict.boxMarks(plan, _recipeFor).unsafe;
      _unjudgedBoxes = plan.lunchboxes.keys.toSet();
    }
  }

  Future<void> _load(WeeklyMenuPlan plan, String key, int load) async {
    MealAllergenScope scope;
    try {
      scope = await _resolve(plan);
    } catch (e) {
      AppLogger.warning('Allergen marks unreadable (${e.runtimeType})');
      // Not retried until [invalidate]: refresh runs on every notify, and a
      // retry there would re-read on every rebuild while the read fails.
      if (_disposed || load != _loads) return;
      _pendingKey = null;
      _scopeKey = key;
      _failed = true;
      _onChanged();
      return;
    }
    if (_disposed || load != _loads) return;
    _scope = scope;
    _failed = false;
    _scopeKey = key;
    _resolvedKey = key;
    _pendingKey = null;
    _onChanged();
  }

  void dispose() {
    _disposed = true;
    _profile?.removeListener(_onProfile);
  }

  /// The week, who is away at each meal, each lunchbox, whether the
  /// per-meal choice is on, the trips laid over the week and whether a dish
  /// has a swap on one person's portion: everything the scope depends on that
  /// this side can see.
  @visibleForTesting
  static String keyFor(
    WeeklyMenuPlan plan, {
    required bool scopeOn,
    String tripKey = '',
  }) {
    final buffer = StringBuffer('${plan.id}|$scopeOn|trips:$tripKey');
    for (final day in DayOfWeek.values) {
      for (final slot in kPresenceSlots) {
        final away = plan.allergenAwayIdsFor(day, slot).toList()..sort();
        if (away.isEmpty) continue;
        buffer.write('|${day.name}.${slot.name}:${away.join(',')}');
      }
    }
    for (final at in BoxSlots.all) {
      final box = plan.lunchboxes[at];
      if (box == null) continue;
      final takers = box.takerIds.toSet().toList()..sort();
      buffer.write(
        '|box.${BoxSlots.keyOf(at)}:${box.source.name}:'
        '${box.recipeIdIn(plan).orEmpty()}:${takers.join(',')}',
      );
    }
    for (final day in DayOfWeek.values) {
      final needs = plan.needsOn(day).toList()..sort();
      if (needs.isNotEmpty) {
        buffer.write('|needs.${day.name}:${needs.join(',')}');
      }
    }
    if (plan.entries.any((e) => e.variants.any((v) => v.isPortionSwap))) {
      buffer.write('|portions');
    }
    return buffer.toString();
  }

  String _keyFor(WeeklyMenuPlan plan) => keyFor(
    plan,
    scopeOn: _scopeOn(),
    tripKey: (_tripKeyFor?.call(plan)).orEmpty(),
  );
}
