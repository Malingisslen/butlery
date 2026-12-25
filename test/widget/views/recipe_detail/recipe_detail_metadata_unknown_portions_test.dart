// test/widget/views/recipe_detail/recipe_detail_metadata_unknown_portions_test.dart
//
// A recipe that never named its portions says so in the fact row instead of
// showing the scale base (1) as "1 port" (helhetstest omgång 1: Frasvåfflor,
// 10 portioner blev "1" och 2022 kcal per portion).

library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';
import 'package:butlery/widgets/common/input/portion_scaler.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

void main() {
  late MockUnifiedRecipeService recipeService;
  late Recipe recipe;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();

    recipe = RecipeFactory.build(
      id: 'recipe-portions-1',
      title: 'Frasvåfflor',
      type: RecipeType.personal,
    );

    recipeService = MockUnifiedRecipeService();
    recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);

    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Widget localize(Widget child) {
    return MaterialApp(
      locale: const Locale('sv', 'SE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.lightTheme,
      home: Scaffold(body: child),
    );
  }

  Future<void> pumpCard(WidgetTester tester, Recipe r, int shown) async {
    final vm = RecipeDetailViewModel(recipe: r);
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      localize(
        SingleChildScrollView(
          child: RecipeDetailContent(
            viewModel: vm,
            scaledIngredients: r.ingredients,
            currentPortions: shown,
            onPortionChanged: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'a recipe without portions offers batches, not 1 port, and no portion '
    'scaler',
    (tester) async {
      final unknown = RecipeFactory.build(
        id: 'p-null',
        title: 'Frasvåfflor',
        portions: null,
        type: RecipeType.personal,
      );
      expect(unknown.portions, isNull);

      await pumpCard(tester, unknown, 1);

      expect(find.text('Anpassa mängd'), findsOneWidget);
      expect(find.text('1 sats'), findsOneWidget);
      expect(find.byType(PortionScaler), findsNothing);
      expect(find.textContaining('1 port'), findsNothing);
    },
  );

  testWidgets('a recipe with portions shows the picker with its count', (
    tester,
  ) async {
    final known = RecipeFactory.build(
      id: 'p-4',
      portions: 4,
      type: RecipeType.personal,
    );

    await pumpCard(tester, known, 4);

    expect(find.text('Anpassa mängd'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(PortionScaler),
        matching: find.text('4 port.'),
      ),
      findsOneWidget,
    );
    expect(find.text('Portioner saknas'), findsNothing);
  });
}
