import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/semantics_announcement.dart';

const _roster = [
  HouseholdRosterMember(
    memberId: 'test-user-123',
    type: HouseholdMemberType.user,
    displayName: 'Maria Andersson',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'diner-1',
    type: HouseholdMemberType.profile,
    displayName: 'Mikael Ahl',
    isMinor: false,
  ),
  HouseholdRosterMember(
    memberId: 'diner-2',
    type: HouseholdMemberType.profile,
    displayName: 'Ester Berg',
    isMinor: true,
  ),
];

Future<void> _openSheet(WidgetTester tester) async {
  await tester.pumpWidget(
    createLocalizedTestApp(
      child: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showEatersSheet(
              context,
              roster: _roster,
              subtitle: 'Lunch på måndag',
              presentIds: const ['test-user-123', 'diner-1', 'diner-2'],
              count: null,
              perMealAllergens: false,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  // BUT-2275 finding 3: avatars are worked out over the whole roster.
  testWidgets('members with the same initials get distinct avatars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _openSheet(tester);

    expect(find.text('Ma'), findsOneWidget);
    expect(find.text('Mi'), findsOneWidget);
    expect(find.text('EB'), findsOneWidget);
    expect(find.text('MA'), findsNothing);
  });

  testWidgets('a diner row says what the toggle does and carries its state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await _openSheet(tester);

    final row = find.bySemanticsLabel(RegExp('^Markera som äter')).first;
    expect(announcedLines(tester, row), contains('Markera som äter'));
    expect(
      announcedLines(tester, row).where((l) => l == 'Markera som äter'),
      hasLength(1),
    );
    expectActivatable(tester, row);
    expect(
      tester.getSemantics(row).getSemanticsData().flagsCollection.isToggled,
      isNot(ui.Tristate.none),
    );
    handle.dispose();
  });
}
