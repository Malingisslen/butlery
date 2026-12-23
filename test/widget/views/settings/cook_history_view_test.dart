/// Lagade recept: each row shows the recipe's picture slot and, while the
/// recipe still exists, "Laga igen" starts cooking mode for that recipe.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/cook_event.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/views/settings/cook_history_view.dart';
import 'package:butlery/widgets/common/recipe_thumbnail.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _MockCookEvents extends Mock implements CookEventRepository {}

void main() {
  late _MockCookEvents events;
  late MockUnifiedRecipeService recipes;

  setUpAll(() => registerFallbackValue(DateTime(2026)));

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
    events = _MockCookEvents();
    recipes = MockUnifiedRecipeService();
    final container = DIContainer();
    container.container
      ..registerSingleton<CookEventRepository>(events)
      ..registerSingleton<UnifiedRecipeService>(recipes);
    ServiceLocator.initialize(container);
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  final cookedAt = clock.now().subtract(const Duration(days: 2));
  CookEvent event(String id, String recipeId) =>
      CookEvent(id: id, userId: 'u', recipeId: recipeId, cookedAt: cookedAt);

  Future<List<RouteSettings>> open(
    WidgetTester tester, {
    required List<Recipe> held,
    required List<CookEvent> cooks,
    Locale locale = const Locale('sv'),
  }) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    recipes.setRecipeState(
      recipes: held,
      isInitialized: true,
      currentUserId: 'u',
    );
    when(
      () => events.fetchRecent(
        limit: any(named: 'limit'),
        before: any(named: 'before'),
      ),
    ).thenAnswer((_) async => cooks);
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        locale: locale,
        child: const CookHistoryView(),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('cooking')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    return pushed;
  }

  testWidgets('Laga igen opens cooking mode for that recipe', (tester) async {
    final soppa = RecipeFactory.build(id: 'r1', title: 'Soppa');
    final pushed = await open(
      tester,
      held: [soppa],
      cooks: [event('e1', 'r1')],
    );

    expect(find.byType(RecipeThumbnail), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('cookAgainButton')));
    await tester.pumpAndSettle();

    expect(pushed.single.name, Routes.cookingMode);
    expect((pushed.single.arguments as Recipe).id, 'r1');
  });

  testWidgets('a cook of a recipe that is gone has no Laga igen', (
    tester,
  ) async {
    await open(tester, held: [], cooks: [event('e1', 'gone')]);

    expect(find.text('Receptet finns inte kvar'), findsOneWidget);
    expect(find.byType(RecipeThumbnail), findsOneWidget);
    expect(find.byKey(const ValueKey('cookAgainButton')), findsNothing);
  });

  for (final (locale, quoted) in [
    (const Locale('sv'), '”Mer citron”'),
    (const Locale('en'), '“Mer citron”'),
  ]) {
    testWidgets('the note stands in the quotation marks of $locale', (
      tester,
    ) async {
      await open(
        tester,
        locale: locale,
        held: [],
        cooks: [
          CookEvent(
            id: 'e1',
            userId: 'u',
            recipeId: 'gone',
            cookedAt: cookedAt,
            note: 'Mer citron',
          ),
        ],
      );

      expect(find.textContaining(quoted), findsOneWidget);
    });
  }
}
