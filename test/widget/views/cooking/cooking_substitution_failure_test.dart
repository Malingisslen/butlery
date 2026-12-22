// P5-U09 (matlagningsläge ERROR): a swap that cannot be saved says so, says
// the recipe is unchanged, and Försök igen saves the same swap again
// (content-style-guide.md:87-97). It used to be a bare snackbar with no
// action.
// BUT-2557: the confirmation carries Ångra, which puts the line back.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/views/cooking_mode_view.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/ingredient_swap_service.dart';

const _oat = IngredientSubstitution(name: 'havremjölk', ratio: 1);

Recipe _recipe() => RecipeFactory.build(
  id: 'r1',
  ingredients: ['500 g köttfärs', '1 gul lök', '2 dl mjölk'],
);

void main() {
  late MockUnifiedRecipeService recipes;
  late BuildContext ctx;
  late AppLocalizations l10n;
  late Recipe recipe;

  setUp(() {
    recipe = _recipe();
    recipes = MockUnifiedRecipeService()
      ..setRecipeState(recipes: [recipe], isInitialized: true);
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (c) {
            ctx = c;
            l10n = AppLocalizations.of(c);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Future<void> swap(
    WidgetTester tester, {
    UnifiedRecipeService? service,
    ValueChanged<Recipe>? onRecipeChanged,
  }) async {
    await persistCookingSubstitution(
      ctx,
      service ?? recipes,
      recipe: recipe,
      index: 2,
      swap: _oat,
      onRecipeChanged: onRecipeChanged,
    );
    await tester.pumpAndSettle();
  }

  String failure() => SnackBarUtils.failureMessage(
    l10n.cookingModeSubstitutionFailed,
    l10n.cookingModeRecipeUnchanged,
  );

  testWidgets('a thrown save shows the three parts and retries the swap', (
    tester,
  ) async {
    var calls = 0;
    when(() => recipes.updateIngredient(any(), any(), any())).thenAnswer((
      _,
    ) async {
      calls++;
      if (calls == 1) throw Exception('unavailable');
      return true;
    });
    await pump(tester);
    await swap(tester);

    expect(find.text(failure()), findsOneWidget);
    await tester.tap(find.text(l10n.commonRetry));
    await tester.pumpAndSettle();

    verify(
      () => recipes.updateIngredient('r1', 2, '2 dl havremjölk'),
    ).called(2);
    expect(find.text(l10n.cookingModeSubstitutionApplied), findsOneWidget);
  });

  testWidgets('a save that returns false is a failure, not a success', (
    tester,
  ) async {
    when(
      () => recipes.updateIngredient(any(), any(), any()),
    ).thenAnswer((_) async => false);
    await pump(tester);
    await swap(tester);

    expect(find.text(failure()), findsOneWidget);
    expect(find.text(l10n.cookingModeSubstitutionApplied), findsNothing);
  });

  testWidgets('Ångra puts the line back and hands both recipes on', (
    tester,
  ) async {
    final service = InMemorySwapRecipeService(recipe);
    final published = <String>[];
    await pump(tester);
    await swap(
      tester,
      service: service,
      onRecipeChanged: (r) => published.add(r.ingredients[2]),
    );
    expect(service.stored.ingredients[2], '2 dl havremjölk');

    await tester.tap(find.text(l10n.commonUndo));
    await tester.pumpAndSettle();

    expect(service.stored.ingredients, recipe.ingredients);
    expect(published, ['2 dl havremjölk', '2 dl mjölk']);
  });

  testWidgets('an Ångra that cannot restore says so', (tester) async {
    final service = InMemorySwapRecipeService(recipe);
    await pump(tester);
    await swap(tester, service: service);
    await service.updateIngredient('r1', 2, '3 dl grädde');

    await tester.tap(find.text(l10n.commonUndo));
    await tester.pumpAndSettle();

    expect(
      find.text(
        SnackBarUtils.failureMessage(l10n.ingredientSwapUndoFailed, null),
      ),
      findsOneWidget,
    );
    expect(service.stored.ingredients[2], '3 dl grädde');
  });

  testWidgets('a line changed elsewhere offers no retry and shows what the '
      'recipe holds now', (tester) async {
    final service = InMemorySwapRecipeService(recipe);
    await service.updateIngredient('r1', 2, '3 dl grädde');
    final saves = service.saveCalls;
    final published = <String>[];
    await pump(tester);
    await swap(
      tester,
      service: service,
      onRecipeChanged: (r) => published.add(r.ingredients[2]),
    );

    expect(find.text(failure()), findsOneWidget);
    expect(find.text(l10n.commonRetry), findsNothing);
    expect(published, ['3 dl grädde']);
    expect(service.saveCalls, saves);
  });
}
