import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/household_recipe_index_repository.dart';

/// The recipes the other adults in the person's household share with it
/// (BUT-2561 del 3b), for the household week's suggestions.
///
/// Only for a person who plans in a household week: [householdIdFor] answers
/// null with the feature flag off or with no household week, and then
/// nothing is read. Otherwise one household read and one index read per
/// other sharing adult, each kept for [cacheFor]. Any failure means no
/// shared recipes, never a failed suggestion.
class HouseholdRecipePoolService extends BaseService {
  HouseholdRecipePoolService({
    required Future<String?> Function(String userId) householdIdFor,
    required Future<Household?> Function(String householdId) readHousehold,
    required HouseholdRecipeIndexRepository indexRepository,
    this.cacheFor = const Duration(minutes: 5),
  }) : _householdIdFor = householdIdFor,
       _readHousehold = readHousehold,
       _index = indexRepository;

  final Future<String?> Function(String userId) _householdIdFor;
  final Future<Household?> Function(String householdId) _readHousehold;
  final HouseholdRecipeIndexRepository _index;
  final Duration cacheFor;
  final Set<String> _handedOut = {};

  @override
  String get serviceName => 'HouseholdRecipePoolService';

  /// The other adults' shared recipes for [userId]'s household week, or
  /// empty. A recipe id the same owner lists twice comes once.
  Future<List<Recipe>> sharedRecipesFor(String userId) async {
    final recipes = await executeServiceOperation<List<Recipe>>(
      () => _read(userId),
      operationName: 'sharedRecipesFor',
      defaultValue: const [],
    );
    return recipes ?? const [];
  }

  Future<List<Recipe>> _read(String userId) async {
    final householdId = await _householdIdFor(userId);
    if (householdId == null) return const [];
    final household = await getCachedOrExecute<Household?>(
      'household_$householdId',
      () => _readHousehold(householdId),
      cacheDuration: cacheFor,
    );
    if (household == null || !household.isMember(userId)) return const [];
    final out = <Recipe>[];
    final seen = <String>{};
    for (final ownerId in household.recipeSharerIds) {
      if (ownerId == userId || !household.isMember(ownerId)) continue;
      final shared = await getCachedOrExecute<List<Recipe>>(
        'index_$ownerId',
        () => _index.readSharedRecipes(ownerId),
        cacheDuration: cacheFor,
      );
      for (final recipe in shared ?? const <Recipe>[]) {
        final key = '$ownerId/${recipe.id}';
        if (seen.add(key)) {
          _handedOut.add(key);
          out.add(recipe);
        }
      }
    }
    return out;
  }

  /// Whether [recipe] is another adult's shared recipe this service handed
  /// out, by owner and id. Kept after [invalidate], so a dish suggested
  /// before sharing was turned off is still recognised.
  bool handedOut(Recipe recipe) =>
      _handedOut.contains('${recipe.ownerUid}/${recipe.id}');

  /// Counts another member's recipe [recipeId] of [ownerId] as handed out,
  /// as [sharedRecipesFor] does its rows: a dish wish read from its owner
  /// (hushållet del 6b) may go into the household week, never into a menu
  /// the person saves or sends as their own.
  void markHandedOut(String ownerId, String recipeId) =>
      _handedOut.add('$ownerId/$recipeId');

  /// Drops what was read, after the person's own sharing changed or the
  /// household may have.
  void invalidate() => clearAllCache();
}
