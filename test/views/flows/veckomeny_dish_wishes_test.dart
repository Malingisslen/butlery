/// Hushållet del 6b in the week menu: the wishes page under ⋮ on a household
/// week, and "Önska en rätt" in the empty week of an account that cannot edit
/// it. Nothing reads a wish when the week opens (H-74).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';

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
}
