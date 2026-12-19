/// BUT-2561 del 5c-ii: goldens for the "Mitt hem" row and its sheet, light and
/// dark. The sheet is drawn from the shared-to-not-shared choice, so the copy
/// sentence is in the picture.
///
/// The PNGs are rendered on the pinned platform by the "Goldens (Windows)
/// update" workflow (`goldens-windows-update.yml`, which runs `flutter test
/// --update-goldens test/widget/golden ...`), fetched with `gh run download`
/// and checked by eye before they are committed. Until they are, this file
/// fails on that platform and is skipped elsewhere.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/family/home_household_viewmodel.dart';
import 'package:butlery/views/family/home_household_section.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/home_household_fixtures.dart';
import 'golden_helper.dart';

void _golden(
  String name, {
  required bool dark,
  required bool sheet,
  required String file,
}) {
  testWidgets(name, (tester) async {
    final previousSize = tester.view.physicalSize;
    final previousRatio = tester.view.devicePixelRatio;
    tester.view.physicalSize = Size(375, sheet ? 520 : 140);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.physicalSize = previousSize;
      tester.view.devicePixelRatio = previousRatio;
    });

    final rig = HomeTestRig(
      households: [
        homeTestHousehold('a', 'Hemma hos oss', sharedWeek: true),
        homeTestHousehold('b', 'Pappas hus'),
      ],
    );
    final vm = rig.viewModel();
    addTearDown(vm.dispose);
    await vm.load();
    if (sheet) vm.select('b');

    final theme = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Theme(
          data: theme,
          child: ChangeNotifierProvider<HomeHouseholdViewModel>.value(
            value: vm,
            child: Scaffold(
              body: RepaintBoundary(
                key: const ValueKey('golden-target'),
                child: Material(
                  color: theme.colorScheme.surface,
                  child: sheet
                      ? const HomeHouseholdSheet()
                      : const HomeHouseholdSection(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final previousOnError = installGoldenImageErrorFilter();
    addTearDown(() => FlutterError.onError = previousOnError);

    await expectLater(
      find.byKey(const ValueKey('golden-target')),
      matchesGoldenFile(file),
    );
  }, skip: !goldensCompareHere);
}

void main() {
  group('Mitt hem goldens', () {
    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    _golden(
      'row, light',
      dark: false,
      sheet: false,
      file: 'goldens/home_household_row_light.png',
    );
    _golden(
      'row, dark',
      dark: true,
      sheet: false,
      file: 'goldens/home_household_row_dark.png',
    );
    _golden(
      'sheet, light',
      dark: false,
      sheet: true,
      file: 'goldens/home_household_sheet_light.png',
    );
    _golden(
      'sheet, dark',
      dark: true,
      sheet: true,
      file: 'goldens/home_household_sheet_dark.png',
    );
  });
}
