/// BUT-1204 widget gates for the import box's draft persistence —
/// the view-glue the BUT-904 AutoSaveManager migration left untested. The
/// manager + its codec are unit-proven; these prove the wiring: restore the
/// persisted draft into the field on mount, and persist on keystroke under the
/// byte-identical key. Same family as BUT-1207 (group dialog).
///
/// Asserts data/persistence behaviour (field text + prefs values), not visual
/// appearance, so it needs no human visual verification.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/smart_import_view.dart';

import '../../test_support/base_unit_test.dart';
import 'import_box_support.dart';

const _kTextKey = 'text_import_draft_v1';

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.lightTheme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: child,
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await setUpImportBox();
  });

  tearDown(tearDownImportBox);

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  group('Import box draft', () {
    testWidgets('restores the persisted text into the field on mount', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        _kTextKey: 'Pannkakor\n3 ägg, 3 dl mjölk',
      });

      await tester.pumpWidget(_wrap(const SmartImportView()));
      await tester.pumpAndSettle();

      expect(
        fieldText(tester),
        'Pannkakor\n3 ägg, 3 dl mjölk',
        reason: 'a persisted text_import_draft_v1 must repopulate the field',
      );
      // The restored text is importable, not just painted.
      expect(find.byKey(importButton), findsOneWidget);
    });

    testWidgets('persists the text under the byte-identical key on keystroke', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      await tester.pumpWidget(_wrap(const SmartImportView()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Smarriga bullar');
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(_kTextKey), 'Smarriga bullar');
    });

    testWidgets('clearing the field drops the draft, so it does not return', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({_kTextKey: 'Gamla bullar'});

      await tester.pumpWidget(_wrap(const SmartImportView()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Rensa'));
      await tester.pumpAndSettle();

      expect(fieldText(tester), isEmpty);
      expect(find.byKey(pasteButton), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(_kTextKey), isNull);
    });
  });
}
