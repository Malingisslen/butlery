import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/widgets/social/shared_content_row.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  final sv = AppLocalizationsSv();
  const title = 'Kycklinggryta med citron och rostade rotsaker';

  Future<void> pump(WidgetTester tester, Widget row) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(createLocalizedTestApp(child: row));
    await tester.pumpAndSettle();
  }

  SharedContentRow row({bool saved = false, VoidCallback? onSave}) =>
      SharedContentRow(
        leading: const SizedBox.square(dimension: 52),
        title: title,
        subtitle: 'Från Erik · i lördags',
        saved: saved,
        onSave: onSave,
        controlBelow: true,
        onActions: () {},
        onOpen: () {},
      );

  testWidgets('"Spara" stands across the row, under the name', (tester) async {
    var taps = 0;
    await pump(tester, row(onSave: () => taps++));

    final button = find.ancestor(
      of: find.text(sv.sharedSaveAction),
      matching: find.byType(SizedBox),
    );
    expect(
      tester.getTopLeft(find.text(sv.sharedSaveAction)).dy,
      greaterThan(tester.getBottomLeft(find.text(title)).dy),
    );
    expect(tester.getSize(button.first).width, greaterThan(300));

    await tester.tap(find.text(sv.sharedSaveAction));
    expect(taps, 1);
  });

  testWidgets('a saved recipe says so under the name', (tester) async {
    await pump(tester, row(saved: true));

    expect(
      tester.getTopLeft(find.text(sv.sharedSavedState)).dy,
      greaterThan(tester.getBottomLeft(find.text(title)).dy),
    );
  });
}
