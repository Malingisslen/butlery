import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/menu_allergen_trust.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';

/// Whether a dish suits everyone who eats; [unsure] is never placed.
enum DishSuits { yes, no, unsure }

/// The other adults' shared recipes in the household week's suggestion pool
/// (BUT-2561 del 3b, acceptance criterion 8).
///
/// Stricter than the person's own pool on purpose: an own recipe with an
/// unknown verdict may come along under `includeUnknownInMenu`, because its
/// owner can see and fix it; a shared row is judged only by what the index
/// carries, so it comes along only when its tagging is current and complete
/// and every allergen and diet the whole household tracks reads FREE.
abstract final class SharedHouseholdPool {
  /// [own] plus the shared recipes that pass [admit] against the whole
  /// household. [prefs] are the preferences the own pool was filtered by;
  /// when those were narrowed to who is eating ([presentScoped]), the whole
  /// household's are resolved again, since a shared dish is never placed by
  /// the per-meal scope.
  static Future<List<Recipe>> merge(
    List<Recipe> own,
    UserAllergenPreferences prefs,
    OwnProfileReader users, {
    required bool presentScoped,
  }) async {
    final user = users.currentUserProfile;
    final service = ServiceLocator.tryGet<HouseholdRecipePoolService>();
    if (user == null || service == null || !user.isAccountAdult) return own;
    // The whole household's preferences exist only with the household
    // filter on and a household to union; otherwise nothing is shared in.
    final householdService = ServiceLocator.tryGet<HouseholdService>();
    if (user.useHouseholdAllergens && householdService != null) {
      await ensureHouseholdFriendsReady();
    }
    if (!user.useHouseholdAllergens ||
        householdService == null ||
        await householdService.checkHousehold() != true) {
      return own;
    }
    final shared = await service.sharedRecipesFor(user.uid);
    if (shared.isEmpty) return own;
    final household = presentScoped
        ? (await MenuPoolPrefs.resolveHousehold(users)).$1
        : prefs;
    final admitted = admit(
      shared,
      household,
      ownIds: {for (final r in own) r.id},
    );
    if (admitted.isEmpty) return own;
    return [...own, ...admitted];
  }

  /// [menu] without other adults' household-shared recipes ([isShared]):
  /// those may be read inside the household, never saved or sent on as the
  /// person's own menu. Every other dish stays, also one that is not in the
  /// person's library (a friend's shared menu, a deleted recipe).
  static Map<String, List<Recipe>> withoutShared(
    Map<String, List<Recipe>> menu, {
    bool Function(Recipe recipe)? isShared,
  }) {
    final shared = isShared ?? _handedOutByPool;
    return {
      for (final e in menu.entries)
        e.key: [
          for (final r in e.value)
            if (!shared(r)) r,
        ],
    };
  }

  static bool _handedOutByPool(Recipe recipe) =>
      ServiceLocator.tryGet<HouseholdRecipePoolService>()?.handedOut(recipe) ??
      false;

  /// The shared recipes that may be suggested to a household tracking
  /// [prefs]. An id the person already has comes from their own copy.
  static List<Recipe> admit(
    List<Recipe> shared,
    UserAllergenPreferences prefs, {
    required Set<String> ownIds,
  }) {
    final seen = <String>{...ownIds};
    return [
      for (final recipe in shared)
        if (isCurrentAndComplete(recipe) &&
            _everyTrackedKeyFree(recipe, prefs) &&
            seen.add(recipe.id))
          recipe,
    ];
  }

  /// Tagged by today's generator, every row matched, and no baked-in part
  /// missing. Checked even when the household tracks nothing, so a row the
  /// index could not describe never reaches anyone's week.
  static bool isCurrentAndComplete(Recipe recipe) {
    final tags = recipe.tagResult;
    if (tags == null || tags.needsRetagging || tags.coverage < 1.0) {
      return false;
    }
    final parts = recipe.core.embeddedParts;
    if (parts != null &&
        parts.any((p) => p.status != EmbeddedPartStatus.ready)) {
      return false;
    }
    return true;
  }

  /// Whether everyone who shares [prefs] can eat [recipe], as [admit] judges
  /// it, with a no told apart from a doubt. [own] is the person's own recipe,
  /// which needs no complete tagging when nothing at all is tracked.
  static DishSuits suits(
    Recipe recipe,
    UserAllergenPreferences prefs, {
    required bool own,
  }) {
    final statuses = [
      for (final allergen in prefs.trackedAllergens)
        MenuAllergenTrust.effectiveAllergenStatus(recipe, allergen),
      for (final diet in prefs.trackedDietary)
        MenuAllergenTrust.effectiveDietaryStatus(recipe, diet),
    ];
    if (statuses.contains(TriState.contains)) {
      // "Smör eller margarin" reads as contains, yet a choice may free it.
      return recipe.tagResult?.lineChoices != null
          ? DishSuits.unsure
          : DishSuits.no;
    }
    if (own && statuses.isEmpty) return DishSuits.yes;
    return isCurrentAndComplete(recipe) &&
            statuses.every((s) => s == TriState.free)
        ? DishSuits.yes
        : DishSuits.unsure;
  }

  static bool _everyTrackedKeyFree(
    Recipe recipe,
    UserAllergenPreferences prefs,
  ) {
    for (final allergen in prefs.trackedAllergens) {
      if (MenuAllergenTrust.effectiveAllergenStatus(recipe, allergen) !=
          TriState.free) {
        return false;
      }
    }
    for (final diet in prefs.trackedDietary) {
      if (MenuAllergenTrust.effectiveDietaryStatus(recipe, diet) !=
          TriState.free) {
        return false;
      }
    }
    return true;
  }
}
