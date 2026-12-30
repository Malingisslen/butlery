import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/active_allergens.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/cooking/substitutions.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';

/// Substitutes for one ingredient line, from the table the app ships with
/// ([Substitutions], BUT-2488). Reuses the cached household allergen snapshot
/// when available and never triggers redundant Firestore reads.
class SubstitutionSuggestionService extends BaseService {
  SubstitutionSuggestionService({
    required IngredientLookupService lookupService,
    required SubstitutionSafetyFilter safetyFilter,
    required UserAllergenPreferences Function() avoided,
    Future<UserAllergenPreferences?> Function()? householdAvoided,
  }) : _lookupService = lookupService,
       _safetyFilter = safetyFilter,
       _avoided = avoided,
       _householdAvoided = householdAvoided;

  final IngredientLookupService _lookupService;
  final SubstitutionSafetyFilter _safetyFilter;

  /// What the person (and any already-cached household) tracks, asked each
  /// time so a change counts at once.
  final UserAllergenPreferences Function() _avoided;

  /// Optional async supplier for household diner profiles and valid shares
  /// when the cache is cold; returns immediately from cache once loaded.
  final Future<UserAllergenPreferences?> Function()? _householdAvoided;

  /// The most suggestions a sheet or the voice is given.
  static const int maxSuggestions = 3;

  @override
  String get serviceName => 'SubstitutionSuggestionService';

  /// The best substitutes for [ingredientName] the household can eat, at most
  /// [maxSuggestions]. Empty when the table has none, and when the line names
  /// anything but one known food: a swap replaces the line's whole name, so
  /// "grädde och salt" would lose its salt. Never throws.
  Future<List<IngredientSubstitution>> suggestFor(String ingredientName) =>
      suggestForAvoided(ingredientName);

  /// [suggestFor] widened with any caller-known [extraAvoided] preferences
  /// and party [guestNeeds] so a long-press or voice suggestion never offers
  /// something a child, household member or guest cannot eat (BUT-2785).
  Future<List<IngredientSubstitution>> suggestForAvoided(
    String ingredientName, {
    UserAllergenPreferences? extraAvoided,
    Set<String> guestNeeds = const {},
  }) async {
    if (ingredientName.trim().isEmpty) return const [];
    try {
      final read = await _lookupService.lookupFromRaw([ingredientName]);
      final line = read.lines.singleOrNull;
      if (line == null || !line.known || line.names.length != 1) {
        return const [];
      }
      final food = line.ingredients.singleOrNull;
      if (food == null) return const [];
      final own = _avoided();
      final household = await _householdAvoided?.call();
      final avoided = mergeActiveAllergens(
        own: own,
        household: household,
        extra: extraAvoided,
        guestNeeds: guestNeeds,
      );
      final kept = await _safetyFilter.allowedFor(
        candidates: [
          for (final row in Substitutions.forFood(food.id)) row.suggestion,
        ],
        allergenKeys: avoided.trackedAllergens,
        dietKeys: avoided.trackedDietary,
      );
      return List.unmodifiable(kept.take(maxSuggestions));
    } catch (e) {
      AppLogger.warning(
        'Substitution lookup failed (${e.runtimeType})',
        serviceName,
      );
      return const [];
    }
  }
}
