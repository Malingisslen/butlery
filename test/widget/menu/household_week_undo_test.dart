/// Ångra on a household week (BUT-2561): it runs only while the dish is as my
/// action left it, and a refused one says so instead of staying silent.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../../test_support/base_unit_test.dart';
import 'household_week_harness.dart';

class _FakeEntry extends Fake implements WeeklyMenuPlanEntry {}

const _refused = 'Veckan hade ändrats, så Ångra gick inte.';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(hhWeek(const []));
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(<BoxSlot, Lunchbox>{});
  });

  late HouseholdWeekService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = HouseholdWeekService();
    addTearDown(service.writes.close);
    stubWeekEdits(service);
  });

  Future<WeeklyMenuPlanViewModel> pumpActions(
    WidgetTester tester,
    WeeklyMenuPlan plan,
  ) => pumpMealActions(tester, service, plan);

  Future<void> otherSaves(WidgetTester tester, WeeklyMenuPlan plan) async {
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    service.writes.add(plan.id);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String action) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> moveToThursdayLunch(WidgetTester tester) async {
    await choose(tester, 'Flytta');
    await tester.tap(find.text('tor'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Lunch'));
    await tester.pump();
    await tester.tap(
      find.ancestor(
        of: find.text('Flytta'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> replaceWithPasta(WidgetTester tester) async {
    prod_di.ServiceLocator.initialize(DIContainer());
    addTearDown(prod_di.ServiceLocator.reset);
    TestServiceLocator.registerMock<RecipeListViewModel>(
      MockRecipeListViewModel()..setRecipeListState(
        recipes: [RecipeFactory.build(id: 'pasta', title: 'Pasta')],
        isLoading: false,
      ),
    );
    await choose(tester, 'Sök bland alla recept');
    await tapText(tester, 'Pasta');
    await tapText(tester, 'Lägg till (1)');
  }

  final pancakes = hhDish('a', DayOfWeek.mon, 'Pannkakor');

  group('Ångra after "Ta bort"', () {
    void verifyLaidBack(int times) {
      WeeklyMenuPlan call() => service.restoreEntry(
        plan: any(named: 'plan'),
        entry: any(named: 'entry', that: isA<WeeklyMenuPlanEntry>()),
        lunchboxes: any(named: 'lunchboxes'),
      );
      if (times == 0) {
        verifyNever(call);
      } else {
        verify(call).called(times);
      }
    }

    testWidgets('lays the dish back while the week is as I left it', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpActions(tester, hhWeek([pancakes]));
        await choose(tester, 'Ta bort');
        expect(find.textContaining('Pannkakor borttagen'), findsOneWidget);

        await tapText(tester, 'Ångra');

        verifyLaidBack(1);
        expect(find.text(_refused), findsNothing);
      });
    });

    testWidgets('does not lay it back over someone else\'s change', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        final recipes = MockRecipes();
        final vm = await pumpMealActions(
          tester,
          service,
          hhWeek([pancakes]),
          recipeService: recipes,
        );
        when(
          () => recipes.getRecipeById('r-a'),
        ).thenReturn(RecipeFactory.build(id: 'r-a', title: 'Pannkakor'));
        await choose(tester, 'Ta bort');
        await otherSaves(
          tester,
          hhWeek([
            WeeklyMenuPlanEntry(
              id: 'a',
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              recipeId: 'r-gryta',
              recipeTitle: 'Gryta',
              changed: ChangeStamp(by: 'erik', at: hhNow),
            ),
          ]),
        );

        await tapText(tester, 'Ångra');

        verifyLaidBack(0);
        expect(find.text(_refused), findsOneWidget);

        await tapText(tester, 'Lägg tillbaka');

        // Their dish stands; mine waits in the tray.
        expect(vm.plan!.entries.single.recipeTitle, 'Gryta');
        expect(vm.overflow.map((r) => r.id), ['r-a']);
      });
    });

    testWidgets('on a personal week runs whatever has happened since', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpActions(tester, hhWeek([pancakes], household: null));
        await choose(tester, 'Ta bort');
        await otherSaves(
          tester,
          hhWeek([hhDish('a', DayOfWeek.mon, 'Gryta')], household: null),
        );

        await tapText(tester, 'Ångra');

        verifyLaidBack(1);
        expect(find.text(_refused), findsNothing);
      });
    });
  });

  group('Ångra after "Flytta"', () {
    void verifyMovedBack(int times) {
      WeeklyMenuPlan call() => service.moveEntry(
        plan: any(named: 'plan'),
        entryId: 'a',
        toDay: DayOfWeek.mon,
        toSlot: MealSlot.middag,
        takingBack: true,
      );
      if (times == 0) {
        verifyNever(call);
      } else {
        verify(call).called(times);
      }
    }

    testWidgets('moves it back while it is where I put it', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpActions(tester, hhWeek([pancakes]));
        await moveToThursdayLunch(tester);
        expect(find.textContaining('Pannkakor flyttad'), findsOneWidget);

        await tapText(tester, 'Ångra');

        verifyMovedBack(1);
        expect(find.text(_refused), findsNothing);
      });
    });

    testWidgets('does not move it back once someone else moved it, and '
        '"Lägg tillbaka" leaves their move alone', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        final vm = await pumpActions(tester, hhWeek([pancakes]));
        await moveToThursdayLunch(tester);
        await otherSaves(
          tester,
          hhWeek([
            hhDish(
              'a',
              DayOfWeek.fri,
              'Pannkakor',
              slot: MealSlot.lunch,
              by: 'erik',
            ),
          ]),
        );

        await tapText(tester, 'Ångra');

        verifyMovedBack(0);
        expect(find.text(_refused), findsOneWidget);
        // Nothing is left to put back, so the notice has no button.
        expect(find.text('Lägg tillbaka'), findsNothing);

        // Their move of the dish stands, and nothing goes to the tray.
        final there = vm.plan!.entries.single;
        expect((there.day, there.slot), (DayOfWeek.fri, MealSlot.lunch));
        expect(vm.overflow, isEmpty);
      });
    });
  });

  group('Ångra after "Byt rätt"', () {
    void verifySwappedBack(int times) {
      WeeklyMenuPlan call() => service.replaceEntryRecipe(
        plan: any(named: 'plan'),
        entryId: 'a',
        recipeId: 'r-a',
        recipeTitle: 'Pannkakor',
        recipeImageUrl: any(named: 'recipeImageUrl'),
      );
      if (times == 0) {
        verifyNever(call);
      } else {
        verify(call).called(times);
      }
    }

    testWidgets('swaps back while the dish is the one I picked', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpActions(tester, hhWeek([pancakes]));
        await replaceWithPasta(tester);
        expect(find.textContaining('Pannkakor bytt mot Pasta'), findsOne);

        await tapText(tester, 'Ångra');

        verifySwappedBack(1);
        expect(find.text(_refused), findsNothing);
      });
    });

    testWidgets('does not swap back once someone else changed the dish', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        final vm = await pumpActions(tester, hhWeek([pancakes]));
        await replaceWithPasta(tester);
        await otherSaves(
          tester,
          hhWeek([
            WeeklyMenuPlanEntry(
              id: 'a',
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              recipeId: 'r-gryta',
              recipeTitle: 'Gryta',
              changed: ChangeStamp(by: 'erik', at: hhNow),
            ),
          ]),
        );

        await tapText(tester, 'Ångra');

        verifySwappedBack(0);
        expect(find.text(_refused), findsOneWidget);

        await tapText(tester, 'Lägg tillbaka');

        // Their swap stands; the old dish is never written over it.
        expect(vm.plan!.entries.single.recipeTitle, 'Gryta');
        verifySwappedBack(0);
      });
    });
  });

  group('Ångra after "Rensa veckan"', () {
    Future<void> clearHouseholdWeek(WidgetTester tester) async {
      await tapText(tester, 'töm');
      await tester.tap(find.text('Rensa').last);
      await tester.pumpAndSettle();
      expect(find.text('Veckan rensad'), findsOneWidget);
    }

    testWidgets('a refused one on a household week says so', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        final vm = await pumpActions(tester, hhWeek([pancakes]));
        await clearHouseholdWeek(tester);
        await otherSaves(
          tester,
          hhWeek([hhDish('x', DayOfWeek.mon, 'Gryta', by: 'erik')]),
        );

        await tapText(tester, 'Ångra');

        expect(find.text(_refused), findsOneWidget);
        expect(vm.error, isNull);
      });
    });

    testWidgets('"Lägg tillbaka" lays free meals back and sends the dish of '
        'a filled meal to the tray', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        final recipes = MockRecipes();
        final soup = hhDish('b', DayOfWeek.tue, 'Soppa');
        final vm = await pumpMealActions(
          tester,
          service,
          hhWeek([pancakes, soup]),
          recipeService: recipes,
        );
        when(
          () => recipes.getRecipeById('r-a'),
        ).thenReturn(RecipeFactory.build(id: 'r-a', title: 'Pannkakor'));
        await clearHouseholdWeek(tester);
        await otherSaves(
          tester,
          hhWeek([hhDish('x', DayOfWeek.mon, 'Gryta', by: 'erik')]),
        );
        await tapText(tester, 'Ångra');
        expect(find.text(_refused), findsOneWidget);

        await tapText(tester, 'Lägg tillbaka');

        expect(
          vm.plan!.entries.map((e) => e.recipeTitle).toList()..sort(),
          ['Gryta', 'Soppa'],
        );
        expect(vm.overflow.map((r) => r.id), ['r-a']);
        expect(vm.error, isNull);
      });
    });

    testWidgets('one that failed with an error adds no second notice', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        final vm = await pumpActions(tester, hhWeek([pancakes]));
        await clearHouseholdWeek(tester);
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(Exception('offline'));

        await tapText(tester, 'Ångra');

        expect(vm.error, isNotNull);
        expect(find.text(_refused), findsNothing);
      });
    });

    testWidgets('a refused one on a personal week stays silent', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        final vm = await pumpActions(
          tester,
          hhWeek([pancakes], household: null),
        );
        await tapText(tester, 'töm');
        expect(find.text('Veckan rensad'), findsOneWidget);
        when(
          () => service.saveRevision(any(), previous: any(named: 'previous')),
        ).thenThrow(
          WeekPlanConflictException(hhWeek(const [], household: null)),
        );

        await tapText(tester, 'Ångra');

        expect(vm.error, isNull);
        expect(find.text(_refused), findsNothing);
      });
    });
  });

  testWidgets('opening a dish\'s actions counts its change as seen', (
    tester,
  ) async {
    await withClock(Clock.fixed(hhNow), () async {
      final changed = hhDish('a', DayOfWeek.mon, 'Pannkakor', by: 'erik');
      final seen = SeenChangesStore(writeDelay: Duration.zero);
      final household = HouseholdWeekViewModel(
        loadRoster: () async => hhRoster,
        currentUserId: () => 'me',
        isAdult: () => true,
        seen: seen,
      );
      addTearDown(household.dispose);
      final vm = await pumpActions(tester, hhWeek([changed]));
      await tester.pumpWidget(
        hhApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMealActions(
                  context,
                  vm: vm,
                  day: DayOfWeek.mon,
                  slot: MealSlot.middag,
                  openRecipe: (_) {},
                  household: household,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      expect(seen.isSeen('a', changed.changed!.at), isFalse);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(seen.isSeen('a', changed.changed!.at), isTrue);
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
