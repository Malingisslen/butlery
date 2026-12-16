import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';

import '../../../infrastructure/helpers/base_widget_test.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  setUpAll(() async {
    await BaseWidgetTest.setupWidget();
  });

  testWidgets('the body sits 16 from the sides', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const ButlerySheetFrame(
          title: 'Rubrik',
          child: SizedBox(key: Key('body'), height: 40),
        ),
      ),
    );
    final screen = tester.getRect(find.byType(Scaffold).first);
    final body = tester.getRect(find.byKey(const Key('body')));
    expect(body.left - screen.left, AppDimensions.layoutMargin);
    expect(screen.right - body.right, AppDimensions.layoutMargin);
    expect(find.text('Rubrik'), findsOneWidget);
  });

  testWidgets('the body rises above the keyboard and ends 24 above it', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(viewInsets: const EdgeInsets.only(bottom: 300)),
            child: const Align(
              alignment: Alignment.bottomCenter,
              child: ButlerySheetFrame(
                title: 'Rubrik',
                child: SizedBox(key: Key('body'), height: 40),
              ),
            ),
          ),
        ),
      ),
    );
    final body = tester.getRect(find.byKey(const Key('body')));
    final screen = tester.getRect(find.byType(Scaffold).first);
    expect(
      screen.bottom - body.bottom,
      300 + AppDimensions.space24,
    );
  });
}
