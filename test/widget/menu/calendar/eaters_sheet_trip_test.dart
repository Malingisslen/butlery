// "Vilka äter?" with someone away on a trip (hushållet del 5b): the
// traveller is a locked "Bortrest" chip outside the count, and the choice
// the sheet ends on keeps their stored tick, so the stored week never gets
// the trip in its away list.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

const _roster = [
  HouseholdRosterMember(
    memberId: 'a',
    type: HouseholdMemberType.user,
    displayName: 'Malin',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'erik',
    type: HouseholdMemberType.user,
    displayName: 'Erik',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'c',
    type: HouseholdMemberType.profile,
    displayName: 'Olle',
    isMinor: true,
  ),
];

class _Result {
  EatersChoice? choice;
}

Future<_Result> _open(
  WidgetTester tester, {
  List<String>? presentIds,
  Set<String> travellers = const {'erik'},
}) async {
  tester.view.physicalSize = const Size(420, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final result = _Result();
  await tester.pumpWidget(
    createLocalizedTestApp(
      child: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () async {
              result.choice = await showEatersSheet(
                context,
                roster: _roster,
                subtitle: 'Middag på tisdag',
                presentIds: presentIds,
                count: null,
                perMealAllergens: true,
                travellerIds: travellers,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return result;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

String _count(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('meal-box-value'))).data!;

/// The household week as stored after the sheet's choice is saved, through
/// the same service call `setSlotPresence` makes.
WeeklyMenuPlan _saved(WeeklyMenuPlan stored, EatersChoice choice) =>
    WeeklyMenuPlanService.withEaters(
      plan: stored,
      day: DayOfWeek.tue,
      slots: const [MealSlot.middag],
      memberIds: choice.memberIds,
      awayMemberIds: choice.awayIds,
      count: choice.count,
    );

WeeklyMenuPlan _household() => WeeklyMenuPlan.emptyHousehold(
  householdId: 'h1',
  date: DateTime(2026, 12, 21),
);

void main() {
  testWidgets('the traveller is a locked "Bortrest" chip outside the count', (
    tester,
  ) async {
    await _open(tester);

    expect(find.text('Bortrest'), findsOneWidget);
    expect(_count(tester), '2');

    // A tap on the traveller changes nothing.
    await _tap(tester, find.text('Erik'));
    expect(_count(tester), '2');
    expect(find.text('Bortrest'), findsOneWidget);
  });

  testWidgets('the locked chip is no button for a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    bool isButton(String name) => tester
        .getSemantics(find.text(name))
        .getSemanticsData()
        .flagsCollection
        .isButton;
    expect(isButton('Malin'), isTrue);
    expect(isButton('Erik'), isFalse);
    handle.dispose();
  });

  testWidgets('"Klar" without a change saves nothing: presence stays null', (
    tester,
  ) async {
    final result = await _open(tester);
    await _tap(tester, find.text('Klar'));

    // Null is no save at all, so the stored presence stays null.
    expect(result.choice, isNull);
  });

  testWidgets('unticking someone else keeps the traveller out of awayBySlot', (
    tester,
  ) async {
    final result = await _open(tester);
    await _tap(tester, find.text('Olle'));
    expect(_count(tester), '1');
    await _tap(tester, find.text('Klar'));

    final choice = result.choice!;
    expect(choice.memberIds, ['a', 'erik']);
    expect(choice.awayIds, ['c']);
    final saved = _saved(_household(), choice);
    expect(saved.awayBySlot[DayOfWeek.tue]?[MealSlot.middag], ['c']);
    expect(saved.presentMemberIdsFor(DayOfWeek.tue, MealSlot.middag), [
      'a',
      'erik',
    ]);
  });

  testWidgets('"everyone" is everyone who is not travelling', (tester) async {
    final result = await _open(tester, presentIds: const ['a', 'erik']);
    await _tap(tester, find.text('Olle'));
    await _tap(tester, find.text('Klar'));

    // Erik was stored as home, so ticking the rest back is "everyone".
    expect(result.choice!.memberIds, isNull);
    expect(result.choice!.awayIds, isEmpty);
  });

  testWidgets('a traveller stored as away stays exactly as stored', (
    tester,
  ) async {
    final result = await _open(tester, presentIds: const ['a', 'c']);
    expect(_count(tester), '2');
    await _tap(tester, find.text('Olle'));
    await _tap(tester, find.text('Klar'));

    expect(result.choice!.memberIds, ['a']);
    expect(result.choice!.awayIds, ['erik', 'c']);
  });

  testWidgets('the last one home cannot be unticked', (tester) async {
    await _open(tester, presentIds: const ['a', 'erik']);
    expect(_count(tester), '1');
    await _tap(tester, find.text('Malin'));
    expect(_count(tester), '1');
  });

  testWidgets('without a trip every chip is a toggle as before', (
    tester,
  ) async {
    final result = await _open(tester, travellers: const {});
    expect(find.text('Bortrest'), findsNothing);
    expect(_count(tester), '3');
    await _tap(tester, find.text('Erik'));
    await _tap(tester, find.text('Klar'));
    expect(result.choice!.awayIds, ['erik']);
  });
}
