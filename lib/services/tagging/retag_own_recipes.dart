import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

/// Tags the recipes [getRecipes] gives again, whatever their tags say, without
/// writing back one that was edited or deleted since they were read: a save
/// replaces the whole recipe.
///
/// [now] gives a recipe as it is now, from memory, or null when it is gone. An
/// edited recipe is tagged again only if [editedIsDue] says so, or always
/// without it. Nothing is saved once [isSameAccount] is false.
Future<int> retagOwnRecipes({
  required TaggingService tagging,
  required String userId,
  required bool Function() isSameAccount,
  required Future<List<Recipe>> Function() getRecipes,
  required Recipe? Function(Recipe recipe) now,
  required Future<Object?> Function(Recipe recipe) saveRecipe,
  Future<bool> Function(Recipe edited)? editedIsDue,
  void Function(int current, int total)? onProgress,
}) => tagging.retagUserRecipes(
  userId: userId,
  getRecipes: getRecipes,
  onProgress: onProgress,
  forceRetag: true,
  current: (recipe) async {
    final live = now(recipe);
    if (live == null || identical(live, recipe)) return live;
    return await editedIsDue?.call(live) ?? true ? live : null;
  },
  saveRecipe: (recipe) async {
    if (!isSameAccount()) throw StateError('The account changed');
    if (now(recipe) == null) return false;
    return saveRecipe(recipe);
  },
);
