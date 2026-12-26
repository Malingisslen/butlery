// lib/viewmodels/hem/hem_suggestion_pool.dart
//
// The recipes Hem may suggest or swap a planned dish to, and the household
// preferences they are filtered for (HemViewModel).
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';

/// Dinners quicker than this are what a suggestion prefers ("snabblaga").
const int hemQuickMinutes = 45;

/// [library] for the week [plan]: on a household's week without the recipes the
/// person is only invited to, which the other members cannot open (BUT-2660).
List<Recipe> hemLibraryFor(WeeklyMenuPlan? plan, List<Recipe> library) =>
    plan?.householdId == null || library.every((r) => r.invitation == null)
    ? library
    : [
        for (final r in library)
          if (r.invitation == null) r,
      ];

/// The household-safe recipes, in a stable order: those that pass the
/// menu's allergen and dietary filter for [prefs] with an unknown status
/// counted as unsafe whatever the household's own "include unknown" choice
/// is.
List<Recipe> hemSafeRecipes(
  List<Recipe> library,
  UserAllergenPreferences prefs,
) {
  final strict = UserAllergenPreferences(
    trackedAllergens: prefs.trackedAllergens,
    trackedDietary: prefs.trackedDietary,
    includeUnknownInMenu: false,
  );
  final allergenSafe = MenuGenerator.filterByPrefs(
    library,
    strict,
    allergens: true,
  );
  return MenuGenerator.filterByPrefs(
      allergenSafe,
      strict,
      allergens: false,
    ).where((r) => r.title.trim().isNotEmpty).toList()
    ..sort((a, b) => a.id.compareTo(b.id));
}

/// Quick dishes ([hemQuickMinutes] or less) of [safe] alone when there are
/// any, so the suggestion is something that can be cooked tonight.
List<Recipe> hemQuickFirst(List<Recipe> safe) {
  final quick = safe.where((r) {
    final minutes = r.timeMinutes;
    return minutes != null && minutes <= hemQuickMinutes;
  }).toList();
  return quick.isNotEmpty ? quick : safe;
}

/// The recipes row 3 may suggest.
List<Recipe> hemSuggestionPool(
  List<Recipe> library,
  UserAllergenPreferences prefs,
) => hemQuickFirst(hemSafeRecipes(library, prefs));

/// One reading of the safe recipes ([hemSafeRecipes]) and what is suggested
/// from them.
class HemSuggestions {
  HemSuggestions(this.safe) : pool = hemQuickFirst(safe);

  final List<Recipe> safe;

  /// [hemQuickFirst] of [safe].
  final List<Recipe> pool;

  String? _takenOff;
  List<Recipe> _standIns = const [];

  /// What to suggest from when [takenOff] left tonight: [pool], unless it
  /// holds nothing else; then the recipe is left out before the quick ones
  /// are preferred, so slower safe recipes stand in.
  List<Recipe> without(String? takenOff) {
    if (takenOff == null || pool.any((r) => r.id != takenOff)) return pool;
    if (_takenOff != takenOff) {
      _takenOff = takenOff;
      final rest = hemQuickFirst([
        for (final r in safe)
          if (r.id != takenOff) r,
      ]);
      // The same list each time, as the expiry ranking is read once per list.
      _standIns = rest.isEmpty ? pool : rest;
    }
    return _standIns;
  }
}

/// The recipe at [step] of [ordered]. With [without], the recipe taken off
/// tonight, it is left out and the pick stands in for tonight; when nothing
/// else is there, the pick is from all of [ordered] and does not.
({Recipe recipe, bool forTonight}) hemPickSuggestion(
  List<Recipe> ordered,
  int step, {
  String? without,
}) {
  final others = without == null
      ? const <Recipe>[]
      : [
          for (final r in ordered)
            if (r.id != without) r,
        ];
  final list = others.isEmpty ? ordered : others;
  return (recipe: list[step % list.length], forTonight: others.isNotEmpty);
}

/// The household's [prefs] when everyone's allergies are known, else null:
/// with someone unknown no suggestion is safe.
UserAllergenPreferences? hemPrefsOrNull(
  UserAllergenPreferences prefs,
  MenuPrefSource source,
) => source.isRosterIncomplete ? null : prefs;

/// The preferences a suggestion is made for: the household's, or null when
/// the profile is not loaded, the roster is incomplete or the read fails.
Future<UserAllergenPreferences?> hemHouseholdPrefs(
  OwnProfileReader userService, {
  Future<(UserAllergenPreferences, MenuPrefSource)> Function(OwnProfileReader)
      resolve =
      MenuGenerator.resolveHouseholdPrefs,
}) async {
  try {
    if (userService.currentUserProfile == null) return null;
    final (prefs, source) = await resolve(userService);
    return hemPrefsOrNull(prefs, source);
  } catch (_) {
    return null;
  }
}

/// The pantry items that expire soon ([PantryExpiryStatus.expiringSoon]).
/// Expired items are not counted.
List<PantryItem> hemExpiringSoon(Iterable<PantryItem> items) => [
  for (final item in items)
    if (item.expiryStatus == PantryExpiryStatus.expiringSoon) item,
];

/// [pool] reordered so recipes using what of [expiring] expires soonest come
/// first ([RecipePantryCheck.soonestExpiryIn]); recipes using none of it
/// follow, and ties keep [pool]'s order. Null when no recipe uses any. Only
/// reorders: the result holds exactly [pool]'s recipes, so the allergen
/// filter that made the pool still decides what may be suggested.
Future<List<Recipe>?> hemRankByExpiry(
  List<Recipe> pool,
  List<PantryItem> expiring,
) async {
  if (expiring.isEmpty) return null;
  final soonestOf = RecipePantryCheck.soonestExpiryIn(expiring);
  final soonest = <int?>[];
  for (final (i, recipe) in pool.indexed) {
    // A large library must not hold up the frames.
    if (i > 0 && i % _rankBatch == 0) await Future<void>.delayed(Duration.zero);
    soonest.add(soonestOf(recipe));
  }
  if (soonest.every((days) => days == null)) return null;
  // Sorting indices with the index as last key keeps ties in pool order
  // whether or not List.sort is stable.
  final order = List<int>.generate(pool.length, (i) => i)
    ..sort((a, b) {
      final da = soonest[a];
      final db = soonest[b];
      if (da != db) {
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      }
      return a.compareTo(b);
    });
  return [for (final i in order) pool[i]];
}

const int _rankBatch = 10;

/// The order row 3 suggests from: the pool ranked by [hemRankByExpiry],
/// read once per pool.
class HemExpiryRanking {
  HemExpiryRanking(this._pantry);

  final Future<List<PantryItem>> Function() _pantry;
  List<Recipe>? _pool;
  List<Recipe>? _ranked;

  /// [pool] ranked, or null when no recipe in it uses a pantry item that
  /// expires soon or the pantry cannot be read: the suggestion then rotates
  /// by day as before.
  Future<List<Recipe>?> rankedFor(List<Recipe> pool) async {
    if (identical(pool, _pool)) return _ranked;
    List<Recipe>? ranked;
    try {
      ranked = await hemRankByExpiry(pool, hemExpiringSoon(await _pantry()));
    } catch (_) {
      // The ranking is a preference; without it the suggestion stands.
    }
    _pool = pool;
    _ranked = ranked;
    return ranked;
  }
}

/// The day's place in the pool: the same dish all day, a new one tomorrow.
int hemDayNumber(DateTime today) => DateTime.utc(
  today.year,
  today.month,
  today.day,
).difference(DateTime.utc(2026)).inDays;
