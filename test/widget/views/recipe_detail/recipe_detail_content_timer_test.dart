// Receptsidan skiva 4, PR 2: the recipe page wires the step timer into its
// step rows, so a tap on the phrase starts a timer that counts down in the chip.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

void main() {
  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  testWidgets(
    'a tap on the timer phrase in a step starts a timer for that step',
    (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final recipe = RecipeFactory.build(
        id: 'timer-1',
        instructions: ['Låt koka i 5 minuter.'],
      );
      final service = MockUnifiedRecipeService()
        ..setRecipeState(recipes: [recipe], isInitialized: true);
      TestServiceLocator.registerMock<UnifiedRecipeService>(service);
      final cooking = MockFactory.createRecipeCookingService();
      TestServiceLocator.registerMock<RecipeCookingService>(cooking);
      final timers = StepTimerService();
      TestServiceLocator.registerMock<StepTimerService>(timers);
      final viewModel = RecipeDetailViewModel(
        recipe: recipe,
        recipeService: service,
        cookingService: cooking,
      );
      addTearDown(viewModel.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('sv', 'SE'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: SingleChildScrollView(
              child: RecipeDetailContent(
                viewModel: viewModel,
                scaledIngredients: recipe.ingredients,
                currentPortions: 4,
                onPortionChanged: (_, _) {},
                onImageTap: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Instructions sit on their own tab.
      await tester.tap(find.text('Instruktioner'));
      await tester.pumpAndSettle();

      expect(timers.currentTimers, isEmpty);
      await tester.tap(find.text('5 minuter'));
      await tester.pump();

      expect(timers.currentTimers, hasLength(1));
      expect(
        timers.currentTimers.single.id,
        startsWith('recipe-step:timer-1:'),
      );
      expect(find.text('5 minuter'), findsNothing);
      expect(find.text('5:00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      // The ticker is a real Timer; it must stop before the test ends.
      timers.dispose();
    },
  );
}
