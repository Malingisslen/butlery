/// Lagade recept: each row shows the recipe's picture slot and, while the
/// recipe still exists, "Laga igen" starts cooking mode for that recipe.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/cook_event.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/cooked_amount.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/views/settings/cook_history_view.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/recipe_thumbnail.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/party_fixtures.dart';

class _MockCookEvents extends Mock implements CookEventRepository {}

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockWeeks extends Mock implements WeeklyMenuPlanService {}

void main() {
  late _MockCookEvents events;
  late MockUnifiedRecipeService recipes;

  setUpAll(() {
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(cookUndoTokenForTest());
  });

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
          return MaterialPageRoute<Object?>(
            settings: settings,
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(const CookedAmount(portions: 4)),
                    child: const Text('stub Klart'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('stub Avsluta'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(CookingModeExit.editRecipe),
                    child: const Text('stub Skriv stegen'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    return pushed;
  }

  testWidgets('wrapped filter chips keep air between the rows at 200 %', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, held: [], cooks: []);
    tester.view.physicalSize = const Size(360, 2400);
    await tester.pumpAndSettle();

    final chips =
        tester
            .widgetList(find.byType(ButleryFilterChip))
            .map((chip) => tester.getRect(find.byWidget(chip)))
            .toList()
          ..sort((a, b) => a.top.compareTo(b.top));
    final second = chips.firstWhere((chip) => chip.top > chips.first.top);
    expect(second.top - chips.first.bottom, greaterThan(0));
  });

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
    final arguments = pushed.single.arguments as Map<String, dynamic>;
    expect((arguments['recipe'] as Recipe).id, 'r1');
  });

  group('after Laga igen', () {
    late MockRecipeCookingService cooking;
    late List<CookEvent> cooks;

    setUp(() {
      cooks = [event('e1', 'r1')];
      cooking = MockRecipeCookingService();
      when(
        () => cooking.markAsCooked(
          any(),
          attendeeMemberIds: any(named: 'attendeeMemberIds'),
          previousLastCookedAt: any(named: 'previousLastCookedAt'),
        ),
      ).thenAnswer((_) async {
        cooks.insert(
          0,
          CookEvent(
            id: 'e2',
            userId: 'u',
            recipeId: 'r1',
            cookedAt: clock.now(),
          ),
        );
        return cookUndoTokenForTest();
      });
      when(() => cooking.undoCooked(any())).thenAnswer((_) async {
        cooks.removeAt(0);
        return CookUndoOutcome.undone;
      });
      final analytics = MockAnalyticsService();
      when(
        () => analytics.logRecipeCooked(
          recipeId: any(named: 'recipeId'),
          mealType: any(named: 'mealType'),
          isFirstTime: any(named: 'isFirstTime'),
        ),
      ).thenAnswer((_) async {});
      GetIt.instance
        ..registerSingleton<RecipeCookingService>(cooking)
        ..registerSingleton<AnalyticsService>(analytics);
    });

    Finder rows() => find.byKey(const ValueKey('cookAgainButton'));

    Future<List<RouteSettings>> cookAgain(
      WidgetTester tester,
      String exit,
    ) async {
      final pushed = await open(
        tester,
        held: [RecipeFactory.build(id: 'r1', title: 'Soppa')],
        cooks: cooks,
      );
      expect(rows(), findsOneWidget);
      await tester.tap(rows());
      await tester.pumpAndSettle();
      await tester.tap(find.text(exit));
      await tester.pumpAndSettle();
      return pushed;
    }

    testWidgets('Klart records the cook, asks how it was and shows the row', (
      tester,
    ) async {
      await cookAgain(tester, 'stub Klart');
      expect(find.text('Hur blev det?'), findsOneWidget);
      await tester.tap(find.text('Hoppa över'));
      await tester.pumpAndSettle();

      verify(
        () => cooking.markAsCooked(
          'r1',
          attendeeMemberIds: any(named: 'attendeeMemberIds'),
          previousLastCookedAt: any(named: 'previousLastCookedAt'),
        ),
      ).called(1);
      expect(rows(), findsNWidgets(2));

      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      expect(rows(), findsOneWidget);
    });

    testWidgets('"Skriv stegen" opens the recipe page', (tester) async {
      final pushed = await cookAgain(tester, 'stub Skriv stegen');

      expect(pushed.last.name, Routes.recipeDetail);
      expect((pushed.last.arguments as Recipe).id, 'r1');
    });

    testWidgets('leaving without Klart records nothing', (tester) async {
      final pushed = await cookAgain(tester, 'stub Avsluta');

      expect(pushed.single.name, Routes.cookingMode);

      expect(find.text('Hur blev det?'), findsNothing);
      verifyNever(
        () => cooking.markAsCooked(
          any(),
          attendeeMemberIds: any(named: 'attendeeMemberIds'),
          previousLastCookedAt: any(named: 'previousLastCookedAt'),
        ),
      );
    });
  });

  // V-257: the recipe may stand on a party this week.
  group('Laga igen with parties', () {
    late _MockWeeks weeks;

    /// Friday of the fixtures' week, the day before the party.
    final friday = DateTime(2099, 1, 9, 17);
    Finder rows() => find.byKey(const ValueKey('cookAgainButton'));

    setUp(() {
      registerFallbackValue(friday);
      weeks = _MockWeeks();
      GetIt.instance.registerSingleton<WeeklyMenuPlanService>(weeks);
    });

    void switchedTo(bool on) {
      final flags = _MockFlags();
      when(() => flags.isEnabled(any())).thenReturn(on);
      GetIt.instance.registerSingleton<FeatureFlagService>(flags);
    }

    /// The history holds the party's main dish.
    Future<List<RouteSettings>> openHistory(WidgetTester tester) => open(
      tester,
      held: [RecipeFactory.build(id: 'roast', title: 'Stek')],
      cooks: [event('e1', 'roast'), event('e2', 'roast')],
    );

    testWidgets('a dish on a party goes to cooking mode with what its guests '
        'need, after one read', (tester) async {
      switchedTo(true);
      when(() => weeks.readWeekFromServer(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(
          plan: saturdayParty(needs: nutFree),
          readFailed: false,
        ),
      );

      await withClock(Clock.fixed(friday), () async {
        final pushed = await openHistory(tester);
        await tester.tap(rows().first);
        await tester.pumpAndSettle();

        final arguments = pushed.single.arguments as Map<String, dynamic>;
        expect((arguments['guestNeeds'] as GuestNeeds).keys, nutFree);
        expect(arguments.containsKey('weekVariants'), isFalse);
        verify(() => weeks.readWeekFromServer(any())).called(1);

        // The recipe page looks the guests up itself, and is not the week's.
        await tester.tap(find.text('stub Skriv stegen'));
        await tester.pumpAndSettle();
        expect(pushed.last.arguments, isA<Recipe>());
      });
    });

    for (final (day, needs) in [
      (DayOfWeek.sat, nutFree),
      (DayOfWeek.sun, null),
    ]) {
      testWidgets('a recipe only in a box on $day, the party being on '
          'Saturday, goes to cooking mode with $needs', (tester) async {
        switchedTo(true);
        when(() => weeks.readWeekFromServer(any())).thenAnswer(
          (_) async => WeeklyMenuPlanRead(
            plan: saturdayParty(needs: nutFree, main: 'other').copyWith(
              lunchboxes: {
                BoxSlots.lunch(day): const Lunchbox(
                  source: LunchboxSource.prepDay,
                  recipeId: 'roast',
                ),
              },
            ),
            readFailed: false,
          ),
        );

        await withClock(Clock.fixed(friday), () async {
          final pushed = await openHistory(tester);
          await tester.tap(rows().first);
          await tester.pumpAndSettle();

          final arguments = pushed.single.arguments as Map<String, dynamic>;
          expect((arguments['guestNeeds'] as GuestNeeds?)?.keys, needs);
        });
      });
    }

    testWidgets('while the week is read the link says it works and a second '
        'tap, there or on another row, does nothing', (tester) async {
      switchedTo(true);
      final answer = Completer<WeeklyMenuPlanRead>();
      when(
        () => weeks.readWeekFromServer(any()),
      ).thenAnswer((_) => answer.future);
      final handle = tester.ensureSemantics();

      await withClock(Clock.fixed(friday), () async {
        final pushed = await openHistory(tester);
        expect(find.byType(ButtonPlateLine), findsNothing);
        await tester.tap(rows().first);
        await tester.pump();

        expect(find.byType(ButtonPlateLine), findsOneWidget);
        final busy = tester.getSemantics(
          find.byWidgetPredicate((w) => w is BusyButtonSemantics && w.busy),
        );
        expect(busy.label, 'Laga Stek igen');
        expect(busy.value, 'Laddar');

        await tester.tap(rows().first, warnIfMissed: false);
        await tester.tap(rows().last);
        await tester.pump();
        expect(pushed, isEmpty);

        answer.complete(
          WeeklyMenuPlanRead(
            plan: saturdayParty(needs: nutFree),
            readFailed: false,
          ),
        );
        await tester.pumpAndSettle();
        expect(pushed, hasLength(1));
        verify(() => weeks.readWeekFromServer(any())).called(1);

        await tester.tap(find.text('stub Avsluta'));
        await tester.pumpAndSettle();
        expect(find.byType(ButtonPlateLine), findsNothing);
      });
      handle.dispose();
    });

    testWidgets('leaving the page before the week is read opens nothing', (
      tester,
    ) async {
      switchedTo(true);
      final answer = Completer<WeeklyMenuPlanRead>();
      when(
        () => weeks.readWeekFromServer(any()),
      ).thenAnswer((_) => answer.future);

      await withClock(Clock.fixed(friday), () async {
        final pushed = await openHistory(tester);
        await tester.tap(rows().first);
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
        answer.complete(
          WeeklyMenuPlanRead(plan: saturdayParty(), readFailed: false),
        );
        await tester.pumpAndSettle();

        expect(pushed, isEmpty);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('a week that cannot be read is not taken for no party', (
      tester,
    ) async {
      switchedTo(true);
      when(
        () => weeks.readWeekFromServer(any()),
      ).thenAnswer((_) async => throw StateError('offline'));
      when(
        () => weeks.readWeekCopy(any()),
      ).thenAnswer((_) async => throw StateError('no copy'));

      await withClock(Clock.fixed(friday), () async {
        final pushed = await openHistory(tester);
        await tester.tap(rows().first);
        await tester.pumpAndSettle();

        final arguments = pushed.single.arguments as Map<String, dynamic>;
        expect((arguments['guestNeeds'] as GuestNeeds).isRead, isFalse);
      });
    });

    testWidgets('switched off, no week is read and the link never waits', (
      tester,
    ) async {
      switchedTo(false);

      await withClock(Clock.fixed(friday), () async {
        final pushed = await openHistory(tester);
        await tester.tap(rows().first);
        await tester.pump();

        expect(pushed, hasLength(1));
        expect(
          (pushed.single.arguments as Map<String, dynamic>).containsKey(
            'guestNeeds',
          ),
          isFalse,
        );
        verifyNever(() => weeks.readWeekFromServer(any()));
        verifyNever(() => weeks.readWeekCopy(any()));
      });
    });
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
