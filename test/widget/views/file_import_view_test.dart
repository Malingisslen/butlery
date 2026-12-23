/// Intent: the upload card lists the required and optional columns without
/// overflowing a 360 px phone, and a file import asks about a recipe the user
/// already has before it saves (BUT-2663).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:mocktail/mocktail.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import 'package:butlery/views/file_import_view.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart';

class _MockProfileReader extends Mock implements OwnProfileReader {}

void main() {
  late MockImportManager importManager;
  late MockUnifiedRecipeService recipeService;
  final sv = AppLocalizationsSv();

  setUp(() async {
    await GetIt.instance.reset();
    production.ServiceLocator.reset();
    importManager = MockImportManager();
    recipeService = MockUnifiedRecipeService();
    GetIt.instance.registerSingleton<ImportManager>(importManager);
    GetIt.instance.registerSingleton<UnifiedRecipeService>(recipeService);
    final profile = _MockProfileReader();
    when(
      () => profile.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    GetIt.instance.registerSingleton<OwnProfileReader>(profile);
    production.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    await GetIt.instance.reset();
    production.ServiceLocator.reset();
  });

  testWidgets('the column list fits a 360 px phone with no overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const FileImportView(),
        wrapInScaffold: false,
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('the columns are named in the app language, not with raw '
      'header aliases', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const FileImportView(),
        wrapInScaffold: false,
      ),
    );
    await tester.pump();

    expect(find.textContaining('Titel'), findsOneWidget);
    expect(find.textContaining('title/namn'), findsNothing);
    expect(find.text(sv.importFileColumnsEitherLanguage), findsOneWidget);
  });

  group('closing after a clean import', () {
    Future<void> importOneRecipe(WidgetTester tester) async {
      registerFallbackValue(RecipeFactory.build());
      when(() => importManager.importFile()).thenAnswer(
        (_) async => FileImportResult([RecipeFactory.build(id: 'f1')]),
      );
      when(
        () => recipeService.createRecipeFrom(any()),
      ).thenAnswer((_) async => 'f1');

      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  ctx,
                  MaterialPageRoute(builder: (_) => const FileImportView()),
                ),
                child: const Text('open-import'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open-import'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sv.importSelectFileAndImport));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sv.importConfirmButton(1)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('pops the page after the delay when it is still current', (
      tester,
    ) async {
      await importOneRecipe(tester);
      expect(find.byType(FileImportView), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.byType(FileImportView), findsNothing);
    });

    testWidgets('does not pop a page the user opened during the delay', (
      tester,
    ) async {
      await importOneRecipe(tester);

      Navigator.of(tester.element(find.byType(FileImportView))).push<void>(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('annan'))),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(find.text('annan'), findsOneWidget);
      expect(find.byType(FileImportView, skipOffstage: false), findsOneWidget);
    });
  });

  group('a recipe the user already has', () {
    Recipe recipe(String id, String title, List<String> ingredients) =>
        RecipeFactory.build(id: id, title: title, ingredients: ingredients);

    // Same title, other rows: similar, but not the word-for-word copy the
    // view model drops before the preview.
    final stored = recipe('stored', 'Pannkakor', ['gammal rad']);
    final similar = recipe('f1', 'Pannkakor', ['ägg', 'mjölk']);

    Future<void> importFile(WidgetTester tester, List<Recipe> file) async {
      registerFallbackValue(stored);
      recipeService.setRecipeState(recipes: [stored], isInitialized: true);
      when(
        () => importManager.importFile(),
      ).thenAnswer((_) async => FileImportResult(file));
      when(
        () => recipeService.createRecipeFrom(any()),
      ).thenAnswer((_) async => 'new');
      when(
        () => recipeService.updateRecipe(any()),
      ).thenAnswer((_) async => true);
      when(
        () => recipeService.deleteSourceText(any()),
      ).thenAnswer((_) async => true);

      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  ctx,
                  MaterialPageRoute(builder: (_) => const FileImportView()),
                ),
                child: const Text('open-import'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open-import'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sv.importSelectFileAndImport));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sv.importConfirmButton(file.length)));
      await tester.pumpAndSettle();
    }

    Future<void> settlePastPopDelay(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    }

    Future<void> answer(WidgetTester tester, String button) async {
      await tester.tap(find.text(button));
      await settlePastPopDelay(tester);
    }

    Future<void> dismiss(WidgetTester tester) async {
      await tester.tapAt(const Offset(20, 20));
      await settlePastPopDelay(tester);
    }

    List<Recipe> saved() => verify(
      () => recipeService.createRecipeFrom(captureAny()),
    ).captured.cast<Recipe>();

    testWidgets('is asked about before anything is saved, without a read', (
      tester,
    ) async {
      await importFile(tester, [similar]);

      expect(find.text(sv.duplicateMergeSaveAsNew), findsOneWidget);
      verifyNever(() => recipeService.createRecipeFrom(any()));
      verifyNever(() => recipeService.findByTitle(any()));
      verifyNever(() => recipeService.findBySourceUrl(any()));
    });

    testWidgets('"Behåll befintligt" saves nothing and stays', (tester) async {
      await importFile(tester, [similar]);
      await answer(tester, sv.duplicateMergeKeepExisting);
      expect(find.text(sv.importSelectingFile), findsNothing);

      verifyNever(() => recipeService.createRecipeFrom(any()));
      verifyNever(() => recipeService.updateRecipe(any()));
      expect(find.byType(FileImportView), findsOneWidget);
    });

    testWidgets('"Spara som nytt" saves it and closes', (tester) async {
      await importFile(tester, [similar]);
      await answer(tester, sv.duplicateMergeSaveAsNew);

      expect(saved().single.ingredients, ['ägg', 'mjölk']);
      verifyNever(() => recipeService.updateRecipe(any()));
      expect(find.byType(FileImportView), findsNothing);
    });

    for (final (name, button) in [
      ('"Ersätt med nytt"', sv.duplicateMergeReplaceWithNew),
      ('"Slå ihop"', sv.duplicateMergeBestFields),
    ]) {
      testWidgets('$name updates the stored recipe and closes', (tester) async {
        await importFile(tester, [similar]);
        await answer(tester, button);

        final updated = verify(
          () => recipeService.updateRecipe(captureAny()),
        ).captured.cast<Recipe>().single;
        expect(updated.id, 'stored');
        expect(updated.ingredients, ['ägg', 'mjölk']);
        verifyNever(() => recipeService.createRecipeFrom(any()));
        expect(find.byType(FileImportView), findsNothing);
      });
    }

    testWidgets('every question dismissed saves nothing and stays', (
      tester,
    ) async {
      await importFile(tester, [
        similar,
        recipe('f2', 'Pannkakor', ['grädde']),
      ]);
      await dismiss(tester);
      await dismiss(tester);

      verifyNever(() => recipeService.createRecipeFrom(any()));
      verifyNever(() => recipeService.updateRecipe(any()));
      expect(find.byType(FileImportView), findsOneWidget);
    });
  });
}
