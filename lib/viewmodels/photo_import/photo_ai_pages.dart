part of 'photo_import_read_mixin.dart';

extension _PhotoAiPages on PhotoImportReadMixin {
  PhotoAiRecipes _aiRecipesOf(ImportManagerResult result) {
    final found = result.aiRecipes;
    return PhotoAiRecipes(
      found?.recipes ?? [result.recipe!],
      firstContinuesFromPreviousPage:
          found?.firstContinuesFromPreviousPage ?? false,
      droppedRecipeCount: found?.droppedRecipeCount ?? 0,
      relatedNames: result.relatedRecipeNames,
    );
  }

  /// The limiter's own message; at a daily cap it also says the recipe can be
  /// written in by hand, since AI will not read the photo until tomorrow.
  String _aiFailureText(ImportManagerResult result) {
    final denied = result.rateLimitDenied;
    if (denied == null) {
      return result.errorMessage ?? AppLocale.current.errorGeneric;
    }
    final daily =
        denied.limitType == LimitType.perDay ||
        denied.limitType == LimitType.llmDaily;
    return daily
        ? '${denied.swedishMessage} ${AppLocale.current.photoAiCapWriteByHand}'
        : denied.swedishMessage;
  }

  String _reviewTextOf(List<Recipe> recipes) =>
      recipes.map(recipeToReviewText).join('\n\n');
}
