import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/package_check_ingredients.dart';
import 'package:butlery/services/tagging/usual_make.dart';

/// What the registry says one food holds, for a person about to choose it as
/// the answer to "what is this ingredient" (BUT-2483).
abstract final class FoodAllergens {
  /// The allergen keys [food] triggers, in config order. A key that groups
  /// others ("nötter") is left out: the ones it stands for are named.
  static List<String> of(IngredientData food) => [
    for (final entry in AllergenConfig.all)
      if (!entry.isCombined &&
          entry.triggerProperties.any(food.properties.contains))
        entry.key,
  ];

  /// The food may hold an allergen [of] does not name: some brands add one
  /// ([UsualMake.mayHold]), or the registry says seafood without saying which.
  static bool readPackage(IngredientData food) =>
      kPackageCheckIngredients.containsKey(food.id) ||
      !food.properties.containsAll(UsualMake.mayHold(food)) ||
      food.properties.contains('seafood') &&
          !const [
            'fish',
            'crustacean',
            'mollusc',
          ].any(food.properties.contains);
}
