import 'package:butlery/services/menu/dish_familiarity.dart';

/// One thing a word can mean. A recipe has it when any of its parts holds.
class SearchMeaning {
  const SearchMeaning(
    this.words, {
    this.tags = const {},
    this.meals = const {},
    this.foods = '',
    this.diet,
    this.maxMinutes,
    this.minMinutes,
    this.maxIngredients,
    this.minRating,
    this.minPortions,
    this.maxPortions,
    this.minCooked,
    this.not = const {},
    this.favorite = false,
    this.uncooked = false,
    this.safeCard = false,
    this.descriptive = true,
  });

  /// The words and phrases that say it, parted by `|`.
  final String words;
  final Set<String> tags;

  /// `MealTypes` values, and what older recipes were saved with.
  final Set<String> meals;

  /// Words to look for in the title and the ingredients, parted by a space.
  final String foods;
  final String? diet;
  final int? maxMinutes;
  final int? minMinutes;
  final int? maxIngredients;
  final double? minRating;
  final int? minPortions;
  final int? maxPortions;
  final int? minCooked;

  /// Tags that say the opposite, and win.
  final Set<String> not;
  final bool favorite;
  final bool uncooked;

  /// What "säkra kort" means in the week's wish too ([DishFamiliarity.safe]).
  final bool safeCard;

  /// Says how the dish is ("snabb"), not what is in it ("fisk"). Such a word
  /// is looked for in what the recipe is called, never in its steps, where
  /// "rör snabbt" says nothing about the dish.
  final bool descriptive;
}
