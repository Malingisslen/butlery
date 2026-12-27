// lib/viewmodels/menu/manual_add_check.dart

import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:butlery/viewmodels/menu/weekly_lunchboxes.dart';

/// A dish on its way to a meal, as it is cooked there.
class PlacedDish {
  /// [recipe] as written.
  PlacedDish.written(Recipe this.recipe)
    : title = recipe.title,
      variants = const [],
      alreadyCooked = false;

  /// [entry]'s dish with its choices and swaps. A recipe [recipeFor] cannot
  /// find leaves the title the week keeps.
  PlacedDish.ofEntry(
    WeeklyMenuPlanEntry entry,
    Recipe? Function(String recipeId) recipeFor,
  ) : recipe = recipeFor(entry.recipeId),
      title = recipeFor(entry.recipeId)?.title ?? entry.recipeTitle,
      variants = entry.variants,
      alreadyCooked = false;

  /// The dish in [box], which stands or is to stand in [plan].
  factory PlacedDish.ofBox(
    Lunchbox box,
    WeeklyMenuPlan plan,
    Recipe? Function(String recipeId) recipeFor,
  ) => PlacedDish._(
    recipe: WeeklyLunchboxes.recipeOf(box, plan, recipeFor),
    title: WeeklyLunchboxes.titleOf(box, plan, recipeFor).orEmpty(),
    variants: box.variantsIn(plan),
    alreadyCooked: true,
  );

  const PlacedDish._({
    required this.recipe,
    required this.title,
    required this.variants,
    required this.alreadyCooked,
  });

  /// As written, or null when it is not read on this phone.
  final Recipe? recipe;

  /// Empty for a box without a dish.
  final String title;
  final List<EntryVariant> variants;

  /// Food in a box: see `SwappedRows.read`.
  final bool alreadyCooked;
}

/// What a dish placed in the menu by hand conflicts with.
class ManualAddFinding {
  /// Null for a dish whose recipe is not read on this phone.
  final Recipe? recipe;

  /// The name of a dish without a [recipe].
  final String? storedTitle;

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
  }) : storedTitle = null;

  /// A dish nobody can check here, at a meal whose guests need [needs].
  ManualAddFinding.unread(String this.storedTitle, Set<String> needs)
    : recipe = null,
      containsAllergens = const [],
      uncheckedAllergens = [...needs.difference(PartyNeeds.diets)]..sort(),
      brokenDiets = const [],
      uncheckedDiets = [...needs.intersection(PartyNeeds.diets)]..sort(),
      disliked = false;

  String get title => recipe?.title ?? storedTitle.orEmpty();

  /// An unchecked allergen alone does not stop the add: the card and the
  /// detail already say "Ej kontrollerat", and asking about every untagged
  /// recipe would teach people to tap through the question. A dish without its
  /// recipe has no card to read, so it is asked about.
  bool get needsConfirmation =>
      containsAllergens.isNotEmpty ||
      brokenDiets.isNotEmpty ||
      disliked ||
      recipe == null;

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
  }) => checkDishes(
    recipes.map(PlacedDish.written).toList(),
    guestNeeds: guestNeeds,
  );

  /// [check] for dishes with their choices and swaps, whose recipes may not be
  /// read here. Such a one is only a finding where [guestNeeds] says something.
  Future<List<ManualAddFinding>> checkDishes(
    List<PlacedDish> dishes, {
    Set<String> guestNeeds = const {},
  }) async {
    if (guestNeeds.isEmpty && dishes.every((d) => d.recipe == null)) {
      return const [];
    }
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
    return findingsOf(
      dishes,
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
  }) => findingsOf(
    recipes.map(PlacedDish.written).toList(),
    prefs: prefs,
    dislikes: dislikes,
    guestNeeds: guestNeeds,
  );

  static List<ManualAddFinding> findingsOf(
    List<PlacedDish> dishes, {
    required UserAllergenPreferences prefs,
    required MealDislikes dislikes,
    Set<String> guestNeeds = const {},
  }) {
    final findings = <ManualAddFinding>[];
    for (final dish in dishes) {
      final recipe = dish.recipe;
      if (recipe == null) {
        if (guestNeeds.isNotEmpty) {
          findings.add(ManualAddFinding.unread(dish.title, guestNeeds));
        }
        continue;
      }
      final finding = findingAt(
        recipe,
        prefs: prefs,
        dislikes: dislikes,
        day: DayOfWeek.mon,
        slot: mapMealTypeToSlot(recipe.mealType),
        guestNeeds: guestNeeds,
        variants: dish.variants,
        alreadyCooked: dish.alreadyCooked,
      );
      if (!finding.isEmpty) findings.add(finding);
    }
    return findings;
  }

  /// The same verdict for one placed dish (BUT-2522): [prefs] are what the
  /// people eating that meal avoid, [guestNeeds] what the food at a party must
  /// be, and dislikes are judged at that meal. [variants] are its choices and
  /// swaps there, read as the week's own marks read them: a choice does not
  /// free food that is [alreadyCooked].
  static ManualAddFinding findingAt(
    Recipe recipe, {
    required UserAllergenPreferences prefs,
    required MealDislikes dislikes,
    required DayOfWeek day,
    required MealSlot slot,
    Set<String> guestNeeds = const {},
    List<EntryVariant> variants = const [],
    bool alreadyCooked = false,
  }) {
    final contains = <String>{};
    final unchecked = <String>{};
    final brokenDiets = <String>[];
    final uncheckedDiets = <String>[];
    final cooked = SwappedDish.asCooked(
      recipe,
      variants,
      alreadyCooked: alreadyCooked,
    );
    final chosen = alreadyCooked || variants.isEmpty
        ? null
        : AllergenVerdict.forEntry(
            cooked.recipe,
            variants,
            allergens: prefs.trackedAllergens,
            diets: const {},
          ).allergens;
    for (final allergen in prefs.trackedAllergens) {
      if (chosen?[allergen]?.verdict == ChoiceVerdict.freeWithChoice) continue;
      final status = AllergenVerdict.forAllergen(
        cooked.recipe,
        allergen,
      ).effective;
      if (status == TriState.contains) {
        contains.add(allergen);
      } else if (status == TriState.unknown || !cooked.settled) {
        unchecked.add(allergen);
      }
    }
    final guests = PartyNeedsVerdict.judge(
      recipe,
      needs: guestNeeds,
      variants: variants,
      alreadyCooked: alreadyCooked,
    );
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
      disliked: dislikes.avoids(cooked.recipe, day, slot),
    );
  }
}
