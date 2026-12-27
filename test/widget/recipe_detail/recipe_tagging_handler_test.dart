/// BUT-2718: "Uppdatera taggar" must not say tags were made when the tagging
/// already on the recipe was kept.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_tagging_handler.dart';

import '../../infrastructure/factories/recipe_factory.dart';

class _Tagging extends Mock implements TaggingService {}

class _Recipes extends Mock implements UnifiedRecipeService {}

class _ViewModel extends Mock implements RecipeDetailViewModel {}

TagResult _tags(String version) => TagResult(
  tags: const {},
  allergenStatus: const {},
  dietaryStatus: const {},
  coverage: 1.0,
  generatedAt: DateTime.utc(2026),
  generatorVersion: version,
);

void main() {
  testWidgets('a newer app\'s tagging is kept, said so, and not saved', (
    tester,
  ) async {
    await GetIt.instance.reset();
    addTearDown(GetIt.instance.reset);
    final recipe = RecipeFactory.build(
      id: 'r',
    ).copyWith(tagResult: _tags('99.0.0'));
    registerFallbackValue(recipe);
    final tagging = _Tagging();
    when(
      () => tagging.generateTags(any()),
    ).thenAnswer((_) async => _tags('1.0.0'));
    final recipes = _Recipes();
    final viewModel = _ViewModel();
    when(() => viewModel.recipe).thenReturn(recipe);
    GetIt.instance
      ..registerSingleton<TaggingService>(tagging)
      ..registerSingleton<UnifiedRecipeService>(recipes);
    ServiceLocator.reset();
    ServiceLocator.initialize(DIContainer());
    addTearDown(ServiceLocator.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<RecipeDetailViewModel>.value(
        value: viewModel,
        child: MaterialApp(
          locale: const Locale('sv'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => RecipeTaggingHandler.retagRecipe(context),
                child: const Text('retag'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('retag'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Uppdatera'));
    await tester.pumpAndSettle();

    expect(find.text('De tidigare taggarna behölls.'), findsOneWidget);
    verifyNever(() => recipes.updateRecipe(any()));
  });
}
