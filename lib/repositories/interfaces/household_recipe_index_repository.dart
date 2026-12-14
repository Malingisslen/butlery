import 'package:butlery/models/recipe_unified.dart';

/// What `setHouseholdRecipeShare` answered (BUT-2561 del 3b).
class HouseholdRecipeShareResult {
  const HouseholdRecipeShareResult({
    required this.on,
    required this.householdIds,
    required this.indexReady,
  });

  /// Whether the caller now shares with the household the call named.
  final bool on;

  /// Every household the caller shares with after the call.
  final List<String> householdIds;

  /// False when the server could not finish building the index in the call;
  /// the next recipe edit or the Monday pass builds it.
  final bool indexReady;
}

/// Another adult's shared recipe collection, as the household's menu
/// suggestions read it (BUT-2561 del 3b): `recipe_household_index/{ownerId}`,
/// one document per sharing adult, written only by the server. Turning the
/// sharing on or off goes through the `setHouseholdRecipeShare` callable.
abstract class HouseholdRecipeIndexRepository {
  /// The recipes [ownerId] shares with a household the caller is an adult
  /// member of, each stamped with [ownerId] as its creator. Empty when the
  /// owner shares nothing with the caller, the index has a schema this app
  /// does not know, or the read is refused. Throws on any other failure.
  Future<List<Recipe>> readSharedRecipes(String ownerId);

  /// Turns sharing the caller's recipes with [householdId] on or off.
  Future<HouseholdRecipeShareResult> setShare({
    required String householdId,
    required bool on,
  });
}
