/// The times-cooked fact shows only on the user's own recipe (not a public
/// copy).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/cooked_amount.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_metadata.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

void main() {
  final lastCooked = DateTime(2026, 11, 20);

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Recipe recipe({required int cooks, DateTime? last}) => RecipeFactory.build(
    id: 'r1',
    title: 'Köttbullar',
    lastCookedAt: last,
  ).copyWith(cookCount: cooks);

  Future<void> pump(
    WidgetTester tester,
    Recipe r, {
    bool publicCopy = false,
  }) async {
    final service = MockUnifiedRecipeService()
      ..setRecipeState(recipes: [r], isInitialized: true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(service);
    final vm = RecipeDetailViewModel(recipe: r);
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: RecipeDetailMetadata(
            viewModel: vm,
            amount: CookedAmount(portions: 4),
            publicCopy: publicCopy,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a cooked recipe shows the count and no last-cooked line', (
    tester,
  ) async {
    await pump(tester, recipe(cooks: 2, last: lastCooked));

    expect(find.text('Lagat 2 ggr'), findsOneWidget);
    expect(find.textContaining('Senast lagad'), findsNothing);
  });

  testWidgets('the cooked link keeps its key and a11y identifier', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await pump(tester, recipe(cooks: 2, last: lastCooked));

      expect(
        find.byKey(const ValueKey('test-recipe-detail-mark-cooked')),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.identifier == 'btn-mark-cooked',
        ),
        findsOneWidget,
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a recipe never cooked offers to mark it, with no count', (
    tester,
  ) async {
    await pump(tester, recipe(cooks: 0, last: lastCooked));

    expect(find.text('Lagat'), findsOneWidget);
    expect(find.textContaining('ggr'), findsNothing);
  });

  testWidgets('the ring becomes a check once the recipe has been cooked', (
    tester,
  ) async {
    Finder glyph(IconData icon) => find.byWidgetPredicate(
      (w) => w is ButleryIcon && w.icon == icon,
    );

    await pump(tester, recipe(cooks: 0));
    expect(glyph(ButleryIcons.circle), findsOneWidget);
    expect(glyph(ButleryIcons.circleCheck), findsNothing);

    await pump(tester, recipe(cooks: 1, last: lastCooked));
    expect(glyph(ButleryIcons.circleCheck), findsOneWidget);
    expect(find.text('Lagat 1 gång'), findsOneWidget);
  });

  testWidgets('a public copy shows neither the count nor the control', (
    tester,
  ) async {
    await pump(
      tester,
      recipe(cooks: 2, last: lastCooked),
      publicCopy: true,
    );

    expect(find.textContaining('ggr'), findsNothing);
    expect(
      find.byKey(const ValueKey('test-recipe-detail-mark-cooked')),
      findsNothing,
    );
  });
}
