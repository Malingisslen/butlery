/// Golden for the dialog while AI reads a page again (FO-87), light and dark,
/// over the "Läs med AI" button that opens it.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/widgets/import/read_with_ai_button.dart';

import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockImportManager extends Mock implements ImportManager {}

void main() {
  refuseUpdateOffLinux();
  setUpAll(loadGoldenFonts);

  for (final mode in [Brightness.light, Brightness.dark]) {
    final modeName = mode == Brightness.dark ? 'dark' : 'light';
    testWidgets(
      'ruta_las_med_ai ($modeName)',
      (tester) async {
        setStateSurface(tester);
        // The plate line stands still, so the picture is always the same.
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final environment = await StateEnvironment.setUp(online: true);
        addTearDown(environment.tearDown);

        final page = Completer<ImportManagerResult>();
        final manager = _MockImportManager();
        when(
          () => manager.autoImport(any(), onProgress: any(named: 'onProgress')),
        ).thenAnswer((_) => page.future);
        final job = BackgroundImport(
          persists: false,
          createViewModel: () =>
              SmartImportViewModel(importManager: manager)
                ..grantAiConsentOverride = () async => true,
        );
        addTearDown(job.dispose);

        await tester.pumpWidget(
          stateApp(
            mode: mode,
            home: Scaffold(
              backgroundColor: themeFor(mode).colorScheme.surface,
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(AppDimensions.space16),
                  child: ReadWithAiButton(
                    job: job,
                    link: 'https://blogg.example/soppa',
                    onRead: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('import-read-with-ai')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ja, läs texten'));
        await tester.pumpAndSettle();
        expect(find.text('AI läser sidan …'), findsOneWidget);
        expect(tester.takeException(), isNull);

        if (linuxGoldensCompareHere) {
          await expectScreenGolden('goldens/ruta_las_med_ai_$modeName.png');
        }

        await tester.tap(find.text('Avbryt'));
        page.complete(ImportManagerResult.failure('x'));
        await tester.pumpAndSettle();
      },
      skip: !(linuxGoldensCompareHere || goldenSmokeRun),
    );
  }
}
