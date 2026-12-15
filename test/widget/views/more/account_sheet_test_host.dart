// The account sheets open over a page; the host is a page with one button
// that opens the sheet under test, so the sheet's route, its close and the
// snackbar the page shows afterwards all run as in the app.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

const accountSheetOpener = 'öppna arket';

/// Pumps the host and opens the sheet through [open].
Future<void> openAccountSheet(
  WidgetTester tester,
  Future<void> Function(BuildContext context) open,
) async {
  await tester.pumpWidget(
    createLocalizedTestApp(
      wrapInScaffold: false,
      child: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => open(context),
              child: const Text(accountSheetOpener),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text(accountSheetOpener));
  await tester.pumpAndSettle();
}

/// Phone width at 200 % text, from the platform so the sheet's route reads it
/// too (a MediaQuery around the host would not reach a pushed route).
void useLargeTextOnSmallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 800);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = 2.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}
