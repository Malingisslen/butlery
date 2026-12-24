import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/assisted_import_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog_frame.dart';
import 'package:butlery/widgets/import/components/import_dialog_footer.dart';

import '../../../views/golden_linux/linux_golden_helper.dart';

void main() {
  setUpAll(loadGoldenFonts);

  for (final (width, scale) in [(360.0, 1.0), (320.0, 1.0), (320.0, 2.0)]) {
    testWidgets('the save row fits at $width wide, text scale $scale', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: ButleryDialogFrame(
            maxWidth: width * 0.95,
            child: ImportDialogFooter(
              canGoBack: true,
              canProceed: true,
              currentStep: AssistedImportStep.reviewEdit,
              onBack: () {},
              onCancel: () {},
              onNext: () {},
              onSave: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Spara recept'), findsOneWidget);
    });
  }
}
