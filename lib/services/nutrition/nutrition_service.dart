import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/nutrition/nutrition_amount_choice.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_meaning.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';

NutritionTable _parseNutritionTable((String, String) jsons) =>
    NutritionTable.fromJsonStrings(
      foodsJson: jsons.$1,
      matchingJson: jsons.$2,
    );

/// Nutrition values for a recipe (BUT-643), computed on the device from
/// Livsmedelsverket's bundled table and the household's own food choices.
///
/// Registered in the user scope, so the cached choices belong to one signed-in
/// user and go with the scope on sign-out.
class NutritionService extends BaseService {
  NutritionService({
    required HouseholdRepository householdRepository,
    required String? Function() currentUserId,
    PortionSize Function()? portionSize,
    Future<Map<String, IngredientData>> Function()? meanings,
    AssetBundle? bundle,
  }) : _households = householdRepository,
       _currentUserId = currentUserId,
       _portionSize = portionSize ?? (() => PortionSize.normal),
       _meanings = meanings ?? (() async => const {}),
       _bundle = bundle ?? rootBundle;

  static const String foodsAsset = 'assets/data/livsmedel_naring.json';
  static const String matchingAsset = 'assets/data/naring_matchning.json';

  final HouseholdRepository _households;

  // The auth handle: the household repository refuses any caller that is not
  // the named user.
  final String? Function() _currentUserId;

  // The signed-in user's setting, read from their profile at each summary,
  // so a change counts on the next one without a read of its own.
  final PortionSize Function() _portionSize;

  // What the household says unknown ingredients are, kept in memory by
  // `HouseholdMeaningService`.
  final Future<Map<String, IngredientData>> Function() _meanings;
  final AssetBundle _bundle;

  Future<NutritionTable>? _table;

  // One household read per session; a write updates it in place.
  Map<String, int>? _choices;
  Map<String, NutritionAmountChoice>? _amounts;
  String? _householdId;

  @override
  String get serviceName => 'NutritionService';

  String? get _userId => _currentUserId();

  Future<NutritionTable> table() => _table ??= _loadTable().catchError((
    Object error,
    StackTrace stack,
  ) {
    _table = null;
    Error.throwWithStackTrace(error, stack);
  });

  Future<NutritionTable> _loadTable() async {
    final results = await Future.wait([
      _bundle.loadString(foodsAsset),
      _bundle.loadString(matchingAsset),
    ]);
    return compute(_parseNutritionTable, (results[0], results[1]));
  }

  Future<NutritionSummary> summarize(Recipe recipe) async {
    final loaded = await table();
    final choices = await _householdChoices();
    NutritionSummary count(Map<String, IngredientData> meanings) =>
        NutritionCalculator(
          table: loaded,
          householdChoices: choices,
          amountChoices: _amounts ?? const {},
          meanings: meanings,
          portionSize: _portionSize(),
        ).calculate(
          ingredients: recipe.structuredIngredients,
          portions: recipe.portions,
          recipeId: recipe.id,
        );
    final summary = count(const {});
    // Reading the answers can wait for the first household read, so only a
    // recipe with something to answer asks for them.
    if (!summary.lines.any(NutritionMeaning.leavesRoom)) return summary;
    final meanings = await _meanings();
    return meanings.isEmpty ? summary : count(meanings);
  }

  /// Saves (or with null clears) the household's own amount for [key]: an
  /// ingredient key for every recipe, or `NutritionAmountChoice.recipeKey`
  /// for one recipe. Throws when it was not saved, like [setChoice];
  /// [NutritionAmountChoicesFullException] when the household has no room.
  Future<void> setAmount(String key, NutritionAmountChoice? choice) async {
    Object? refused;
    final saved = await executeServiceOperation<bool>(() async {
      final userId = _userId!;
      final householdId =
          _householdId ?? (await _households.ensureForUser(userId)).id;
      try {
        await _households.setNutritionAmountChoice(
          householdId: householdId,
          key: key,
          choice: choice,
        );
      } on NutritionAmountChoicesFullException catch (e) {
        refused = e;
        return false;
      }
      _householdId = householdId;
      // With no successful read yet, the next summarize reads the stored set
      // (this one included) rather than caching it as all of them.
      final cached = _amounts;
      if (cached == null) return true;
      final updated = Map<String, NutritionAmountChoice>.of(cached);
      if (choice == null) {
        updated.remove(key);
      } else {
        updated[key] = choice;
      }
      _amounts = updated;
      return true;
    }, operationName: 'setNutritionAmount');
    if (refused != null) throw refused!;
    if (saved != true) {
      throw StateError('The household amount was not saved');
    }
  }

  /// Saves (or with null clears) the household's food for ingredient [key].
  ///
  /// Throws when the choice was not saved, so the picker can say so;
  /// [executeServiceOperation] reports a failure by returning null.
  Future<void> setChoice(String key, int? foodId) async {
    final saved = await executeServiceOperation<bool>(() async {
      final userId = _userId!;
      final householdId =
          _householdId ?? (await _households.ensureForUser(userId)).id;
      await _households.setNutritionFoodChoice(
        householdId: householdId,
        key: key,
        foodId: foodId,
      );
      _householdId = householdId;
      // With no successful read yet, the next summarize reads the stored set
      // (this pick included) rather than caching this one pick as all of them.
      final cached = _choices;
      if (cached == null) return true;
      final updated = Map<String, int>.of(cached);
      if (foodId == null) {
        updated.remove(key);
      } else {
        updated[key] = foodId;
      }
      _choices = updated;
      return true;
    }, operationName: 'setNutritionChoice');
    if (saved != true) {
      throw StateError('The household food choice was not saved');
    }
  }

  // A failed read leaves recipes computed from the curated table alone and is
  // retried on the next recipe, rather than cached as "no choices".
  Future<Map<String, int>> _householdChoices() async {
    final cached = _choices;
    if (cached != null) return cached;
    try {
      final userId = _userId;
      if (userId == null) return const {};
      final household = await _households.getActiveForUser(userId);
      _householdId = household?.id;
      _amounts = household?.nutritionAmountChoices ?? const {};
      return _choices = household?.nutritionFoodChoices ?? const {};
    } catch (e) {
      AppLogger.warning('Household food choices could not be read: $e');
      return const {};
    }
  }

  @override
  Future<void> onDispose() async {
    _choices = null;
    _amounts = null;
    _householdId = null;
  }
}
