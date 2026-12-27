// lib/viewmodels/menu/manual_add_check.dart

import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';

/// What a recipe placed in the menu by hand conflicts with.
class ManualAddFinding {
  final Recipe recipe;

  /// Tracked allergens the recipe contains.
  final List<String> containsAllergens;

  /// Tracked allergens nobody has settled for this recipe.
  final List<String> uncheckedAllergens;

  /// Diets a party's guests keep to that the recipe breaks, and those nobody
  /// has settled for it (BUT-2546). Their allergens are in the lists above.
  final List<String> brokenDiets;
  final List<String> uncheckedDiets;

  /// Someone in the household dislikes an ingredient in the recipe.
  final bool disliked;

  const ManualAddFinding({
    required this.recipe,
    required this.containsAllergens,
    required this.uncheckedAllergens,
    required this.disliked,
    this.brokenDiets = const [],
    this.uncheckedDiets = const [],
  });

  /// An unchecked allergen alone does not stop the add: the card and the
  /// detail already say "Ej kontrollerat", and asking about every untagged
  /// recipe would teach people to tap through the question.
  bool get needsConfirmation =>
      containsAllergens.isNotEmpty || brokenDiets.isNotEmpty || disliked;

  bool get isEmpty =>
      containsAllergens.isEmpty &&
      uncheckedAllergens.isEmpty &&
      brokenDiets.isEmpty &&
      uncheckedDiets.isEmpty &&
      !disliked;
}

/// Checks recipes a person places in the menu by hand against the household's
/// allergies and dislikes, with the same verdict the generator uses. The
/// generator filters on its own; a manual add used to skip every check.
class ManualAddCheck {
  /// The seams default to the live household reads; tests replace them.
  const ManualAddCheck({
    Future<UserAllergenPreferences> Function()? householdPrefs,
    UserAllergenPreferences Function()? ownPrefs,
    Future<Map<String, Set<String>>> Function()? readDislikes,
  }) : _householdPrefs = householdPrefs,
       _ownPrefs = ownPrefs,
       _readDislikes = readDislikes;

  final Future<UserAllergenPreferences> Function()? _householdPrefs;
  final UserAllergenPreferences Function()? _ownPrefs;
  final Future<Map<String, Set<String>>> Function()? _readDislikes;

  /// Findings for the recipes that conflict. Allergen preferences come from the
  /// same household resolution as generation; when that read fails the check
  /// falls back to the common-allergen safety floor, never to no check. A failed
  /// dislikes read leaves dislikes out, since a dislike is not a safety control.
  Future<List<ManualAddFinding>> check(
    List<Recipe> recipes, {
    Set<String> guestNeeds = const {},
  }) async {
    if (recipes.isEmpty) return const [];
    UserAllergenPreferences prefs;
    try {
      prefs = await (_householdPrefs ?? _liveHouseholdPrefs)();
    } catch (e) {
      AppLogger.error('Manual add: household allergens unreadable', e);
      prefs = HouseholdService.widenWithSafetyFloor(
        (_ownPrefs ?? _liveOwnPrefs)(),
      );
    }
    Map<String, Set<String>> dislikesByMember;
    try {
      dislikesByMember =
          await (_readDislikes ??
              MealDislikesResolver(householdLinksFromLocator()).readDislikes)();
    } catch (e) {
      AppLogger.warning('Manual add: dislikes unreadable ($e)');
      dislikesByMember = const {};
    }
    return findingsFor(
      recipes,
      prefs: prefs,
      dislikes: MealDislikes(dislikesByMember: dislikesByMember, plan: null),
      guestNeeds: guestNeeds,
    );
  }

  static Future<UserAllergenPreferences> _liveHouseholdPrefs() async {
    final (prefs, _) = await MenuGenerator.resolveHouseholdPrefs(
      ServiceLocator.get<OwnProfileReader>(),
    );
    return prefs;
  }

  static UserAllergenPreferences _liveOwnPrefs() =>
      HouseholdService.ownMenuPreferences(
        ServiceLocator.tryGet<OwnProfileReader>()?.currentUserProfile,
      );

  static List<ManualAddFinding> findingsFor(
    List<Recipe> recipes, {
    required UserAllergenPreferences prefs,
    required MealDislikes dislikes,
    Set<String> guestNeeds = const {},
  }) {
    final findings = <ManualAddFinding>[];
    for (final recipe in recipes) {
      final finding = findingAt(
        recipe,
        prefs: prefs,
        dislikes: dislikes,
        day: DayOfWeek.mon,
        slot: mapMealTypeToSlot(recipe.mealType),
        guestNeeds: guestNeeds,
      );
      if (!finding.isEmpty) findings.add(finding);
    }
    return findings;
  }

  /// The same verdict for one placed dish (BUT-2522): [prefs] are what the
  /// people eating that meal avoid, [guestNeeds] what the food at a party must
  /// be, and dislikes are judged at that meal.
  static ManualAddFinding findingAt(
    Recipe recipe, {
    required UserAllergenPreferences prefs,
    required MealDislikes dislikes,
    required DayOfWeek day,
    required MealSlot slot,
    Set<String> guestNeeds = const {},
  }) {
    final contains = <String>{};
    final unchecked = <String>{};
    final brokenDiets = <String>[];
    final uncheckedDiets = <String>[];
    for (final allergen in prefs.trackedAllergens) {
      final status = AllergenVerdict.forAllergen(recipe, allergen).effective;
      if (status == TriState.contains) contains.add(allergen);
      if (status == TriState.unknown) unchecked.add(allergen);
    }
    final guests = PartyNeedsVerdict.judge(recipe, needs: guestNeeds);
    for (final MapEntry(key: need, value: state) in guests.entries) {
      final diet = PartyNeeds.diets.contains(need);
      switch (state) {
        case PartyNeedState.free:
          break;
        case PartyNeedState.contains:
          diet ? brokenDiets.add(need) : contains.add(need);
        case PartyNeedState.unchecked:
          diet ? uncheckedDiets.add(need) : unchecked.add(need);
      }
    }
    return ManualAddFinding(
      recipe: recipe,
      containsAllergens: contains.toList()..sort(),
      uncheckedAllergens: unchecked.difference(contains).toList()..sort(),
      brokenDiets: brokenDiets..sort(),
      uncheckedDiets: uncheckedDiets..sort(),
      disliked: dislikes.avoids(recipe, day, slot),
    );
  }
}
