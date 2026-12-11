/// A link pasted into Smart import that imports cleanly opens in the recipe
/// editor for review.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/router/manual_entry_route.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/smart_import_view.dart';

import '../infrastructure/di/test_service_locator.dart';

class _MockImportManager extends Mock implements ImportManager {}

class _MockUserService extends Mock implements UserService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const link = 'https://www.ica.se/recept/pannkakor-1/';
  late _MockImportManager importManager;
  late List<RouteSettings> pushed;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': ''};
          }
          return null;
        });

    await TestServiceLocator.initialize();
    prod_locator.ServiceLocator.initialize(DIContainer());
    importManager = _MockImportManager();
    TestServiceLocator.registerMock<ImportManager>(importManager);
    final userService = _MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    TestServiceLocator.registerMock<UserService>(userService);
    pushed = [];
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await TestServiceLocator.reset();
    prod_locator.ServiceLocator.reset();
  });

  testWidgets('paste URL → fetch+parse → the recipe opens in the editor', (
    tester,
  ) async {
    final recipe = Recipe(
      core: RecipeCore(
        id: '',
        title: 'Pannkakor',
        description: '',
        ingredients: const ['3 dl vetemjöl', '6 dl mjölk', '3 ägg'],
        instructions: const ['Vispa ihop.', 'Stek.'],
        mealType: 'Middag',
        sourceUrl: link,
      ),
      type: RecipeType.personal,
    );
    when(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) async => ImportManagerResult.success(recipe));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const SmartImportView(initialUrl: link),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('editor')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
    await tester.pumpAndSettle();

    verify(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).called(1);
    final editor = pushed.single;
    expect(editor.name, Routes.manualEntry);
    final args = editor.arguments! as Map<String, Object?>;
    expect(args['initialRecipe'], same(recipe));
    expect(
      args[ManualEntryRoute.importedWithoutIngredientsKey],
      isFalse,
    );
    expect(find.text('editor'), findsOneWidget);
  });

  // BUT-2285: an import that found no ingredient lines tells the form so, and
  // the form explains the empty list instead of only greying out save.
  testWidgets('an import with only blank ingredient lines flags the editor', (
    tester,
  ) async {
    final recipe = Recipe(
      core: RecipeCore(
        id: '',
        title: 'Pannkakor',
        description: '',
        ingredients: const ['  '],
        instructions: const ['Vispa ihop.'],
        mealType: 'Middag',
        sourceUrl: link,
      ),
      type: RecipeType.personal,
    );
    when(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) async => ImportManagerResult.success(recipe));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const SmartImportView(initialUrl: link),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('editor')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
    await tester.pumpAndSettle();

    final editor = pushed.single;
    expect(editor.name, Routes.manualEntry);
    final args = editor.arguments! as Map<String, Object?>;
    expect(args[ManualEntryRoute.importedWithoutIngredientsKey], isTrue);
  });

  testWidgets('a video without text offers photo import and goes there', (
    tester,
  ) async {
    when(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).thenAnswer(
      (_) async => ImportManagerResult.assistance(
        extractedText: '',
        sourceUrl: link,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const SmartImportView(initialUrl: link),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('photo import')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
    await tester.pumpAndSettle();

    expect(find.text('Videon saknar text'), findsOneWidget);

    await tester.tap(find.text('Fotoimport'));
    await tester.pumpAndSettle();

    expect(pushed.single.name, Routes.photoImport);
    expect(find.text('photo import'), findsOneWidget);
  });

  testWidgets('Avbryt while the link is read goes back to the link', (
    tester,
  ) async {
    final hang = Completer<ImportManagerResult>();
    when(
      () =>
          importManager.autoImport(link, onProgress: any(named: 'onProgress')),
    ).thenAnswer((_) => hang.future);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: const SmartImportView(initialUrl: link),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('editor')),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('test-smart-import-url')));
    await tester.pump();

    final cancel = find.byKey(const ValueKey('import-progress-cancel'));
    expect(cancel, findsOneWidget);

    await tester.tap(cancel);
    await tester.pump();
    expect(cancel, findsNothing);
    expect(find.text(link), findsOneWidget);

    hang.complete(
      ImportManagerResult.success(
        Recipe(
          core: RecipeCore(
            id: '',
            title: 'Pannkakor',
            description: '',
            ingredients: const ['3 ägg'],
            instructions: const ['Stek.'],
            mealType: 'Middag',
            sourceUrl: link,
          ),
          type: RecipeType.personal,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(pushed, isEmpty);
    expect(find.text('editor'), findsNothing);
  });
}
