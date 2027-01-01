// BUT-2158: a recipe with lines the reader could not read never rides the
// batch save past the review; its row opens it in the editor instead
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/import/struck_rows.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/import/batch_import_preview.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/mocks/production_mocks.dart';

void main() {
  final clean = RecipeBuilder()
      .withId('clean')
      .withTitle('Pannkakor')
      .withIngredients(['3 dl vetemjöl', '2 ägg'])
      .build();
  final unread = RecipeBuilder()
      .withId('unread')
      .withTitle('Potatisbullar')
      .withIngredients(['} dl potatismjöl', '2z dl vetemjöl', '1 ägg'])
      .build();
  final sv = AppLocalizationsSv();
  late MockUnifiedRecipeService service;

  setUp(() async {
    await GetIt.instance.reset();
    app_provider.ServiceLocator.reset();
    service = MockUnifiedRecipeService();
    service.setRecipeState(recipes: const [], isInitialized: true);
    when(() => service.findByTitle(any())).thenAnswer((_) async => []);
    when(() => service.findBySourceUrl(any())).thenAnswer((_) async => []);
    GetIt.instance.registerSingleton<UnifiedRecipeService>(service);
    app_provider.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    await GetIt.instance.reset();
    app_provider.ServiceLocator.reset();
  });

  Future<List<Object?>> pumpPreview(
    WidgetTester tester, {
    required List<Recipe> recipes,
    required List<Object?> popped,
    required List<Object?> editorArgs,
    List<ParsedRecipe?>? editorSnapshots,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        onGenerateRoute: (settings) {
          if (settings.name == Routes.manualEntry) {
            editorArgs.add(settings.arguments);
            // The editor's view model takes the snapshot out of the cache
            // when it opens, exactly once per open.
            final recipe =
                (settings.arguments! as Map)['initialRecipe'] as Recipe;
            editorSnapshots?.add(
              app_provider.ServiceLocator.tryGet<ParsedRecipeCache>()?.retrieve(
                recipe.id,
              ),
            );
            return MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('editor')),
            );
          }
          return null;
        },
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                popped.add(
                  await Navigator.of(context).push<List<Recipe>>(
                    MaterialPageRoute(
                      builder: (_) => BatchImportPreview(recipes: recipes),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return popped;
  }

  testWidgets('the unread recipe says how many lines and is not in the batch', (
    tester,
  ) async {
    final popped = <Object?>[];
    await pumpPreview(
      tester,
      recipes: [clean, unread],
      popped: popped,
      editorArgs: [],
    );

    expect(
      find.text('2 rader kunde inte läsas. Tryck för att granska receptet.'),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate((w) => w is ButleryItemRow && w.checked != null),
      findsOneWidget,
    );

    await tester.tap(find.byWidgetPredicate((w) => w is ElevatedButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.importPreviewLeftConfirm));
    await tester.pumpAndSettle();
    expect(popped.single, [clean]);
  });

  testWidgets('a tap opens the unread recipe in the editor as an import', (
    tester,
  ) async {
    final editorArgs = <Object?>[];
    await pumpPreview(
      tester,
      recipes: [clean, unread],
      popped: [],
      editorArgs: editorArgs,
    );

    await tester.tap(find.byKey(const ValueKey('batch-import-unread-1')));
    await tester.pumpAndSettle();

    expect(find.text('editor'), findsOneWidget);
    expect(editorArgs.single, {'initialRecipe': unread, 'isTemplate': true});

    Navigator.of(tester.element(find.text('editor'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Öppnat för granskning'), findsOneWidget);
  });

  testWidgets('select all never takes the unread recipe into the batch', (
    tester,
  ) async {
    final popped = <Object?>[];
    await pumpPreview(
      tester,
      recipes: [clean, unread],
      popped: popped,
      editorArgs: [],
    );

    expect(find.text('Avmarkera alla'), findsOneWidget);
    await tester.tap(find.text('Avmarkera alla'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Markera alla'));
    await tester.pumpAndSettle();

    await tester.tap(find.byWidgetPredicate((w) => w is ElevatedButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.importPreviewLeftConfirm));
    await tester.pumpAndSettle();
    expect(popped.single, [clean]);
  });

  testWidgets('saving the others says the unread recipe is not saved', (
    tester,
  ) async {
    final popped = <Object?>[];
    await pumpPreview(
      tester,
      recipes: [clean, unread],
      popped: popped,
      editorArgs: [],
    );

    await tester.tap(find.byWidgetPredicate((w) => w is ElevatedButton));
    await tester.pumpAndSettle();
    expect(find.text('1 recept sparas inte'), findsOneWidget);

    await tester.tap(find.text(sv.commonBack));
    await tester.pumpAndSettle();
    expect(popped, isEmpty);
    expect(find.byKey(const ValueKey('batch-import-unread-1')), findsOneWidget);
  });

  testWidgets('an unread recipe opened but not saved is still asked about', (
    tester,
  ) async {
    final popped = <Object?>[];
    await pumpPreview(
      tester,
      recipes: [clean, unread],
      popped: popped,
      editorArgs: [],
    );

    await tester.tap(find.byKey(const ValueKey('batch-import-unread-1')));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('editor'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((w) => w is ElevatedButton));
    await tester.pumpAndSettle();

    expect(find.text('1 recept sparas inte'), findsOneWidget);
    expect(popped, isEmpty);
  });

  testWidgets('no question once the editor has saved the unread recipe', (
    tester,
  ) async {
    final popped = <Object?>[];
    await pumpPreview(
      tester,
      recipes: [clean, unread],
      popped: popped,
      editorArgs: [],
    );

    await tester.tap(find.byKey(const ValueKey('batch-import-unread-1')));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('editor'))).pop(unread);
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((w) => w is ElevatedButton));
    await tester.pumpAndSettle();

    expect(popped.single, [clean]);
  });

  testWidgets(
    'a batch of only unread recipes offers no select-all and cannot be saved',
    (
      tester,
    ) async {
      final single = RecipeBuilder()
          .withId('single')
          .withTitle('Kålpudding')
          .withIngredients(['1 vitkålshuvud', '% tsk salt'])
          .build();
      await pumpPreview(
        tester,
        recipes: [unread, single],
        popped: [],
        editorArgs: [],
      );

      expect(
        find.text('1 rad kunde inte läsas. Tryck för att granska receptet.'),
        findsOneWidget,
      );
      expect(find.text('Markera alla'), findsNothing);

      final confirm = tester.widget<ButtonStyleButton>(
        find.byWidgetPredicate((w) => w is ElevatedButton),
      );
      expect(confirm.onPressed, isNull);
    },
  );

  group('BUT-2317 the review on every open', () {
    late ParsedRecipeCache cache;

    setUp(() {
      cache = ParsedRecipeCache();
      GetIt.instance.registerSingleton<ParsedRecipeCache>(cache);
    });

    Future<void> openAndClose(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('batch-import-unread-1')));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('editor'))).pop();
      await tester.pumpAndSettle();
    }

    testWidgets('a second open of the same recipe gets its review snapshot', (
      tester,
    ) async {
      ImportCorrectionSnapshot.capture(
        unread,
        source: ImportSource.photo,
        cache: cache,
      );
      final stored = cache.contains(unread.id);
      final snapshots = <ParsedRecipe?>[];
      await pumpPreview(
        tester,
        recipes: [clean, unread],
        popped: [],
        editorArgs: [],
        editorSnapshots: snapshots,
      );

      await openAndClose(tester);
      await openAndClose(tester);
      await openAndClose(tester);

      expect(stored, isTrue);
      expect(snapshots, hasLength(3));
      for (final snapshot in snapshots) {
        expect(
          snapshot?.metadata.parserVersion,
          ImportCorrectionSnapshot.reviewParserVersion,
        );
      }
      expect(identical(snapshots[0], snapshots[1]), isTrue);
    });

    testWidgets('a crossed-out row is still marked on a second open', (
      tester,
    ) async {
      ImportCorrectionSnapshot.capture(
        unread,
        source: ImportSource.photo,
        cache: cache,
      );
      StruckRows.note(
        [unread],
        [
          (text: unread.ingredients.join('\n'), struckLines: {2}),
        ],
        cache: cache,
      );
      final snapshots = <ParsedRecipe?>[];
      await pumpPreview(
        tester,
        recipes: [clean, unread],
        popped: [],
        editorArgs: [],
        editorSnapshots: snapshots,
      );

      await openAndClose(tester);
      await openAndClose(tester);

      expect(
        [for (final s in snapshots) s?.struckRows],
        [
          {2},
          {2},
        ],
      );
    });

    testWidgets('a recipe with only a crossed-out line is not in the batch', (
      tester,
    ) async {
      ImportCorrectionSnapshot.capture(
        clean,
        source: ImportSource.photo,
        cache: cache,
      );
      StruckRows.note(
        [clean],
        [
          (text: clean.ingredients.join('\n'), struckLines: {0}),
        ],
        cache: cache,
      );
      final snapshots = <ParsedRecipe?>[];
      await pumpPreview(
        tester,
        recipes: [clean, unread],
        popped: [],
        editorArgs: [],
        editorSnapshots: snapshots,
      );

      expect(find.textContaining('ser överstruken ut'), findsOneWidget);
      // Both recipes need review, so no row can be ticked into the batch.
      expect(
        find.byWidgetPredicate((w) => w is ButleryItemRow && w.checked != null),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('batch-import-unread-0')));
      await tester.pumpAndSettle();

      expect(snapshots.single?.struckRows, {0});
    });

    testWidgets('a recipe imported without a snapshot opens without one', (
      tester,
    ) async {
      final snapshots = <ParsedRecipe?>[];
      await pumpPreview(
        tester,
        recipes: [clean, unread],
        popped: [],
        editorArgs: [],
        editorSnapshots: snapshots,
      );

      await openAndClose(tester);
      await openAndClose(tester);

      expect(snapshots, [null, null]);
    });
  });

  group('BUT-2663 the duplicate question before the review', () {
    final stored = RecipeBuilder()
        .withId('stored')
        .withTitle('Potatisbullar')
        .withIngredients(['gammal rad'])
        .build();
    final row = find.byKey(const ValueKey('batch-import-unread-1'));

    Future<List<Object?>> openRow(
      WidgetTester tester,
      List<Object?> editorArgs,
    ) async {
      registerFallbackValue(stored);
      when(
        () => service.findByTitle('Potatisbullar'),
      ).thenAnswer((_) async => [stored]);
      final popped = await pumpPreview(
        tester,
        recipes: [clean, unread],
        popped: [],
        editorArgs: editorArgs,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      return popped;
    }

    // The row still asks to be reviewed, so it is not marked as opened.
    void expectStillUnreviewed(List<Object?> editorArgs, List<Object?> popped) {
      expect(editorArgs, isEmpty);
      expect(popped, isEmpty);
      expect(find.byType(BatchImportPreview), findsOneWidget);
      expect(row.hitTestable(), findsOneWidget);
      expect(
        find.text('2 rader kunde inte läsas. Tryck för att granska receptet.'),
        findsOneWidget,
      );
      expect(find.text('Öppnat för granskning'), findsNothing);
      verifyNever(() => service.updateRecipe(any()));
    }

    testWidgets('asks before the form opens and offers no write to the stored '
        'recipe', (tester) async {
      final editorArgs = <Object?>[];
      await openRow(tester, editorArgs);

      expect(find.text(sv.duplicateMergeSaveAsNew), findsOneWidget);
      expect(find.text(sv.duplicateMergeKeepExisting), findsOneWidget);
      expect(find.text(sv.duplicateMergeReplaceWithNew), findsNothing);
      expect(find.text(sv.duplicateMergeBestFields), findsNothing);
      expect(editorArgs, isEmpty);
    });

    testWidgets('"Spara som nytt" opens the form and marks the row', (
      tester,
    ) async {
      final editorArgs = <Object?>[];
      await openRow(tester, editorArgs);
      await tester.tap(find.text(sv.duplicateMergeSaveAsNew));
      await tester.pumpAndSettle();

      expect(editorArgs.single, {'initialRecipe': unread, 'isTemplate': true});
      Navigator.of(tester.element(find.text('editor'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Öppnat för granskning'), findsOneWidget);
    });

    testWidgets('"Behåll befintligt" stays on the preview', (tester) async {
      final editorArgs = <Object?>[];
      final popped = await openRow(tester, editorArgs);
      await tester.tap(find.text(sv.duplicateMergeKeepExisting));
      await tester.pumpAndSettle();

      expectStillUnreviewed(editorArgs, popped);
    });

    testWidgets('a dismissed question stays, and the next tap asks again', (
      tester,
    ) async {
      final editorArgs = <Object?>[];
      final popped = await openRow(tester, editorArgs);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expectStillUnreviewed(editorArgs, popped);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text(sv.duplicateMergeSaveAsNew), findsOneWidget);
    });

    // Recipes read off one page share its address without being the same one.
    for (final (name, shared) in [('one row', false), ('two rows', true)]) {
      testWidgets(
        'an address on $name ${shared ? 'is no' : 'is a'} duplicate',
        (
          tester,
        ) async {
          const page = 'https://exempel.se/middagar';
          when(() => service.findBySourceUrl(page)).thenAnswer(
            (_) async => [stored.copyWith(title: 'Mormors middag')],
          );
          final fromPage = unread.copyWith(sourceUrl: page);
          final editorArgs = <Object?>[];
          await pumpPreview(
            tester,
            recipes: [
              shared ? clean.copyWith(sourceUrl: page) : clean,
              fromPage,
            ],
            popped: [],
            editorArgs: editorArgs,
          );

          await tester.tap(row);
          await tester.pumpAndSettle();

          expect(
            find.text(sv.duplicateMergeSaveAsNew),
            shared ? findsNothing : findsOneWidget,
          );
          expect(editorArgs, hasLength(shared ? 1 : 0));
        },
      );
    }
  });
}
