import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

const _roster = [
  HouseholdRosterMember(
    memberId: 'a',
    type: HouseholdMemberType.user,
    displayName: 'Malin',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'b',
    type: HouseholdMemberType.profile,
    displayName: 'Ester',
    isMinor: true,
  ),
  HouseholdRosterMember(
    memberId: 'c',
    type: HouseholdMemberType.profile,
    displayName: 'Olle',
    isMinor: true,
  ),
];

const _plus = ValueKey('meal-box-plus');
const _minus = ValueKey('meal-box-minus');
const _guestNote =
    'Gäst med allergi? Skriv det i veckans önskemål, till exempel ”utan nötter”.';
const _allergyNote = 'Allergier kollas mot dem som äter.';

class _Result {
  bool done = false;
  EatersChoice? choice;
}

Future<_Result> _open(
  WidgetTester tester, {
  List<String>? presentIds,
  int? count,
  bool perMealAllergens = false,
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
                subtitle: 'Lunch på måndag',
                presentIds: presentIds,
                count: count,
                perMealAllergens: perMealAllergens,
              );
              result.done = true;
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

String _count(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('meal-box-value'))).data!;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

bool _ticked(WidgetTester tester, String name) => tester
    .widget<Semantics>(
      find.ancestor(
        of: find.text(name),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.toggled != null,
        ),
      ),
    )
    .properties
    .toggled!;

void main() {
  testWidgets('the count starts at the ticked number and follows ticks', (
    tester,
  ) async {
    await _open(tester, presentIds: const ['a', 'b']);
    expect(find.text('Vilka äter?'), findsOneWidget);
    expect(find.text('Vem är hemma?'), findsNothing);
    expect(_count(tester), '2');

    await _tap(tester, find.text('Olle'));
    expect(_count(tester), '3');
    await _tap(tester, find.text('Ester'));
    expect(_count(tester), '2');
  });

  testWidgets('after plus, unticking a person lowers the count by one', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, find.byKey(_plus));
    expect(_count(tester), '4');

    await _tap(tester, find.text('Olle'));
    expect(_count(tester), '3');
    expect(find.text('varav 1 gäst'), findsOneWidget);
  });

  testWidgets('the last ticked person cannot be unticked', (tester) async {
    await _open(tester, presentIds: const ['a']);
    await _tap(tester, find.text('Malin'));
    expect(_ticked(tester, 'Malin'), isTrue);
    expect(_count(tester), '1');
  });

  testWidgets('plus past the ticked shows the guest and the guest note', (
    tester,
  ) async {
    await _open(tester, perMealAllergens: true);
    expect(find.text('varav 1 gäst'), findsNothing);

    await _tap(tester, find.byKey(_plus));
    expect(find.text('varav 1 gäst'), findsOneWidget);
    expect(find.text(_guestNote), findsOneWidget);
    expect(find.text(_allergyNote), findsNothing);
  });

  testWidgets('the allergy note shows only per meal and without guests', (
    tester,
  ) async {
    await _open(tester, perMealAllergens: true);
    expect(find.text(_allergyNote), findsOneWidget);
    expect(find.text(_guestNote), findsNothing);
  });

  testWidgets('no allergy note when the per-meal choice is off', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text(_allergyNote), findsNothing);
    expect(find.text(_guestNote), findsNothing);
  });

  testWidgets('minus stops at 1', (tester) async {
    await _open(tester, presentIds: const ['a']);
    await _tap(tester, find.byKey(_minus));
    expect(_count(tester), '1');
  });

  testWidgets('plus stops at 20', (tester) async {
    await _open(tester, count: 20);
    expect(_count(tester), '20');
    await _tap(tester, find.byKey(_plus));
    expect(_count(tester), '20');
  });

  testWidgets('fewer portions than people is named', (tester) async {
    await _open(tester);
    await _tap(tester, find.byKey(_minus));
    expect(_count(tester), '2');
    expect(find.text('färre portioner än personer'), findsOneWidget);
  });

  testWidgets('"Använd för hela dagen" returns wholeDay', (tester) async {
    final result = await _open(tester, presentIds: const ['a', 'b']);
    await _tap(tester, find.text('Använd för hela dagen'));
    expect(result.done, isTrue);
    expect(result.choice, isNotNull);
    expect(result.choice!.wholeDay, isTrue);
    expect(result.choice!.memberIds, ['a', 'b']);
    expect(result.choice!.awayIds, ['c']);
  });

  testWidgets('"Klar" without a change returns null', (tester) async {
    final result = await _open(tester, presentIds: const ['a', 'b']);
    await _tap(tester, find.text('Klar'));
    expect(result.done, isTrue);
    expect(result.choice, isNull);
  });

  testWidgets('dismissing by the barrier after a change returns the change', (
    tester,
  ) async {
    final result = await _open(tester);
    await _tap(tester, find.byKey(_plus));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(result.done, isTrue);
    expect(result.choice, isNotNull);
    expect(result.choice!.count, 4);
    expect(result.choice!.wholeDay, isFalse);
  });

  testWidgets('dismissing by the barrier without a change returns null', (
    tester,
  ) async {
    final result = await _open(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(result.done, isTrue);
    expect(result.choice, isNull);
  });

  testWidgets('the whole household ticked returns no member list', (
    tester,
  ) async {
    final result = await _open(tester, presentIds: const ['a', 'b']);
    await _tap(tester, find.text('Olle'));
    await _tap(tester, find.text('Klar'));

    expect(result.choice, isNotNull);
    expect(result.choice!.memberIds, isNull);
    expect(result.choice!.awayIds, isEmpty);
    expect(result.choice!.count, isNull);
  });

  testWidgets('a count equal to the ticks is returned as null', (tester) async {
    final result = await _open(tester);
    await _tap(tester, find.text('Olle'));
    await _tap(tester, find.text('Klar'));

    expect(result.choice, isNotNull);
    expect(result.choice!.memberIds, ['a', 'b']);
    expect(result.choice!.awayIds, ['c']);
    expect(result.choice!.count, isNull);
  });

  testWidgets('plus then minus back to the ticked number returns null', (
    tester,
  ) async {
    final result = await _open(tester);
    await _tap(tester, find.byKey(_plus));
    expect(_count(tester), '4');
    await _tap(tester, find.byKey(_minus));
    expect(_count(tester), '3');
    await _tap(tester, find.text('Klar'));

    expect(result.done, isTrue);
    expect(result.choice, isNull);
  });

  testWidgets('a stored count equal to the ticks is not carried forward', (
    tester,
  ) async {
    final result = await _open(tester, count: 3);
    expect(_count(tester), '3');
    await _tap(tester, find.text('Använd för hela dagen'));

    expect(result.choice, isNotNull);
    expect(result.choice!.count, isNull);
  });

  testWidgets('a count above the ticks is returned', (tester) async {
    final result = await _open(tester, presentIds: const ['a', 'b']);
    await _tap(tester, find.byKey(_plus));
    await _tap(tester, find.text('Klar'));

    expect(result.choice!.count, 3);
    expect(result.choice!.memberIds, ['a', 'b']);
  });
}
