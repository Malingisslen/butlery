import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/social/groups/shared/group_dialog_components.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  testWidgets('DialogFooter lays out its filled button under the app theme', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: DialogFooter(
          primaryActionText: 'Spara',
          secondaryActionText: 'Avbryt',
          onPrimaryAction: () {},
          onSecondaryAction: () {},
          isLoading: false,
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('DialogFooter stacks Avbryt under a full-width primary with no '
      'glyph', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: DialogFooter(
          primaryActionText: 'Spara',
          secondaryActionText: 'Avbryt',
          onPrimaryAction: () {},
          onSecondaryAction: () {},
          isLoading: false,
        ),
      ),
    );

    final primary = find.widgetWithText(FilledButton, 'Spara');
    final cancel = find.text('Avbryt');
    expect(
      tester.getTopLeft(cancel).dy,
      greaterThan(tester.getBottomLeft(primary).dy),
    );
    expect(
      tester.getSize(primary).width,
      greaterThan(
        tester.view.physicalSize.width / tester.view.devicePixelRatio - 64,
      ),
    );
    expect(
      find.descendant(of: primary, matching: find.byType(ButleryIcon)),
      findsNothing,
    );
  });
}
