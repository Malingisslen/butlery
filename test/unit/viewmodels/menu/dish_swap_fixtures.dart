/// The real registry, tagger, table and reader behind a swap (BUT-2488), for
/// the tests where a verdict decides what a person may eat.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/swapped_dish_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/registry_snapshot.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class SwapRig {
  SwapRig._(this.tagging, this.reader, this.adaptations);

  final TaggingService tagging;
  final SwappedDishService reader;
  final DishAdaptations adaptations;

  static IngredientRepository? _registry;

  /// Call [dispose] in tearDown: the reader is a static seam.
  static Future<SwapRig> create() async {
    final registry = _registry ??= await registrySnapshot();
    final lookup = IngredientLookupService(
      ingredientRepository: registry,
      userIngredientRepository: NoUserIngredients(),
    );
    final tagging = TaggingService(
      lookupService: lookup,
      permissionService: FakePermissionService(),
    );
    final reader = SwappedDishService(
      lookup: () => lookup,
      tagging: () => tagging,
      currentUserId: () => 'u1',
    );
    await reader.initialize();
    return SwapRig._(
      tagging,
      reader,
      DishAdaptations(
        filter: SubstitutionSafetyFilter(lookupService: lookup),
        gramsPerPiece: (_) async => null,
      ),
    );
  }

  Future<void> dispose() async => reader.dispose();

  /// A middag of [rows], tagged by the real tagger.
  Future<Recipe> dish(String id, List<String> rows) async {
    final recipe = RecipeFactory.build(
      id: id,
      title: id,
      mealType: 'middag',
      ingredients: rows,
    );
    return recipe.copyWith(tagResult: await tagging.readTags(recipe));
  }
}
