/// [AdaptDishViewModel] on the app's services.
library;

import 'dart:async';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/search/forgiving_ingredient_search.dart';
import 'package:butlery/viewmodels/hem/hem_pantry_read.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';

/// Starts the read. Null where the swaps cannot be worked out here.
AdaptDishViewModel? newAdaptDishViewModel({
  required Recipe recipe,
  required List<EntryVariant> variants,
  required Future<UserAllergenPreferences> Function() avoided,
  Future<PortionMeal?> Function()? meal,
}) {
  final adaptations = ServiceLocator.tryGet<DishAdaptations>();
  if (adaptations == null) return null;
  final vm = AdaptDishViewModel(
    recipe: recipe,
    variants: variants,
    adaptations: adaptations,
    avoided: avoided,
    meal: meal,
    pantry: () => HemPantryRead.fromServices().items(),
    search: (query) => ServiceLocator.get<IngredientRepository>()
        .suggestIngredients(query, limit: 20),
  );
  unawaited(vm.load());
  return vm;
}
