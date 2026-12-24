/// BUT-2609: on a phone the answer to "Läs av 1 sida" and the way on were
/// drawn below the screen, so it looked as if nothing had happened.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/ocr_extraction_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/views/photo_import_view.dart';
import 'package:butlery/views/photo_import/photo_import_bottom_bar.dart';

import '../../../fixtures/ocr_test_data.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/offline_banner_support.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

/// A grainy page, so it weighs what a camera picture does. Under 500 px the
/// quality gate refuses it.
Uint8List _photo(int width, int height) {
  final random = Random(7);
  final picture = img.Image(width: width, height: height);
  for (final pixel in picture) {
    final grey = 120 + random.nextInt(130);
    pixel.setRgb(grey, grey, grey);
  }
  return img.encodePng(picture);
}

final _longRecipe =
    'Köttbullar\n\nIngredienser\n'
    '${[for (var i = 1; i <= 14; i++) '$i dl vetemjöl'].join('\n')}'
    '\n\nInstruktioner\n'
    '${[for (var i = 1; i <= 12; i++) '$i. Blanda alla ingredienser i en skål och låt smeten vila i $i minuter.'].join('\n')}';

class _MockViewModel extends Mock implements PhotoImportViewModel {}

void main() {
  late AppLocalizations sv;
  late PhotoImportViewModel viewModel;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
    sv = await AppLocalizations.delegate.load(const Locale('sv'));
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    ensureOfflineService();
  });

  tearDown(() async {
    OCRExtractionService.resetForTesting();
    await TestServiceLocator.reset();
    production.ServiceLocator.reset();
  });

  tearDownAll(() async => BaseUnitTest.teardownUnit());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// A picked photo on a 411x914 phone, not yet read. [ocr] is what the phone
  /// reads; null means it reads nothing.
  Future<void> openWithPhoto(
    WidgetTester tester,
    String? ocr, {
    Uint8List? photo,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    tester.view.padding = const FakeViewPadding(top: 63, bottom: 63);
    addTearDown(tester.view.reset);
    OCRExtractionService.createForTesting(
      testDeviceRecognizer: FakeDeviceTextRecognizer(text: ocr),
      testOnDeviceEnabled: () => true,
      registerAsInstance: true,
    );
    viewModel = PhotoImportViewModel(
      importManager: ImportManager.withStrategies(
        MockPersonalRecipeOperations(),
        [TextImportStrategy()],
      ),
    )..hasAiConsentOverride = (() async => true);
    TestServiceLocator.registerMock<PhotoImportViewModel>(viewModel);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const PhotoImportView(),
      ),
    );
    await settle(tester);
    viewModel.stagePageForTesting(photo ?? _photo(1080, 1440));
    await settle(tester);
  }

  Future<void> read(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('photo-import-read-pages')));
    await settle(tester);
  }

  /// Fails unless the text is drawn where the user can see it, without
  /// scrolling by the test.
  void expectOnScreen(WidgetTester tester, String text) {
    expect(find.text(text).hitTestable(), findsOneWidget, reason: text);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('one recipe: the way on and the text are on screen', (
    tester,
  ) async {
    await openWithPhoto(tester, OCRExpectedResults.swedishRecipeText);
    await read(tester);

    expectOnScreen(tester, sv.importProceedToEdit);
    expectOnScreen(tester, sv.importInterpretedText);
    await close(tester);
  });

  testWidgets('a long recipe keeps the way on on screen', (tester) async {
    await openWithPhoto(tester, _longRecipe);
    await read(tester);

    expectOnScreen(tester, sv.importProceedToEdit);
    expectOnScreen(tester, sv.importInterpretedText);
    await close(tester);
  });

  testWidgets('a refused photo shows why, and what to do', (tester) async {
    await openWithPhoto(tester, null, photo: _photo(400, 450));
    await read(tester);

    expect(viewModel.hasError, isTrue);
    expect(viewModel.aiOffer, isNull);
    expectOnScreen(tester, viewModel.error!);
    await close(tester);
  });

  testWidgets('the AI offer is on screen with its answer button', (
    tester,
  ) async {
    await openWithPhoto(tester, null);
    await read(tester);

    expect(viewModel.aiOffer, isNotNull);
    expectOnScreen(tester, sv.photoAiOfferAccept);
    await close(tester);
  });

  // A retry that ends in the AI offer keeps the earlier text while its pages
  // wait to be read again, so the bar can hold both.
  testWidgets('with a result and an unread page both are reachable', (
    tester,
  ) async {
    final both = _MockViewModel();
    when(() => both.unreadPageCount).thenReturn(1);
    when(() => both.hasError).thenReturn(false);
    when(() => both.hasOcrResult).thenReturn(true);
    when(() => both.hasMultipleRecipes).thenReturn(false);
    when(() => both.isProcessing).thenReturn(false);
    when(() => both.canReadPages).thenReturn(true);
    when(both.readPages).thenAnswer((_) async {});
    var proceeded = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: Scaffold(
          bottomNavigationBar: PhotoImportBottomBar(
            viewModel: both,
            part: null,
            gap: null,
            onProceed: () => proceeded++,
            onPickRecipes: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.text(sv.importReadPages(1)));
    await tester.tap(find.text(sv.importProceedToEdit));

    verify(both.readPages).called(1);
    expect(proceeded, 1);
  });
}
