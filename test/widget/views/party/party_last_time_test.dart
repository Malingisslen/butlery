/// BUT-2546, V-255: "Senast ni bjöd" on the party's page.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/views/party/party_dinner_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';
import '../../../test_support/week_wish_fixtures.dart';

const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;
const _row = ValueKey('party-last');
const _use = ValueKey('party-last-use');

class _Teen extends Mock implements HouseholdWeekViewModel {}

void main() {
  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    // Tracks nothing, so only the guests' needs can raise a question.
    final user = MockUserService();
    stubOwnPreferences(user, partyHousehold, useHouseholdAllergens: false);
    TestServiceLocator.registerSingleton<OwnProfileReader>(user);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  final now = clock.now();
  final lastMonday = IsoWeekUtils.weekStartOf(
    DateTime(now.year, now.month, now.day - 7),
  );

  /// Last week's Saturday: a party for six that had to be free of nuts.
  WeeklyMenuPlan lastWeek({
    String main = 'roast',
    String? mainOwner,
    String starter = 'soup',
    String dessert = 'cake',
    String? householdId,
    String? starterOwner,
  }) => partyWeek(
    monday: lastMonday,
    householdId: householdId,
    entries: [
      partyDish(
        'old-main',
        _sat,
        recipeId: main,
      ).copyWith(recipeOwnerId: mainOwner),
      partyDish(
        'old-starter',
        _sat,
        recipeId: starter,
        course: PartyCourse.starter,
      ).copyWith(recipeOwnerId: starterOwner),
      partyDish(
        'old-dessert',
        _sat,
        recipeId: dessert,
        course: PartyCourse.dessert,
      ),
    ],
    parties: {_sat: nutFree},
    counts: {_sat: 6},
  );

  /// The party being planned, with only a main dish.
  WeeklyMenuPlan planned({
    Set<String> needs = const {},
    String? householdId,
    bool main = true,
  }) => partyWeek(
    householdId: householdId,
    entries: [if (main) partyDish('e-main', _sat, recipeId: 'safe')],
    parties: {_sat: needs},
    counts: {_sat: 8},
  );

  Future<PartyWeek> open(
    WidgetTester tester,
    WeeklyMenuPlan plan, {
    WeeklyMenuPlan? before,
    HouseholdWeekViewModel? household,
    void Function(PartyWeek week)? arrange,
  }) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final week = PartyWeek(plan);
    addTearDown(week.dispose);
    if (before != null) week.earlier[lastMonday] = before;
    arrange?.call(week);
    await week.load();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: PartyDinnerView(
          vm: week.vm,
          day: _sat,
          household: household,
          householdSize: (_) => 3,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return week;
  }

  Future<void> use(WidgetTester tester) async {
    await tester.tap(find.byKey(_use));
    await tester.pumpAndSettle();
  }

  Map<PartyCourse?, String> dishes(PartyWeek week) => {
    null: ?week.stored.entryAt(_sat, _middag)?.recipeId,
    for (final e in week.stored.partyExtrasOn(_sat)) e.course: e.recipeId,
  };

  testWidgets('shows the dishes and how many ate, never what they had to be', (
    tester,
  ) async {
    await open(tester, planned(), before: lastWeek());

    expect(find.text('SENAST NI BJÖD'), findsOneWidget);
    expect(find.text('Stek'), findsOneWidget);
    expect(find.text('Soppa, Kaka · 6 åt'), findsOneWidget);
    expect(find.textContaining('ötfri'), findsNothing);
  });

  group('is not there', () {
    testWidgets('without an earlier party', (tester) async {
      await open(tester, planned());
      expect(find.byKey(_row), findsNothing);
    });

    testWidgets('once the party has another dish, and then reads nothing', (
      tester,
    ) async {
      final week = await open(tester, saturdayParty(), before: lastWeek());
      expect(find.byKey(_row), findsNothing);
      expect(week.serverReads, isEmpty);
    });

    testWidgets('offline, where nobody knows what the last one was', (
      tester,
    ) async {
      await open(
        tester,
        planned(),
        before: lastWeek(),
        arrange: (week) => week.online = false,
      );
      expect(find.byKey(_row), findsNothing);
    });

    testWidgets('for a teen on the household\'s week', (tester) async {
      final teen = _Teen();
      when(() => teen.isTeen).thenReturn(true);
      when(() => teen.roster).thenReturn(const []);
      final week = await open(
        tester,
        planned(householdId: 'h'),
        before: lastWeek(householdId: 'h'),
        household: teen,
      );
      expect(find.byKey(_row), findsNothing);
      expect(week.serverReads, isEmpty);
    });
  });

  testWidgets('"Använd igen" lays the dishes in, in one save, and leaves the '
      'old needs and count behind', (tester) async {
    final week = await open(tester, planned(), before: lastWeek());

    await use(tester);

    expect(dishes(week), {
      null: 'roast',
      PartyCourse.starter: 'soup',
      PartyCourse.dessert: 'cake',
    });
    expect(week.saves, 1);
    expect(week.stored.storedNeedsOn(_sat), isEmpty);
    expect(week.stored.eaterCountFor(_sat, _middag), 8);
    expect(week.stored.entries.map((e) => e.id), isNot(contains('old-main')));
    expect(find.byKey(_row), findsNothing);
    expect(
      find.text('Rätterna från förra gången är inlagda'),
      findsOneWidget,
    );
  });

  testWidgets('Ångra puts the page back as it was', (tester) async {
    final week = await open(tester, planned(), before: lastWeek());
    await use(tester);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(dishes(week), {null: 'safe'});
    expect(find.byKey(_row), findsOneWidget);
  });

  testWidgets('Ångra after another change says why it did nothing', (
    tester,
  ) async {
    final week = await open(tester, planned(), before: lastWeek());
    await use(tester);
    await week.vm.editParty(
      (now) => PartyEdits.make(now, day: _sat, count: 9),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(dishes(week)[PartyCourse.starter], 'soup');
    expect(week.stored.eaterCountFor(_sat, _middag), 9);
    expect(
      find.text('Veckan hade ändrats, så Ångra gick inte.'),
      findsOneWidget,
    );
  });

  testWidgets('works while the server has not answered', (tester) async {
    final week = await open(
      tester,
      planned(main: false),
      before: lastWeek(),
      arrange: (week) => week.serverAnswer = Completer<void>(),
    );

    await use(tester);

    expect(dishes(week)[null], 'roast');
    expect(find.text('Ångra'), findsOneWidget);
  });

  group('what the food must be this time', () {
    testWidgets('a dish that breaks it is said so, and no adds nothing', (
      tester,
    ) async {
      final week = await open(
        tester,
        planned(needs: nutFree),
        before: lastWeek(starter: 'nut'),
      );
      expect(find.text('Innehåller nötter'), findsOneWidget);

      await use(tester);
      expect(find.text('Lägg till ändå?'), findsOneWidget);
      expect(find.textContaining('nut innehåller'), findsOneWidget);
      await tester.tap(find.text('Avbryt'));
      await tester.pumpAndSettle();

      expect(dishes(week), {null: 'safe'});
      expect(week.saves, 0);
      expect(find.byKey(_use), findsOneWidget);
    });

    testWidgets('a dish nobody has checked is never said to be free', (
      tester,
    ) async {
      final week = await open(
        tester,
        planned(needs: nutFree),
        before: lastWeek(starter: 'unknown'),
      );
      expect(find.text('Ej kontrollerat'), findsOneWidget);

      await use(tester);

      expect(dishes(week)[PartyCourse.starter], 'unknown');
      expect(find.text('Ej kontrollerat'), findsOneWidget);
      expect(find.textContaining('enligt ingredienslistorna'), findsNothing);
    });

    testWidgets('last time\'s need says nothing of this one', (tester) async {
      await open(tester, planned(), before: lastWeek(starter: 'nut'));

      expect(find.text('Innehåller nötter'), findsNothing);
    });
  });

  testWidgets('a recipe that is gone is left out and named', (tester) async {
    final week = await open(
      tester,
      planned(),
      before: lastWeek(dessert: 'gone'),
    );

    await use(tester);

    expect(dishes(week), {null: 'roast', PartyCourse.starter: 'soup'});
    expect(find.textContaining('utom gone'), findsOneWidget);
  });

  group('another member\'s recipe', () {
    WeeklyMenuPlan household() => lastWeek(
      householdId: 'h',
      starter: 'theirs',
      starterOwner: 'other',
    );

    testWidgets('is read, asked about and stays theirs', (tester) async {
      final week = await open(
        tester,
        planned(householdId: 'h', needs: nutFree),
        before: household(),
        arrange: (week) => week.membersRecipes['theirs'] = wishRecipe(
          'theirs',
          title: 'Deras soppa',
          nuts: TriState.contains,
        ),
      );
      expect(find.text('Ej kontrollerat'), findsOneWidget);

      await use(tester);
      expect(find.textContaining('Deras soppa innehåller'), findsOneWidget);
      await tester.tap(find.text('Lägg till ändå'));
      await tester.pumpAndSettle();

      final row = week.stored.partyExtrasOn(_sat).first;
      expect(row.recipeId, 'theirs');
      expect(row.recipeOwnerId, 'other');
      expect(week.stored.entryAt(_sat, _middag)!.recipeOwnerId, 'test_user');
    });

    testWidgets('that may not be read is left out and named', (tester) async {
      final week = await open(
        tester,
        planned(householdId: 'h'),
        before: household(),
      );

      await use(tester);

      expect(dishes(week).containsKey(PartyCourse.starter), isFalse);
      expect(find.textContaining('utom theirs'), findsOneWidget);
    });

    testWidgets('that may not be read is named also when the only other dish '
        'is on the table already', (tester) async {
      final week = await open(
        tester,
        planned(householdId: 'h', needs: nutFree),
        before: lastWeek(
          householdId: 'h',
          main: 'safe',
          starter: 'theirs',
          starterOwner: 'other',
          dessert: 'gone',
        ),
      );

      await use(tester);

      expect(find.text('Gick inte att hämta: theirs och gone'), findsOneWidget);
      expect(dishes(week), {null: 'safe'});
      expect(week.saves, 0);
    });

    testWidgets('as the main dish takes the place of the one there and stays '
        'theirs', (tester) async {
      final week = await open(
        tester,
        planned(householdId: 'h'),
        before: lastWeek(householdId: 'h', main: 'theirs', mainOwner: 'other'),
        arrange: (week) => week.membersRecipes['theirs'] = wishRecipe(
          'theirs',
          title: 'Deras stek',
        ),
      );

      await use(tester);

      final main = week.stored.entryAt(_sat, _middag)!;
      expect(main.id, 'e-main');
      expect(main.recipeId, 'theirs');
      expect(main.recipeOwnerId, 'other');
    });

    testWidgets('kept as an own copy is laid in as one\'s own', (tester) async {
      final week = await open(
        tester,
        planned(householdId: 'h'),
        before: lastWeek(
          householdId: 'h',
          main: 'their-main',
          mainOwner: 'other',
          starter: 'theirs',
          starterOwner: 'other',
        ),
        arrange: (week) => week.keptCopies.addAll({
          'their-main': wishRecipe('main-copy'),
          'theirs': wishRecipe('starter-copy'),
        }),
      );

      await use(tester);

      final main = week.stored.entryAt(_sat, _middag)!;
      final starter = week.stored.partyExtrasOn(_sat).first;
      expect(
        (main.recipeId, main.recipeOwnerId),
        ('main-copy', 'test_user'),
      );
      expect(
        (starter.recipeId, starter.recipeOwnerId),
        ('starter-copy', 'test_user'),
      );
    });

    testWidgets('kept as an own copy that is on the table already offers '
        'nothing', (tester) async {
      await open(
        tester,
        partyWeek(
          householdId: 'h',
          entries: [partyDish('e-main', _sat, recipeId: 'main-copy')],
          parties: {_sat: const {}},
        ),
        before: partyWeek(
          monday: lastMonday,
          householdId: 'h',
          entries: [
            partyDish(
              'old-main',
              _sat,
              recipeId: 'their-main',
            ).copyWith(recipeOwnerId: 'other'),
          ],
          parties: {_sat: const {}},
        ),
        arrange: (week) =>
            week.keptCopies['their-main'] = wishRecipe('main-copy'),
      );

      expect(find.byKey(_row), findsNothing);
    });
  });

  testWidgets('fits a small phone at 200 % text', (tester) async {
    await open(tester, planned(needs: nutFree), before: lastWeek());
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(_use), 200);

    expect(tester.takeException(), isNull);
  });
}
