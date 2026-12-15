import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/menu/calendar/eater_chip_row.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

// Mirrors FeedbackFAB's right offset; the FAB is positioned from the right.
const double _feedbackFabRightOffset = 16;

void main() {
  const surface = Size(420, 900);

  testWidgets('roster chips stay left of the feedback button', (
    tester,
  ) async {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showEatersSheet(
                context,
                roster: const [
                  HouseholdRosterMember(
                    memberId: 'test-user-123',
                    type: HouseholdMemberType.user,
                    displayName: 'Malin',
                    isMinor: false,
                  ),
                  HouseholdRosterMember(
                    memberId: 'diner-1',
                    type: HouseholdMemberType.profile,
                    displayName: 'Ester',
                    isMinor: true,
                  ),
                ],
                subtitle: 'Lunch på måndag',
                presentIds: const ['test-user-123', 'diner-1'],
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

    expect(
      find.text('Malin'),
      findsOneWidget,
      reason: 'the sheet must list the roster or the test proves nothing',
    );
    expect(find.text('Ester'), findsOneWidget);

    final feedbackButtonLeft =
        surface.width - _feedbackFabRightOffset - AppDimensions.minTouchTarget;
    // The width the sheet hands the row, not where its chips end: a Wrap is
    // only as wide as its widest run, so two short chips end far left of the
    // button whatever the inset.
    final row = find.byType(EaterChipRow);
    final box = tester.renderObject<RenderBox>(row);
    expect(
      tester.getRect(row).left + box.constraints.maxWidth,
      lessThanOrEqualTo(feedbackButtonLeft),
      reason: 'a person chip under the feedback button cannot be tapped',
    );
  });
}
