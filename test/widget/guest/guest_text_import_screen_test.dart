// BUT-920: the import box reaches the AI structuring, so a guest's import there
// is counted like any other. When the photo
// import hands its OCR text over, the photo's import carries on rather than a
// second one starting.

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/guest/guest_import_session.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/views/smart_import_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';

final _sv = AppLocalizationsSv();

class _MockTextImportViewModel extends Mock implements TextImportViewModel {}

class _MockImportManager extends Mock implements ImportManager {}

void main() {
  late GuestImportSession session;
  late _MockTextImportViewModel vm;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    SharedPreferences.setMockInitialValues(<String, Object>{});

    vm = _MockTextImportViewModel();
    when(() => vm.error).thenReturn(null);
    when(() => vm.hasError).thenReturn(false);
    when(() => vm.inputText).thenReturn('Pannkakor\n3 ägg\nVispa ihop.');
    when(() => vm.isParsing).thenReturn(false);
    when(() => vm.parseText()).thenAnswer((_) async => false);
    TestServiceLocator.registerMock<TextImportViewModel>(vm);
    TestServiceLocator.registerMock<ImportManager>(_MockImportManager());

    session = GuestImportSession(uid: () => 'uid-1');
    TestServiceLocator.registerMock<GuestImportSession>(session);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  /// Builds the screen from route arguments, as the router does for the
  /// share handler and the photo import.
  Future<void> open(WidgetTester tester, Object? arguments) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: SmartImportView.fromRouteArguments(arguments),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shared text starts a new import', (tester) async {
    final before = session.currentId;

    await open(tester, 'https://exempel.se/recept/kladdkaka');

    expect(session.currentId, isNot(before));
  });

  testWidgets('the photo import handing over its text keeps its import', (
    tester,
  ) async {
    final photoImport = session.begin();

    await open(
      tester,
      const SmartImportRouteArgs(
        '2 dl mjölk',
        ocrConfidence: 0.9,
        continuesImport: true,
      ),
    );

    expect(session.currentId, photoImport);
  });

  testWidgets('only the photo import\'s text is marked as read from a photo', (
    tester,
  ) async {
    await open(
      tester,
      const SmartImportRouteArgs(
        'Pannkakor\n3 ägg\nVispa ihop.',
        continuesImport: true,
      ),
    );
    verify(() => vm.textIsFromPhoto = true).called(1);

    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      const SmartImportRouteArgs('Pannkakor\n3 ägg\nVispa ihop.'),
    );
    verify(() => vm.textIsFromPhoto = false).called(1);
  });

  testWidgets('the server limit opens the account sheet on it', (
    tester,
  ) async {
    await open(tester, null);

    await session.recordLimitReached();
    await tester.pumpAndSettle();

    expect(find.text(_sv.guestSheetImportLimitTitle), findsOneWidget);
  });
}
