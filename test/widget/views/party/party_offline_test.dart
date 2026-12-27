/// BUT-2546: a party is made and changed while the server has not answered the
/// save, which is what being offline looks like to the app.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/views/party/party_dinner_view.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';

const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  WeeklyMenuPlan dinner() => partyWeek(
    entries: [partyDish('e-main', _sat, recipeId: 'roast')],
  );

  Future<PartyWeek> pump(
    WidgetTester tester,
    void Function(BuildContext context, PartyWeek week) open,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final week = PartyWeek(dinner());
    addTearDown(week.dispose);
    await week.load();
    week.serverAnswer = Completer<void>();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context, week),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return week;
  }

  testWidgets('a party is made, its page opens and it can be taken away with '
      'Ångra, all unanswered', (tester) async {
    final week = await pump(
      tester,
      (context, week) => makeAndOpenParty(
        context,
        vm: week.vm,
        day: _sat,
        household: null,
      ),
    );

    expect(find.byType(PartyDinnerView), findsOneWidget);
    expect(week.stored.isPartyOn(_sat), isTrue);

    await tester.tap(find.byKey(const ValueKey('party-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ta bort bjudningen'));
    await tester.pumpAndSettle();

    expect(find.byType(PartyDinnerView), findsNothing);
    expect(week.stored.isPartyOn(_sat), isFalse);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(week.stored.isPartyOn(_sat), isTrue);
  });

  testWidgets('"Vilka äter?" raised by a guest still leads to the party', (
    tester,
  ) async {
    await pump(
      tester,
      (context, week) => openEatersForMeal(
        context,
        vm: week.vm,
        roster: const [
          HouseholdRosterMember(
            memberId: 'a',
            type: HouseholdMemberType.user,
            displayName: 'Malin',
            isMinor: false,
          ),
        ],
        day: _sat,
        slot: _middag,
        perMealAllergens: false,
        openRecipe: (_, _) async {},
        partyEnabled: () => true,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('meal-box-plus')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('eaters-party')));
    await tester.pumpAndSettle();

    expect(find.byType(PartyDinnerView), findsOneWidget);
  });

  test('a dish is added and answered for without the server', () async {
    final week = PartyWeek(dinner());
    addTearDown(week.dispose);
    await week.load();
    week.serverAnswer = Completer<void>();

    await week.vm.editParty((p) => PartyEdits.make(p, day: _sat, count: 8));
    final added = await week.vm.addPartyDish(
      day: _sat,
      course: PartyCourse.starter,
      recipe: partyRecipes['soup']!,
    );

    expect(added, isTrue);
    expect(week.vm.plan!.partyExtrasOn(_sat).single.recipeId, 'soup');
  });

  test(
    'a save refused after the answer takes the party back and says so',
    () async {
      final week = PartyWeek(dinner());
      addTearDown(week.dispose);
      await week.load();
      final server = week.serverAnswer = Completer<void>();

      expect(
        await week.vm.editParty(
          (p) => PartyEdits.make(p, day: _sat, count: 8),
        ),
        isTrue,
      );
      server.completeError(StateError('refused'));
      await pumpEventQueue();

      expect(week.vm.plan!.isPartyOn(_sat), isFalse);
      expect(week.vm.error, isNotNull);
    },
  );
}
