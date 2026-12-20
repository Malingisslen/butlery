/// Hushållet del 6b in the week menu: the wishes page under ⋮ on a household
/// week, and "Önska en rätt" in the empty week of an account that cannot edit
/// it. Nothing reads a wish when the week opens (H-74).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/dish_wishes/dish_wishes_coming_along_line.dart';
import 'package:butlery/widgets/menu/household_week_line.dart';

import '../../infrastructure/di/test_service_locator.dart';
import 'veckomeny_flow_harness.dart';

class _MockWishes extends Mock implements HouseholdDishWishService {}

void main() {
  late VeckomenyFlowHarness h;
  late _MockWishes wishes;

  setUpAll(
    () => registerFallbackValue((ownerId: 'a', recipeId: 'b', title: 'c')),
  );

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    wishes = _MockWishes();
    when(() => wishes.list(any())).thenAnswer((_) async => const []);
    TestServiceLocator.registerMock<HouseholdDishWishService>(wishes);
  });

  tearDown(() => h.tearDown());

  void makeHouseholdWeek({required int dishes}) {
    h.seedWeek(dishes);
    final id = h.repository.plans.keys.single;
    final plan = h.repository.plans[id]!;
    h.repository.plans[id] = WeeklyMenuPlan(
      id: plan.id,
      userId: plan.userId,
      weekStartDate: plan.weekStartDate,
      entries: plan.entries,
      createdAt: plan.createdAt,
      updatedAt: plan.updatedAt,
      householdId: 'hh1',
    );
  }

  Future<void> open(WidgetTester tester, {required bool adult}) =>
      withClock(Clock.fixed(flowMonday), () async {
        if (!adult) {
          h.wishProfile.profile = h.wishProfile.profile.copyWith(
            isMinor: true,
          );
        }
        await h.pump(tester);
        await tester.pumpAndSettle();
      });

  const wishButton = ValueKey('veckomeny-wish-dish');

  testWidgets('a teen gets "Önska en rätt" in the empty household week, with '
      'no read when it opens, and it opens the sheet with own recipes only', (
    tester,
  ) async {
    makeHouseholdWeek(dishes: 0);
    await open(tester, adult: false);

    expect(find.byKey(wishButton), findsOneWidget);
    expect(find.text('Önska en rätt'), findsOneWidget);
    verifyNever(() => wishes.list(any()));

    await tester.tap(find.byKey(wishButton));
    await tester.pumpAndSettle();

    expect(find.text('Vem önskar?'), findsNothing);
    expect(find.text('Sök bland recept'), findsOneWidget);
    verifyNever(() => wishes.list(any()));
  });

  testWidgets('a teen with dishes in the week has no wish button', (
    tester,
  ) async {
    makeHouseholdWeek(dishes: 2);
    await open(tester, adult: false);
    expect(find.byKey(wishButton), findsNothing);
  });

  testWidgets('an adult has "Föreslå veckomeny" and no wish button in the '
      'empty week, and nothing is read when it opens', (tester) async {
    makeHouseholdWeek(dishes: 0);
    await open(tester, adult: true);

    expect(find.byKey(wishButton), findsNothing);
    expect(find.text('Föreslå veckomeny'), findsOneWidget);
    expect(find.textContaining('kommer med'), findsNothing);
    verifyNever(() => wishes.list(any()));
  });

  testWidgets('⋮ on a household week has "Önskat till nästa vecka", which '
      'opens the page and reads once', (tester) async {
    makeHouseholdWeek(dishes: 2);
    await open(tester, adult: true);
    verifyNever(() => wishes.list(any()));

    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Önskat till nästa vecka'));
    await tester.pumpAndSettle();

    expect(find.text('Inga önskningar än'), findsOneWidget);
    expect(find.text('Önska en rätt'), findsOneWidget);
    verify(() => wishes.list('hh1')).called(1);
  });

  testWidgets('⋮ on a person\'s own week has no wishes row', (tester) async {
    h.seedWeek(2);
    await open(tester, adult: true);

    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();
    expect(find.text('Önskat till nästa vecka'), findsNothing);
  });

  const teenHint =
      'En vuxen i hushållet planerar veckan. Du kan önska en rätt.';
  const usualHint =
      'Skapa en veckomeny från prompten ovan så fyller vi i dagarna åt dig.';

  testWidgets('a teen\'s empty household week says an adult plans it and '
      'that they can wish, not "från prompten ovan"', (tester) async {
    makeHouseholdWeek(dishes: 0);
    await open(tester, adult: false);

    expect(find.text(teenHint), findsOneWidget);
    expect(find.text(usualHint), findsNothing);
  });

  testWidgets('an adult\'s empty household week keeps the prompt hint', (
    tester,
  ) async {
    makeHouseholdWeek(dishes: 0);
    await open(tester, adult: true);

    expect(find.text(usualHint), findsOneWidget);
    expect(find.text(teenHint), findsNothing);
  });

  testWidgets('an empty week of a person\'s own keeps the prompt hint', (
    tester,
  ) async {
    h.seedWeek(0);
    await open(tester, adult: true);

    expect(find.text(usualHint), findsOneWidget);
  });

  group('"N önskningar kommer med"', () {
    // Owned by the recipe factory's owner, so the placed dish matches the
    // wish on recipe id and owner as a real suggestion's would.
    final wish = HouseholdDishWish(
      id: HouseholdDishWish.idFor('test_user', 'dinner-1'),
      recipeId: 'dinner-1',
      recipeOwnerId: 'test_user',
      recipeTitle: 'Middag 1',
      proposedBy: 'flow-user-1',
      votedInBy: const ['flow-user-1'],
    );

    // A household week saved for the Monday after [flowMonday], so there is a
    // non-empty week to move to that the suggestion never touched.
    void seedNextHouseholdWeek() {
      final here = h.repository.plans.values.single;
      final start = IsoWeekUtils.weekStartOf(
        flowMonday.add(const Duration(days: 7)),
      );
      final id = IsoWeekUtils.weekIdFor(here.userId, start);
      h.repository.plans[id] = WeeklyMenuPlan(
        id: id,
        userId: here.userId,
        weekStartDate: start,
        entries: [
          for (final e in here.entries)
            WeeklyMenuPlanEntry(
              id: 'next-${e.id}',
              day: e.day,
              slot: e.slot,
              recipeId: e.recipeId,
              recipeTitle: e.recipeTitle,
            ),
        ],
        createdAt: flowMonday,
        updatedAt: flowMonday,
        householdId: 'hh1',
      );
    }

    Future<WeeklyMenuPlanViewModel> placeWished(
      WidgetTester tester, {
      List<HouseholdDishWish>? placed,
    }) async {
      final planVm = tester
          .element(find.byType(HouseholdWeekLine))
          .read<WeeklyMenuPlanViewModel>();
      await withClock(Clock.fixed(flowMonday), () async {
        await planVm.applyGeneratedMenu(
          {
            'Middag': [flowDinner(1), flowDinner(2)],
          },
          now: flowMonday,
          dishWishes: DishWishPlacementResult(
            householdId: 'hh1',
            placed: placed ?? [wish],
          ),
        );
        await tester.pumpAndSettle();
      });
      return planVm;
    }

    testWidgets('shows on the week the suggestion placed wishes in, and not '
        'on another non-empty week nor after coming back', (tester) async {
      makeHouseholdWeek(dishes: 2);
      seedNextHouseholdWeek();
      await open(tester, adult: true);
      expect(find.byKey(DishWishesComingAlongLine.lineKey), findsNothing);

      final planVm = await placeWished(tester);
      expect(find.text('1 önskning kommer med'), findsOneWidget);

      await withClock(Clock.fixed(flowMonday), () async {
        await planVm.nextWeek();
        await tester.pumpAndSettle();
      });
      expect(planVm.plan?.entries, isNotEmpty);
      expect(find.byKey(DishWishesComingAlongLine.lineKey), findsNothing);

      await withClock(Clock.fixed(flowMonday), () async {
        await planVm.previousWeek();
        await tester.pumpAndSettle();
      });
      expect(find.byKey(DishWishesComingAlongLine.lineKey), findsNothing);
    });

    testWidgets('counts only the wished dishes that are in the week when it '
        'is placed', (tester) async {
      makeHouseholdWeek(dishes: 2);
      await open(tester, adult: true);

      // The result names two wishes; the menu applied lacks 'swapped-out',
      // as after that wished dish was swapped out in Lista.
      await placeWished(
        tester,
        placed: [
          wish,
          HouseholdDishWish(
            id: HouseholdDishWish.idFor('test_user', 'swapped-out'),
            recipeId: 'swapped-out',
            recipeOwnerId: 'test_user',
            recipeTitle: 'Bytt bort',
            proposedBy: 'flow-user-1',
            votedInBy: const ['flow-user-1'],
          ),
        ],
      );
      expect(find.text('1 önskning kommer med'), findsOneWidget);
      expect(find.textContaining('2 önskningar'), findsNothing);
    });

    testWidgets('a suggestion that placed no wishes shows no line', (
      tester,
    ) async {
      makeHouseholdWeek(dishes: 2);
      await open(tester, adult: true);
      final planVm = tester
          .element(find.byType(HouseholdWeekLine))
          .read<WeeklyMenuPlanViewModel>();
      await withClock(Clock.fixed(flowMonday), () async {
        await planVm.applyGeneratedMenu(
          {
            'Middag': [flowDinner(1)],
          },
          now: flowMonday,
          dishWishes: const DishWishPlacementResult(householdId: 'hh1'),
        );
        await tester.pumpAndSettle();
      });
      expect(find.byKey(DishWishesComingAlongLine.lineKey), findsNothing);
    });
  });
}
