/// BUT-2484: the way from the import box to "Sök recept på nätet" and back.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/recipe_web_search_viewmodel.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/views/recipe_web_search_view.dart';
import 'package:butlery/views/smart_import_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/linked_recipe_answer.dart';
import '../../test_support/base_unit_test.dart';
import 'import_box_support.dart';

class _MockFlags extends Mock implements FeatureFlagService {}

const _row = 'Sök recept på nätet';
const _link = 'https://matbloggen.se/lax';
const _other = 'https://www.ica.se/recept/pannkakor-1/';
const FoundRecipePage _page = (
  url: _link,
  html: '<html>lax</html>',
  recipe: (title: 'Lax', ingredients: 5),
);

void main() {
  late MockBoxImportManager manager;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  tearDown(tearDownImportBox);

  Future<void> setUpBox({bool flag = true}) async {
    manager = await setUpImportBox(ownerId: 'uid-1');
    final flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(
      () => flags.isEnabled(FeatureFlags.enableRecipeWebSearch),
    ).thenReturn(flag);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    when(
      () => manager.autoImport(
        any(),
        onProgress: any(named: 'onProgress'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) async => ImportManagerResult.failure('nej'));
  }

  List<Object?> imports() => verify(
    () => manager.autoImport(
      captureAny(),
      onProgress: any(named: 'onProgress'),
      options: captureAny(named: 'options'),
    ),
  ).captured;

  void verifyNothingImported() => verifyNever(
    () => manager.autoImport(
      any(),
      onProgress: any(named: 'onProgress'),
      options: any(named: 'options'),
    ),
  );

  Future<void> openSearch(WidgetTester tester) async {
    await tester.tap(find.text(_row));
    await tester.pumpAndSettle();
    expect(find.byType(RecipeWebSearchView), findsOneWidget);
  }

  /// Leaves the search the way "Hämta" does, or without a page.
  Future<void> leaveSearch(
    WidgetTester tester, [
    FoundRecipePage? page,
  ]) async {
    Navigator.of(tester.element(find.byType(RecipeWebSearchView))).pop(page);
    await tester.pumpAndSettle();
  }

  testWidgets('the row is offered on Android with the flag on', (tester) async {
    await setUpBox();
    await pumpImportBox(tester, const SmartImportView());

    expect(find.text(_row), findsOneWidget);
  });

  testWidgets('no row with the flag off', (tester) async {
    await setUpBox(flag: false);
    await pumpImportBox(tester, const SmartImportView());

    expect(find.text(_row), findsNothing);
    expect(find.text('Från fil'), findsOneWidget);
  });

  testWidgets('no row where a page cannot be shown in the app', (tester) async {
    await setUpBox();
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await pumpImportBox(tester, const SmartImportView());

      expect(find.text(_row), findsNothing);
      expect(find.text('Från fil'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a chosen page fills the field with its link and is imported '
      'from its markup', (tester) async {
    await setUpBox();
    await pumpImportBox(tester, const SmartImportView());
    await openSearch(tester);

    await leaveSearch(tester, _page);

    expect(imports(), [
      _link,
      {'pageHtml': '<html>lax</html>', 'skipLlm': true},
    ]);
    expect(fieldText(tester), _link);
  });

  testWidgets('coming back without a page changes nothing', (tester) async {
    await setUpBox();
    final job = BackgroundImport(
      persists: false,
      createViewModel: () => SmartImportViewModel(importManager: manager),
    );
    addTearDown(job.dispose);
    TestServiceLocator.registerMock<BackgroundImport>(job);
    await pumpImportBox(tester, const SmartImportView());
    await openSearch(tester);

    await leaveSearch(tester);

    expect(job.fieldInUse, isFalse, reason: 'waiting links may go on');
    verifyNothingImported();
    expect(fieldText(tester), isEmpty);
    expect(await WaitingLinksStore().load(), isEmpty);
    expect(find.text(_row), findsOneWidget);
  });

  testWidgets('when an import began meanwhile the chosen link goes to Väntar', (
    tester,
  ) async {
    await setUpBox();
    final job = BackgroundImport(
      persists: false,
      createViewModel: () => SmartImportViewModel(importManager: manager),
    );
    addTearDown(job.dispose);
    TestServiceLocator.registerMock<BackgroundImport>(job);
    final held = Completer<ImportManagerResult>();
    when(
      () => manager.autoImport(
        _other,
        onProgress: any(named: 'onProgress'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) => held.future);
    await pumpImportBox(tester, const SmartImportView());
    await openSearch(tester);
    expect(job.fieldInUse, isTrue, reason: 'a waiting link must not start');
    job.viewModel.updateInput(_other);
    unawaited(job.start());
    await tester.pump();

    Navigator.of(tester.element(find.byType(RecipeWebSearchView))).pop(_page);
    // The running import keeps animating, so the box never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(imports(), [_other, null]);
    expect(
      [for (final link in await WaitingLinksStore().load()) link.url],
      [_link],
    );
    held.complete(ImportManagerResult.failure('nej'));
    await tester.pumpAndSettle();
  });
  // BUT-681: the link is neither queued nor left on the device.
  testWidgets('a recipe link given while an import runs opens its recipe', (
    tester,
  ) async {
    await setUpBox();
    final job = BackgroundImport(
      persists: false,
      createViewModel: () => SmartImportViewModel(importManager: manager),
    );
    addTearDown(job.dispose);
    TestServiceLocator.registerMock<BackgroundImport>(job);
    final held = Completer<ImportManagerResult>();
    when(
      () => manager.autoImport(
        _other,
        onProgress: any(named: 'onProgress'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) => held.future);
    job.viewModel.updateInput(_other);
    unawaited(job.start());
    final pushed = <RouteSettings>[];

    await pumpImportBox(
      tester,
      const SmartImportView(
        initialText: 'https://butlery.se/r/$linkedRecipeCode',
      ),
      pushed: pushed,
      settle: false,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(pushed.single.name, Routes.linkedRecipe);
    expect(pushed.single.arguments, linkedRecipeCode);
    expect(await WaitingLinksStore().load(), isEmpty);
    held.complete(ImportManagerResult.failure('nej'));
    await tester.pumpAndSettle();
  });
}
