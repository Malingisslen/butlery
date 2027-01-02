import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu_service.dart' show ChoiceAdmitted;
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/menu/menu_allergen_trust.dart';
import 'package:butlery/services/menu/present_diner_prefs_resolver.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/viewmodels/recipe_list/recipe_choice_filter.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_models.dart';

/// The allergen/dietary preferences the menu pool is filtered by, and the one
/// filter itself.
abstract final class MenuPoolPrefs {
  /// Resolves which allergen/dietary preferences the async pool filters by.
  ///
  /// Priority: present-diner union (opt-in, NON-EMPTY set required — an empty
  /// "no one selected" list must NOT disable filtering) → whole-household
  /// union → the single user's own preferences. Every fall-through lands on a
  /// FILTERED pool, never an unfiltered one.
  static Future<(UserAllergenPreferences, MenuPrefSource)> resolveActive(
    OwnProfileReader userService,
    List<String>? presentMemberIds,
  ) async {
    final present = presentMemberIds;
    if (present != null && present.isNotEmpty) {
      final resolved = await PresentDinerPrefsResolver(
        householdLinksFromLocator(),
      ).resolve(present);
      if (resolved != null) {
        return (
          resolved.preferences,
          resolved.isComplete
              ? MenuPrefSource.present
              : MenuPrefSource.presentIncomplete,
        );
      }
    }
    return resolveHousehold(userService);
  }

  /// The whole-household half of [resolveActive]: household union, or
  /// the single user's own preferences, plus every diner profile. Every
  /// fall-through lands on a FILTERED set, never an unfiltered one. Static so
  /// the per-meal allergen scope (BUT-2362) judges against exactly what
  /// generation filters by.
  static Future<(UserAllergenPreferences, MenuPrefSource)> resolveHousehold(
    OwnProfileReader userService,
  ) async {
    final useHouseholdAllergens =
        userService.currentUserProfile?.useHouseholdAllergens ?? true;
    final ownPrefs = HouseholdService.ownMenuPreferences(
      userService.currentUserProfile,
    );
    final householdService = ServiceLocator.tryGet<HouseholdService>();
    var (prefs, source) = (ownPrefs, MenuPrefSource.singleUser);
    if (useHouseholdAllergens && householdService != null) {
      await ensureHouseholdFriendsReady();
      // Null when it could not be told, which counts as a household: the
      // aggregate then adds the common allergens.
      if (await householdService.checkHousehold() != false) {
        final aggregate = await householdService.aggregateAllergenPreferences();
        (prefs, source) = (
          _withOwn(aggregate.preferences, ownPrefs),
          aggregate.isRosterComplete
              ? MenuPrefSource.household
              : MenuPrefSource.householdIncomplete,
        );
      }
    }
    // Family diner profiles (children) join the union. Without a marked group
    // a stale `false` must not silently drop a child's allergens.
    if (useHouseholdAllergens || householdService?.getHousehold() == null) {
      final withDiners = await PresentDinerPrefsResolver(
        householdLinksFromLocator(),
      ).addHouseholdDiners(prefs);
      if (withDiners != null && withDiners.changed) {
        final complete =
            withDiners.prefs.isComplete && !source.isRosterIncomplete;
        return (
          withDiners.prefs.preferences,
          complete
              ? MenuPrefSource.household
              : MenuPrefSource.householdIncomplete,
        );
      }
    }
    return (prefs, source);
  }

  /// The household read looks the signed-in user up anew, and when that fails
  /// it answers without what they declared.
  static UserAllergenPreferences _withOwn(
    UserAllergenPreferences household,
    UserAllergenPreferences own,
  ) => household.copyWith(
    trackedAllergens: {...household.trackedAllergens, ...own.trackedAllergens},
    trackedDietary: {...household.trackedDietary, ...own.trackedDietary},
    includeUnknownInMenu:
        household.includeUnknownInMenu && own.includeUnknownInMenu,
  );

  /// Filter recipes using explicit prefs — the ONE allergen/dietary filter
  /// for menu pools (household, present-diner, and single-user paths all
  /// land here so the trust guards can't diverge between them).
  ///
  /// Statuses go through [MenuAllergenTrust] (BUT-1464): manual overrides
  /// honoured, stale FREE downgraded to UNKNOWN, stale CONTAINS kept.
  /// A recipe with NO tagResult is functionally UNKNOWN (BUT-1394) and
  /// follows the same `includeUnknownInMenu` opt-out as tagged-but-unknown.
  ///
  /// [unknownSoftCollector], when supplied on the allergen pass, receives the
  /// ids of recipes that were INCLUDED despite an UNKNOWN effective status
  /// for a tracked allergen — the UI marks these (PM condition 2).
  ///
  /// Static so the onboarding sample menu (BUT-2299) filters through the same
  /// guards as a generated menu.
  static List<Recipe> filterByPrefs(
    List<Recipe> recipes,
    UserAllergenPreferences prefs, {
    required bool allergens,
    Set<String>? unknownSoftCollector,
  }) {
    if (allergens) {
      if (!prefs.hasTrackedAllergens) return recipes;
      final tracked = prefs.trackedAllergens;
      final includeUnknown = prefs.includeUnknownInMenu;
      return recipes.where((recipe) {
        var sawUnknown = false;
        for (final allergen in tracked) {
          final status = MenuAllergenTrust.effectiveAllergenStatus(
            recipe,
            allergen,
          );
          if (status == TriState.contains) return false;
          if (status == TriState.unknown) {
            if (!includeUnknown) return false;
            sawUnknown = true;
          }
        }
        if (sawUnknown) unknownSoftCollector?.add(recipe.id);
        return true;
      }).toList();
    } else {
      if (!prefs.hasTrackedDietary) return recipes;
      final tracked = prefs.trackedDietary;
      final includeUnknown = prefs.includeUnknownInMenu;
      return recipes.where((recipe) {
        for (final dietary in tracked) {
          final status = MenuAllergenTrust.effectiveDietaryStatus(
            recipe,
            dietary,
          );
          if (status == TriState.contains) return false;
          if (!includeUnknown && status == TriState.unknown) return false;
        }
        return true;
      }).toList();
    }
  }

  /// BUT-2483: of [recipes], those the allergen pass of [filterByPrefs]
  /// refuses for [prefs] and lets through once the allergens that one read
  /// over everything [prefs] tracks ([AllergenVerdict.forHousehold]) calls
  /// "fritt med val" are set aside; every other allergen is judged as
  /// [filterByPrefs] judges it. Diets are not read here and stay as strict
  /// as [filterByPrefs] keeps them. Such a dish is safe only as cooked with
  /// the picked alternatives, so it belongs only where that choice is saved
  /// on the dish.
  static List<Recipe> admittedByChoice(
    List<Recipe> recipes,
    UserAllergenPreferences prefs,
  ) {
    if (!prefs.hasTrackedAllergens) return const [];
    bool passes(Recipe recipe, Set<String> tracked) => filterByPrefs(
      [recipe],
      prefs.copyWith(trackedAllergens: tracked),
      allergens: true,
    ).isNotEmpty;
    final admitted = <Recipe>[];
    for (final recipe in recipes) {
      if (passes(recipe, prefs.trackedAllergens)) continue;
      final freed = _freedByChoice(recipe, prefs.trackedAllergens);
      if (freed.isEmpty) continue;
      if (passes(recipe, prefs.trackedAllergens.difference(freed))) {
        admitted.add(recipe);
      }
    }
    return admitted;
  }

  /// What [recipe] is free with when [admittedByChoice] lets it through for
  /// [prefs], else null.
  static ChoiceFilterMatch? choiceOn(
    Recipe recipe,
    UserAllergenPreferences prefs,
  ) => admittedByChoice([recipe], prefs).isEmpty
      ? null
      : ChoiceFilterMatch.of(
          AllergenVerdict.forHousehold(
            recipe,
            allergens: prefs.trackedAllergens,
            diets: const {},
          ),
        );

  /// As [admittedByChoice] on a household's week, whose choices are made only
  /// for what is [shared] there (H-82): the choices the week would save must
  /// let the dish through for everything [prefs] tracks, and may stand in for
  /// nothing that is not shared.
  static List<Recipe> admittedByShared(
    List<Recipe> recipes,
    UserAllergenPreferences prefs,
    UserAllergenPreferences shared,
  ) => [
    for (final recipe in recipes)
      if (_freedByShared(recipe, prefs, shared) case final freed
          when freed.isNotEmpty &&
              shared.trackedAllergens.containsAll(freed) &&
              filterByPrefs(
                [recipe],
                prefs.copyWith(
                  trackedAllergens: prefs.trackedAllergens.difference(freed),
                ),
                allergens: true,
              ).isNotEmpty)
        recipe,
  ];

  static Set<String> _freedByShared(
    Recipe recipe,
    UserAllergenPreferences prefs,
    UserAllergenPreferences shared,
  ) {
    final choices = EntryChoiceWriter.choicesFor(
      recipe,
      allergens: shared.trackedAllergens,
      diets: shared.trackedDietary,
    );
    if (choices.isEmpty) return const {};
    final verdict = AllergenVerdict.forEntry(
      recipe,
      choices,
      allergens: prefs.trackedAllergens,
      diets: const {},
    );
    return {
      for (final MapEntry(:key, :value) in verdict.allergens.entries)
        if (value.verdict == ChoiceVerdict.freeWithChoice) key,
    };
  }

  static Set<String> _freedByChoice(Recipe recipe, Set<String> allergens) {
    final verdict = AllergenVerdict.forHousehold(
      recipe,
      allergens: allergens,
      diets: const {},
    );
    return {
      for (final MapEntry(:key, :value) in verdict.allergens.entries)
        if (value.verdict == ChoiceVerdict.freeWithChoice) key,
    };
  }
}

/// BUT-2483: what a suggested week's pool took through
/// [MenuPoolPrefs.admittedByChoice], and the household allergens it was
/// read against, which the week's wish is then read together with.
class ChoicePool {
  ChoicePool._(this.household, this.ids);

  /// [shared] is null on a person's own week ([WeekAdmission.shared]).
  factory ChoicePool.of(
    List<Recipe> removed,
    UserAllergenPreferences prefs, {
    UserAllergenPreferences? shared,
  }) => shared == null
      ? ChoicePool._(prefs.trackedAllergens, {
          for (final r in MenuPoolPrefs.admittedByChoice(removed, prefs)) r.id,
        })
      : ChoicePool._(null, {
          for (final r in MenuPoolPrefs.admittedByShared(
            removed,
            prefs,
            shared,
          ))
            r.id,
        });

  /// Null on a household's week, whose wish never causes a choice (H-82).
  final Set<String>? household;
  final Set<String> ids;

  MenuWeekScope? widen(MenuWeekScope? scope) =>
      household == null ? scope : scope?.withChoiceAllergens(household!);

  /// These dishes together with those [wish] let past the week's wish.
  ChoiceAdmitted withWish(ChoiceAdmitted? wish) => (
    recipeIds: {...ids, ...?wish?.recipeIds},
    wishAllergens: wish?.wishAllergens ?? const {},
  );
}
