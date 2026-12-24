import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/menu/calendar/eater_chip_row.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  const surface = Size(420, 900);

  testWidgets('the count and the roster use the full sheet width', (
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

    // The feedback button is hidden while a sheet is up
    // (feedback_fab_visibility_test), so nothing is kept free at the end.
    for (final part in [
      find.byType(ButlerySheetCard),
      find.byType(EaterChipRow),
    ]) {
      final box = tester.renderObject<RenderBox>(part);
      expect(
        box.constraints.maxWidth,
        surface.width - 2 * AppDimensions.layoutMargin,
      );
    }
  });

  // The right side of the two-pane has its own navigator, which the feedback
  // button does not watch, so it floats over a sheet opened there.
  testWidgets('beside a list the roster keeps clear of the feedback button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: DetailPaneHost(
          master: Builder(
            builder: (context) => TextButton(
              onPressed: () => openDetail(context, '/week'),
              child: const Text('week'),
            ),
          ),
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showEatersSheet(
                  context,
                  roster: const [
                    HouseholdRosterMember(
                      memberId: 'test-user-123',
                      type: HouseholdMemberType.user,
                      displayName: 'Malin',
                      isMinor: false,
                    ),
                  ],
                  subtitle: 'Lunch på måndag',
                  presentIds: const ['test-user-123'],
                  count: null,
                  perMealAllergens: false,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('week'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final list = tester.widget<ListView>(
      find.ancestor(
        of: find.byType(EaterChipRow),
        matching: find.byType(ListView),
      ),
    );
    expect(
      list.padding,
      const EdgeInsetsDirectional.only(
        end: AppDimensions.minTouchTarget + AppDimensions.space8,
      ),
    );
  });
}
