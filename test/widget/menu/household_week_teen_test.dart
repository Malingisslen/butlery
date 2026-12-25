/// The household week for an account that cannot edit it, and what opening a
/// dish does to its "Ändrad av" line (BUT-2561 del 2c).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../test_support/base_unit_test.dart';
import 'household_week_harness.dart';

void main() {
  const changeNote = CalendarChangedDot.dotKey;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(hhWeek(const []));
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> dragFromTo(WidgetTester tester, Finder from, Finder to) async {
    final gesture = await tester.startGesture(tester.getCenter(from));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(to));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  void stubMoveEntryAsNoOp(HouseholdWeekRig rig) {
    when(
      () => rig.service.moveEntry(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
      ),
    ).thenAnswer((i) => i.namedArguments[#plan] as WeeklyMenuPlan);
  }

  void expectNoMoveEntry(HouseholdWeekRig rig) => verifyNever(
    () => rig.service.moveEntry(
      plan: any(named: 'plan'),
      entryId: any(named: 'entryId'),
      toDay: any(named: 'toDay'),
      toSlot: any(named: 'toSlot'),
    ),
  );

  group('an account that cannot edit', () {
    testWidgets('a dish whose recipe is not on this device opens nothing, '
        'not even the actions', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        final rig = await pumpHouseholdCalendar(
          tester,
          hhWeek([hhDish('a', DayOfWeek.mon, 'Pannkakor')]),
          adult: false,
        );

        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();

        expect(rig.opened, isEmpty);
        expect(find.text('Sök bland alla recept'), findsNothing);
        expect(find.text('Ta bort'), findsNothing);
        await hhLeave(tester);
      });
    });

    for (final asList in [false, true]) {
      testWidgets('the recipe opens as the tapped dish is cooked, '
          '${asList ? 'Lista' : 'Kalender'} (BUT-2488)', (tester) async {
        const swap = EntryVariant(
          kind: EntryVariantKind.swap,
          ingredientIndex: 0,
          lineHash: '0123456789abcdef',
          chosen: 'havregrädde',
        );
        await withClock(Clock.fixed(hhNow), () async {
          final recipe = RecipeFactory.build(id: 'r-a', title: 'Pannkakor');
          final rig = await pumpHouseholdCalendar(
            tester,
            hhWeek([
              hhDish('a', DayOfWeek.mon, 'Pannkakor').copyWith(
                variants: [swap],
              ),
            ]),
            adult: false,
            asList: asList,
          );
          when(() => rig.recipes.getRecipeById('r-a')).thenReturn(recipe);

          await tester.tap(find.text('Pannkakor'));
          await tester.pumpAndSettle();

          final args = decodeRecipeDetailRouteArgs(rig.opened.single.arguments);
          expect(args.weekVariants, [swap]);
          await hhLeave(tester);
        });
      });
    }

    testWidgets('a dish whose recipe is on this device opens that recipe', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        final recipe = RecipeFactory.build(id: 'r-a', title: 'Pannkakor');
        final rig = await pumpHouseholdCalendar(
          tester,
          hhWeek([hhDish('a', DayOfWeek.mon, 'Pannkakor')]),
          adult: false,
        );
        when(() => rig.recipes.getRecipeById('r-a')).thenReturn(recipe);

        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();

        expect(rig.opened.map((r) => r.name), [Routes.recipeDetail]);
        final args = decodeRecipeDetailRouteArgs(rig.opened.single.arguments);
        expect(args.recipe?.id, 'r-a');
        expect(args.weekVariants, isEmpty);
        expect(find.text('Sök bland alla recept'), findsNothing);
        await hhLeave(tester);
      });
    });

    testWidgets('an adult tapping the same dish gets the actions', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        final rig = await pumpHouseholdCalendar(
          tester,
          hhWeek([hhDish('a', DayOfWeek.mon, 'Pannkakor')]),
        );

        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();

        expect(find.text('Sök bland alla recept'), findsOneWidget);
        expect(rig.opened, isEmpty);
        await hhLeave(tester);
      });
    });

    testWidgets('a dish cannot be dragged to another meal, an adult\'s can', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        final plan = hhWeek([
          hhDish('a', DayOfWeek.mon, 'Pannkakor'),
          hhDish('b', DayOfWeek.tue, 'Soppa'),
        ]);

        final adult = await pumpHouseholdCalendar(tester, plan);
        stubMoveEntryAsNoOp(adult);
        await dragFromTo(tester, find.text('Pannkakor'), find.text('Soppa'));
        verify(
          () => adult.service.moveEntry(
            plan: any(named: 'plan'),
            entryId: 'a',
            toDay: DayOfWeek.tue,
            toSlot: MealSlot.middag,
          ),
        ).called(1);
        await hhLeave(tester);

        final teen = await pumpHouseholdCalendar(tester, plan, adult: false);
        stubMoveEntryAsNoOp(teen);
        await dragFromTo(tester, find.text('Pannkakor'), find.text('Soppa'));
        expectNoMoveEntry(teen);
        await hhLeave(tester);
      });
    });

    Map<BoxSlot, Lunchbox> soupBox() => {
      BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
        source: LunchboxSource.suggestion,
        recipeId: 'r-soup',
        recipeTitle: 'Soppa',
      ),
    };

    testWidgets('a lunchbox opens nothing, an adult\'s opens its actions', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        final plan = hhWeek([
          hhDish('a', DayOfWeek.mon, 'Pannkakor'),
        ], lunchboxes: soupBox());

        await pumpHouseholdCalendar(tester, plan);
        await tester.tap(find.text('Soppa'));
        await tester.pumpAndSettle();
        expect(find.text('Ändra lådan'), findsOneWidget);
        await hhLeave(tester);

        await pumpHouseholdCalendar(tester, plan, adult: false);
        await tester.tap(find.text('Soppa'));
        await tester.pumpAndSettle();
        expect(find.text('Ändra lådan'), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        await hhLeave(tester);
      });
    });

    testWidgets('the övrigt cell neither opens its list nor lets its dish '
        'be dragged, an adult\'s does both', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        final plan = hhWeek([
          hhDish('a', DayOfWeek.mon, 'Frukt', slot: MealSlot.ovrigt),
          hhDish('b', DayOfWeek.tue, 'Soppa'),
        ]);

        final adult = await pumpHouseholdCalendar(tester, plan);
        stubMoveEntryAsNoOp(adult);
        await tester.tap(find.text('Frukt'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Övrigt på'), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await dragFromTo(tester, find.text('Frukt'), find.text('Soppa'));
        verify(
          () => adult.service.moveEntry(
            plan: any(named: 'plan'),
            entryId: 'a',
            toDay: DayOfWeek.tue,
            toSlot: MealSlot.middag,
          ),
        ).called(1);
        await hhLeave(tester);

        final teen = await pumpHouseholdCalendar(tester, plan, adult: false);
        stubMoveEntryAsNoOp(teen);
        await tester.tap(find.text('Frukt'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Övrigt på'), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        await dragFromTo(tester, find.text('Frukt'), find.text('Soppa'));
        expectNoMoveEntry(teen);
        await hhLeave(tester);
      });
    });
  });

  group('the list for an account that cannot edit', () {
    final plan = hhWeek([hhDish('a', DayOfWeek.mon, 'Pannkakor')]);
    Finder dragHandle() => find.byIcon(ButleryIcons.drag);

    testWidgets('has no drag handle and no add row, an adult\'s has both', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(tester, plan, asList: true);
        expect(dragHandle(), findsOneWidget);
        expect(find.text('Lägg till middag'), findsWidgets);
        await hhLeave(tester);

        await pumpHouseholdCalendar(tester, plan, adult: false, asList: true);
        expect(find.byType(WeekMealList), findsOneWidget);
        expect(find.text('Pannkakor'), findsOneWidget);
        expect(dragHandle(), findsNothing);
        expect(find.text('Lägg till middag'), findsNothing);
        expect(find.text('Inga rätter ännu'), findsWidgets);
        await hhLeave(tester);
      });
    });

    testWidgets('an empty meal opens nothing, a dish opens only a recipe '
        'this device can read', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        final rig = await pumpHouseholdCalendar(
          tester,
          plan,
          adult: false,
          asList: true,
        );

        await tester.tap(find.text('Inga rätter ännu').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();
        expect(rig.opened, isEmpty);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byType(Dialog), findsNothing);

        when(
          () => rig.recipes.getRecipeById('r-a'),
        ).thenReturn(RecipeFactory.build(id: 'r-a', title: 'Pannkakor'));
        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();
        expect(rig.opened.map((r) => r.name), [Routes.recipeDetail]);
        expect(find.text('Byt rätt'), findsNothing);
        await hhLeave(tester);
      });
    });
  });

  group('opening another member\'s changed dish', () {
    final plan = hhWeek([
      hhDish('a', DayOfWeek.mon, 'Pannkakor', by: 'erik'),
      hhDish('b', DayOfWeek.tue, 'Soppa', by: 'erik'),
    ]);

    // The same dish saved again by the same member, so the screen gets a new
    // week object whose line has to be worked out afresh.
    WeeklyMenuPlan savedAgain() => plan.copyWith(entries: [...plan.entries]);

    testWidgets('the "Ändrad av" dot on it goes, the other dish keeps '
        'its line, and it stays gone when the week is read again', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        final rig = await pumpHouseholdCalendar(tester, plan);
        expect(find.byKey(changeNote), findsNWidgets(2));

        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();

        expect(find.byKey(changeNote), findsOneWidget);
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text('Soppa'),
              matching: find.byType(CalendarDishCell),
            ),
            matching: find.byKey(changeNote),
          ),
          findsOneWidget,
        );

        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await rig.otherSaves(tester, savedAgain());

        expect(find.byKey(changeNote), findsOneWidget);
        expect(find.text('Pannkakor'), findsOneWidget);
        await hhLeave(tester);
      });
    });

    testWidgets('an account that cannot edit marks it seen too, though '
        'nothing opens', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        final rig = await pumpHouseholdCalendar(tester, plan, adult: false);
        expect(find.byKey(changeNote), findsNWidgets(2));

        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();
        expect(find.byKey(changeNote), findsOneWidget);

        await rig.otherSaves(tester, savedAgain());

        expect(find.byKey(changeNote), findsOneWidget);
        await hhLeave(tester);
      });
    });
  });

  testWidgets('the övrigt cell says who changed its first dish, and only '
      'its first', (tester) async {
    await withClock(Clock.fixed(hhNow), () async {
      await pumpHouseholdCalendar(
        tester,
        hhWeek([
          hhDish('a', DayOfWeek.mon, 'Frukt', slot: MealSlot.ovrigt),
          hhDish(
            'b',
            DayOfWeek.mon,
            'Nötter',
            slot: MealSlot.ovrigt,
            by: 'erik',
          ),
          hhDish('c', DayOfWeek.tue, 'Bröd', slot: MealSlot.ovrigt, by: 'erik'),
          hhDish('d', DayOfWeek.tue, 'Ost', slot: MealSlot.ovrigt),
        ]),
      );

      Finder noteIn(String title) => find.descendant(
        of: find.ancestor(
          of: find.text(title),
          matching: find.byType(CalendarDishCell),
        ),
        matching: find.byKey(changeNote),
      );

      expect(noteIn('Bröd +1'), findsOneWidget);
      expect(find.byTooltip('Ändrad av Erik i dag'), findsOneWidget);
      expect(noteIn('Frukt +1'), findsNothing);
      await hhLeave(tester);
    });
  });
}
