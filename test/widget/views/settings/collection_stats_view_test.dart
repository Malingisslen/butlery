// BUT-1340 (SET-06): Behavioural gate for CollectionStatsView + a VM-level
// projection test driven through the new @visibleForTesting seam on
// RecipeQueryViewModel.
//
// CollectionStatsView owns a RecipeQueryViewModel and renders aggregate
// projections (total recipes, meal-type chart, popular tags, completeness).
// The view constructs the VM with the zero-arg constructor, which resolves
// UnifiedRecipeService from the ServiceLocator — so the widget test registers
// a MockUnifiedRecipeService carrying a known recipe set and asserts the
// rendered totals reflect it.
//
// The VM-level test injects the same mock directly via
// `RecipeQueryViewModel(recipeService: ...)` to prove the insights MATH
// (totalRecipes / meal-type counts) without standing up the whole DI graph —
// this is the seam the brief asked for, and it documents that the view's
// numbers come from the service, not a hardcoded stub.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe/recipe_query_viewmodel.dart';
import 'package:butlery/views/settings/collection_stats_view.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  group('CollectionStatsView (BUT-1340 SET-06)', () {
    late MockUnifiedRecipeService recipeService;

    setUp(() async {
      await GetIt.instance.reset();
      ServiceLocator.reset();

      recipeService = MockUnifiedRecipeService();
      recipeService.setRecipeState(
        isInitialized: true,
        currentUserId: 'u1',
        recipes: [
          // Photo yes, time yes, but thin content: incomplete (lowest score).
          RecipeFactory.build(
            id: 'r1',
            title: 'Pannkakor',
            mealType: 'Frukost',
            instructions: ['Stek'],
            imageUrls: ['https://example.com/p.jpg'],
          ),
          // No photo, has time: incomplete.
          RecipeFactory.build(id: 'r2', title: 'Lasagne', mealType: 'Middag'),
          // No photo and no time: incomplete.
          RecipeFactory.build(
            id: 'r3',
            title: 'Soppa',
            mealType: 'Middag',
            timeMinutes: null,
          ),
        ],
      );

      final container = DIContainer();
      container.container.registerSingleton<UnifiedRecipeService>(
        recipeService,
      );
      ServiceLocator.initialize(container);
    });

    tearDown(() async {
      ServiceLocator.reset();
      await GetIt.instance.reset();
    });

    Future<void> pumpView(
      WidgetTester tester, {
      Route<dynamic>? Function(RouteSettings)? onGenerateRoute,
    }) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          onGenerateRoute: onGenerateRoute,
          child: const CollectionStatsView(),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the live total recipe count', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: const CollectionStatsView(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('3'), findsWidgets);
    });

    testWidgets('is titled as the Mer row and leads Back to Mer', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: const SizedBox(),
        ),
      );
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => const CollectionStatsView(),
            ),
          );
      await tester.pumpAndSettle();

      expect(find.text('Min samling'), findsOneWidget);
      expect(find.text('Min statistik'), findsNothing);
      expect(find.byTooltip('Tillbaka till Mer'), findsOneWidget);
    });

    testWidgets('quality is one section, and the dropped sections are gone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: const CollectionStatsView(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('BEHÖVER KOMPLETTERAS'), findsOneWidget);
      expect(find.text('RECEPTKVALITET'), findsNothing);
      expect(find.text('SAMLINGEN'), findsNothing);
      expect(find.text('MATLAGNINGSAKTIVITET'), findsNothing);
      final summary = find.ancestor(
        of: find.text('Utan foto · Utan tid · Ofullständiga'),
        matching: find.byType(ButleryListRow),
      );
      expect(summary, findsOneWidget);
      expect(
        find.descendant(of: summary, matching: find.text('2 · 1 · 3')),
        findsOneWidget,
      );
    });

    testWidgets('lists each incomplete recipe, lowest score first', (
      tester,
    ) async {
      await pumpView(tester);

      final rows = ['r1', 'r3', 'r2'];
      for (final id in rows) {
        expect(find.byKey(ValueKey('stats-incomplete-$id')), findsOneWidget);
      }
      final ys = [
        for (final id in rows)
          tester.getTopLeft(find.byKey(ValueKey('stats-incomplete-$id'))).dy,
      ];
      expect(ys, orderedEquals([...ys]..sort()));
      expect(find.text('Alla recept är kompletta.'), findsNothing);
    });

    testWidgets('tapping an incomplete recipe opens it in the editor', (
      tester,
    ) async {
      RouteSettings? pushed;
      await pumpView(
        tester,
        onGenerateRoute: (settings) {
          pushed = settings;
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Text('editor-stub'),
          );
        },
      );

      await tester.tap(find.byKey(const ValueKey('stats-incomplete-r3')));
      await tester.pumpAndSettle();

      expect(pushed?.name, Routes.editRecipe);
      final arg = pushed?.arguments;
      expect(arg, isA<Recipe>());
      expect((arg as Recipe).id, 'r3');
    });

    testWidgets('says all recipes are complete when none need work', (
      tester,
    ) async {
      recipeService.setRecipeState(
        isInitialized: true,
        currentUserId: 'u1',
        recipes: [
          RecipeFactory.build(
            id: 'c1',
            ingredients: ['a', 'b', 'c'],
            imageUrls: ['https://example.com/c1.jpg'],
          ),
        ],
      );

      await pumpView(tester);

      expect(find.text('Alla recept är kompletta.'), findsOneWidget);
      expect(find.byKey(const ValueKey('stats-incomplete-c1')), findsNothing);
      expect(find.text('0 · 0 · 0'), findsOneWidget);
    });

    testWidgets('meal-type chart lists the two distinct meal types', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: const CollectionStatsView(),
        ),
      );
      await tester.pumpAndSettle();

      // Frukost x1, Middag x2 — both labels must render in the chart.
      expect(find.text('Frukost'), findsOneWidget);
      expect(find.text('Middag'), findsOneWidget);
    });
  });

  group('RecipeQueryViewModel insights via seam (BUT-1340 SET-06)', () {
    test(
      'recipeInsights and meal-type counts reflect the injected service',
      () async {
        await GetIt.instance.reset();
        ServiceLocator.reset();
        // tryGet<AnalyticsService>/<UserService> must resolve to null cleanly
        // when nothing is registered — the seam test proves the VM works with
        // ONLY the recipe service injected.
        ServiceLocator.initialize(DIContainer());

        final service = MockUnifiedRecipeService();
        service.setRecipeState(
          isInitialized: true,
          currentUserId: 'u1',
          recipes: [
            RecipeFactory.build(id: 'r1', mealType: 'Frukost'),
            RecipeFactory.build(id: 'r2', mealType: 'Middag'),
            RecipeFactory.build(id: 'r3', mealType: 'Middag'),
          ],
        );

        final vm = RecipeQueryViewModel(recipeService: service);
        addTearDown(vm.dispose);

        expect(
          vm.recipeInsights.totalRecipes,
          3,
          reason: 'totalRecipes must equal the injected recipe count.',
        );

        final mealTypes = vm.getMostUsedMealTypes();
        // Middag has 2 recipes and must rank first; Frukost has 1.
        expect(mealTypes.first.key, 'Middag');
        expect(mealTypes.first.value, 2);
        expect(
          mealTypes.firstWhere((e) => e.key == 'Frukost').value,
          1,
        );

        await GetIt.instance.reset();
        ServiceLocator.reset();
      },
    );
  });
}
