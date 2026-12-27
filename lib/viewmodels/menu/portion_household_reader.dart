import 'package:clock/clock.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/present_diner_prefs_resolver.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';

/// Reads what [PortionHousehold] needs, at most once per five minutes and
/// household. With the household's setting off that is one document.
class PortionHouseholdReader {
  PortionHouseholdReader({
    required UserProfile? Function() ownProfile,
    HouseholdLinks Function()? links,
    HouseholdChoiceSources? sources,
  }) : _ownProfile = ownProfile,
       _links = links ?? householdLinksFromLocator,
       _sources = sources ?? HouseholdChoiceSources(links: links);

  final UserProfile? Function() _ownProfile;
  final HouseholdLinks Function() _links;
  final HouseholdChoiceSources _sources;

  final Map<String, ({DateTime at, int started, PortionHousehold value})>
  _cache = {};
  final Map<String, Future<PortionHousehold?>> _inFlight = {};
  int _generation = 0;
  int _started = 0;
  String? _readAs;

  /// Forgets what was read, for when the setting or someone's list changed.
  void invalidate() {
    _generation++;
    _cache.clear();
    _inFlight.clear();
    _sources.invalidate();
  }

  /// For [plan]'s meals, or null when it could not be read: then nobody may
  /// say which portion is whose. Not read at all while the feature is off and
  /// the week holds no such swap. [fresh] is for an allergen verdict, which
  /// reads the household anew: with such a swap in the week the people are then
  /// read again too, so the two never disagree about who avoids what.
  Future<PortionHousehold?> forPlan(WeeklyMenuPlan plan, {bool fresh = false}) {
    final carries = carriesSwap(plan);
    return carries || isOn
        ? read(plan.householdId, carries: carries, fresh: fresh && carries)
        : Future.value(PortionHousehold.off);
  }

  /// Whether [plan] holds a swap on someone's portion.
  static bool carriesSwap(WeeklyMenuPlan plan) =>
      plan.entries.any((e) => e.variants.any((v) => v.isPortionSwap));

  bool get isOn =>
      _links().featureFlags()?.isEnabled(FeatureFlags.enablePortionSwaps) ??
      false;

  /// The last answer for [plan]'s week, however old. Never reads.
  PortionHousehold? latest(WeeklyMenuPlan plan) {
    final uid = _links().currentUserId();
    return uid == null ? null : _cache[_keyOf(uid, plan.householdId)]?.value;
  }

  /// Whether [value] says who has a need, where the week [carries] a swap.
  static bool _answers(PortionHousehold value, bool carries) =>
      value.readAt != null || !carries;

  static String _keyOf(String uid, String? weekHouseholdId) =>
      '$uid\u0000${weekHouseholdId.orEmpty()}';

  /// [weekHouseholdId] is null on a person's own week. With the setting off
  /// people are read only when the week [carries] such a swap, to tell whether
  /// anyone still has the need it names.
  Future<PortionHousehold?> read(
    String? weekHouseholdId, {
    bool carries = false,
    bool fresh = false,
  }) {
    final uid = _links().currentUserId();
    if (uid == null) return Future.value();
    if (uid != _readAs) {
      // [_sources] says who is "you", and is kept by household alone.
      invalidate();
      _readAs = uid;
    }
    final key = _keyOf(uid, weekHouseholdId);
    final hit = _cache[key];
    if (!fresh &&
        hit != null &&
        _answers(hit.value, carries) &&
        clock.now().difference(hit.at) <= HouseholdChoiceSources.ttl) {
      return Future.value(hit.value);
    }
    // An ordinary read beside a fresh one could take older people from memory
    // and end last, so it waits for the fresh one and reads only if that fails.
    if (!fresh) {
      if (_inFlight[_flightOf(key, carries: true, fresh: true)]
          case final fresher?) {
        return fresher.then(
          (value) => value ?? read(weekHouseholdId, carries: carries),
        );
      }
    }
    final flight = _flightOf(key, carries: carries, fresh: fresh);
    return _inFlight[flight] ??= _start(
      key,
      flight,
      () => _read(uid, weekHouseholdId, carries, fresh),
      carries: carries,
    );
  }

  static String _flightOf(
    String key, {
    required bool carries,
    required bool fresh,
  }) => '$key $carries $fresh';

  /// Runs [reading] and keeps what it says, unless a read that began later has
  /// already answered: that answer is then this one's too.
  Future<PortionHousehold?> _start(
    String key,
    String flight,
    Future<PortionHousehold?> Function() reading, {
    required bool carries,
  }) {
    final generation = _generation;
    final started = ++_started;
    return reading()
        .then((value) {
          if (value == null || generation != _generation) return value;
          final kept = _cache[key];
          if (kept != null &&
              kept.started > started &&
              (_answers(kept.value, carries) || value.on)) {
            return kept.value;
          }
          _cache[key] = (at: clock.now(), started: started, value: value);
          return value;
        })
        .whenComplete(() {
          if (generation == _generation) _inFlight.remove(flight);
        });
  }

  Future<PortionHousehold?> _read(
    String uid,
    String? weekHouseholdId,
    bool carries,
    bool fresh,
  ) async {
    final links = _links();
    final households = links.households();
    if (households == null) return null;
    try {
      final household = weekHouseholdId == null
          ? await households.getActiveForUser(uid)
          : (await households.getForUser(
              uid,
            )).where((h) => h.id == weekHouseholdId).firstOrNull;
      if (household == null) {
        // Offline an empty answer is no error, so it takes nothing away.
        return weekHouseholdId == null ? PortionHousehold.off : null;
      }
      final on = household.mealFit == MealFit.personSwap;
      if (!on && !carries) return PortionHousehold.off;
      final profile = _ownProfile();
      final (snapshot, people) = await (
        _sources.ensure(household.id, fresh: fresh),
        PresentDinerPrefsResolver(links).everyone(
          householdAccountIds: household.memberUserIds,
        ),
      ).wait;
      if (snapshot == null || people == null) return null;
      return PortionHousehold(
        on: on,
        readAt: snapshot.readAt,
        people: people,
        eaters: [
          for (final s in snapshot.sources)
            // On their own week the person's own list counts instead.
            if (!(s.isSelf && weekHouseholdId == null))
              if (s.memberId case final id?
                  when !s.unanswered &&
                      (s.allergens.isNotEmpty || s.diets.isNotEmpty))
                PortionEater(
                  memberId: id,
                  allergens: s.allergens,
                  diets: s.diets,
                  name: s.name,
                  isSelf: s.isSelf,
                ),
          if (weekHouseholdId == null && profile != null && profile.uid == uid)
            if (profile.allergenPreferences case final own?)
              PortionEater(
                memberId: uid,
                allergens: own.trackedAllergens,
                diets: own.trackedDietary,
                isSelf: true,
              ),
        ],
      );
    } catch (e) {
      AppLogger.warning('Portion household read failed (${e.runtimeType})');
      return null;
    }
  }
}
