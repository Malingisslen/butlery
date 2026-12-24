/// BUT-2598: the recipe beside its original, and the rows taken over from it.
library;

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_compare_viewmodel.dart';
import 'package:butlery/views/recipe_detail/original_diff_view.dart';
import 'package:butlery/views/recipe_detail/recipe_compare_view.dart';
import 'package:butlery/widgets/recipe/compared_recipe.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/own_recipes_only.dart';

class _MockService extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

const _site = 'https://www.matbloggen.se/kottbullar';

void main() {
  late _MockService service;
  late MockImportManager importManager;
  late Recipe mine;
  late Recipe stored;
  late int pagesBuilt;
  VoidCallback? failPage;
  OriginalUndo? undo;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(RecipeFactory.build());
    registerFallbackValue(
      SourceArtefact(
        type: SourceArtefactType.url,
        payload: _site,
        fetchedAt: DateTime(2026),
      ),
    );
  });

  setUp(() async {
    pagesBuilt = 0;
    failPage = null;
    undo = null;
    mine = stored = RecipeFactory.build(
      id: 'mine',
      title: 'Köttbullar',
      ingredients: ['800 g köttfärs', '1 ägg'],
      instructions: ['Blanda.'],
      sourceUrl: _site,
    );
    service = _MockService();
    importManager = MockImportManager();
    when(() => service.getRecipeById('mine')).thenAnswer((_) => stored);
    when(() => service.updateRecipe(any())).thenAnswer((call) async {
      stored = call.positionalArguments.single as Recipe;
      return true;
    });
    when(
      () => service.readSourceText(any()),
    ).thenAnswer((_) async => 'Sidans text');
    when(
      () => importManager.reimportFromArtefact(
        any(),
        sourceUrl: any(named: 'sourceUrl'),
      ),
    ).thenAnswer(
      (_) async => ImportManagerResult.success(
        RecipeFactory.build(
          id: 'original',
          title: 'Köttbullar',
          ingredients: ['500 g köttfärs', '1 ägg', '1 tsk salt'],
          instructions: ['Blanda.'],
        ),
      ),
    );
    TestServiceLocator.registerMock<UnifiedRecipeService>(service);
    TestServiceLocator.registerMock<ImportManager>(importManager);
  });

  Future<void> open(
    WidgetTester tester, {
    bool canEdit = true,
    Recipe? recipe,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                undo = await Navigator.of(context).push<OriginalUndo>(
                  MaterialPageRoute(
                    builder: (_) => RecipeCompareView(
                      recipe: recipe ?? mine,
                      canEdit: canEdit,
                      canShowPages: true,
                      pageBuilder:
                          (
                            _, {
                            required page,
                            required onHost,
                            required onFailed,
                          }) {
                            pagesBuilt++;
                            failPage = onFailed;
                            return Text('SIDAN $page');
                          },
                    ),
                  ),
                ),
            child: const Text('öppna'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('öppna'));
    await tester.pumpAndSettle();
  }

  Future<void> showOriginal(WidgetTester tester) async {
    await tester.tap(find.text('Originalet'));
    await tester.pumpAndSettle();
  }

  Future<void> showDifferences(WidgetTester tester) async {
    await showOriginal(tester);
    await tester.tap(find.text('Visa skillnader'));
    await tester.pumpAndSettle();
  }

  FilledButton updateButton(WidgetTester tester) => tester.widget(
    find.descendant(
      of: find.byKey(OriginalDiffView.updateKey),
      matching: find.byWidgetPredicate((w) => w is FilledButton),
    ),
  );

  testWidgets('opens on the user\'s own recipe under the site\'s name, and '
      'fetches nothing until the original is asked for', (tester) async {
    await open(tester);
    expect(find.text('matbloggen.se'), findsOneWidget);
    expect(find.text('800 g köttfärs', findRichText: true), findsOneWidget);
    expect(find.text('Visa skillnader'), findsNothing);
    expect(pagesBuilt, 0);
    verifyNever(() => service.readSourceText(any()));

    await showOriginal(tester);
    expect(find.text('SIDAN $_site'), findsOneWidget);
    expect(find.text('Visa skillnader'), findsOneWidget);
    verifyNever(() => service.readSourceText(any()));

    await tester.tap(find.text('Mitt recept'));
    await tester.pumpAndSettle();
    expect(find.text('Visa skillnader'), findsNothing);
  });

  testWidgets('a page that is gone gives way to the saved text', (
    tester,
  ) async {
    await open(tester);
    await showOriginal(tester);
    failPage!();
    await tester.pumpAndSettle();
    expect(find.textContaining('SIDAN'), findsNothing);
    expect(find.text('Sidans text'), findsOneWidget);
    expect(find.textContaining('går inte att visa'), findsOneWidget);
  });

  testWidgets('a page that is gone and left no text says so and leads to the '
      'browser', (tester) async {
    when(() => service.readSourceText(any())).thenAnswer((_) async => null);
    await open(tester);
    await showOriginal(tester);
    failPage!();
    await tester.pumpAndSettle();
    expect(find.text('Öppna i webbläsaren'), findsOneWidget);
  });

  testWidgets('a pasted recipe shows its text and has nothing to open', (
    tester,
  ) async {
    await open(
      tester,
      recipe: RecipeFactory.build(id: 'other').copyWith(
        sourceArtefact: SourceArtefact(
          type: SourceArtefactType.textPaste,
          payload: 'Klistrat recept',
          fetchedAt: DateTime(2026, 11, 2),
        ),
      ),
    );
    await showOriginal(tester);
    expect(find.text('Klistrat recept'), findsOneWidget);
    expect(find.textContaining('Sparad'), findsOneWidget);
    expect(find.bySemanticsLabel('Öppna i webbläsaren'), findsNothing);
  });

  testWidgets('someone else\'s recipe can be read beside its page but not '
      'updated', (tester) async {
    await open(tester, canEdit: false);
    expect(find.text('Mitt recept'), findsNothing);
    await showOriginal(tester);
    expect(find.textContaining('SIDAN'), findsOneWidget);
    expect(find.text('Visa skillnader'), findsNothing);
  });

  testWidgets('nothing is chosen from the start; only the row pressed is '
      'saved, and Ångra gives the recipe back', (tester) async {
    await open(tester);
    await showDifferences(tester);
    expect(find.byType(MarkedDifference), findsNWidgets(2));
    expect(find.text('Originalet: 500 g köttfärs'), findsOneWidget);
    expect(updateButton(tester).onPressed, isNull);

    await tester.tap(find.text('Lägg till'));
    await tester.pumpAndSettle();
    expect(find.text('Läggs till'), findsOneWidget);
    expect(find.text('Byt'), findsOneWidget);
    verifyNever(() => service.updateRecipe(any()));

    await tester.tap(find.byKey(OriginalDiffView.updateKey));
    await tester.pumpAndSettle();
    expect(find.text('öppna'), findsOneWidget);
    expect(stored.ingredients, ['800 g köttfärs', '1 ägg', '1 tsk salt']);

    expect(await undo!(), isTrue);
    expect(stored.ingredients, mine.ingredients);
  });

  testWidgets('a choice can be taken back before it is saved', (tester) async {
    await open(tester);
    await showDifferences(tester);
    await tester.tap(find.text('Byt'));
    await tester.pumpAndSettle();
    expect(find.text('500 g köttfärs', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();
    expect(find.text('Byt'), findsOneWidget);
    expect(updateButton(tester).onPressed, isNull);
  });

  testWidgets('a refused save says so and keeps the choice', (tester) async {
    when(() => service.updateRecipe(any())).thenAnswer((_) async => false);
    await open(tester);
    await showDifferences(tester);
    await tester.tap(find.text('Byt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(OriginalDiffView.updateKey));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Byts mot originalets'), findsOneWidget);
    expect(stored, same(mine));
  });

  testWidgets('a failed reading says so and stays on the original', (
    tester,
  ) async {
    when(
      () => importManager.reimportFromArtefact(
        any(),
        sourceUrl: any(named: 'sourceUrl'),
      ),
    ).thenThrow(StateError('nät'));
    await open(tester);
    await showDifferences(tester);
    expect(find.byType(OriginalDiffView), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a screen reader hears what each button does to which row', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await showDifferences(tester);
    final l = lookupAppLocalizations(const Locale('sv'));
    expect(
      find.bySemanticsLabel(
        l.a11yRecipeDiffSwap('800 g köttfärs', '500 g köttfärs'),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(l.a11yRecipeDiffAdd('1 tsk salt')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('an amount is bold as far as its unit', (tester) async {
    Future<List<String>> bold(String line) async {
      await tester.pumpWidget(MaterialApp(home: IngredientLineText(line)));
      final parts = <String>[];
      tester.widget<RichText>(find.byType(RichText)).text.visitChildren((s) {
        if (s is TextSpan &&
            s.text != null &&
            s.style?.fontWeight == FontWeight.w700) {
          parts.add(s.text!);
        }
        return true;
      });
      return parts;
    }

    expect(await bold('800 g köttfärs'), ['800 g ']);
    expect(await bold('ca 2 dl mjölk'), ['ca 2 dl ']);
    expect(await bold('2 ägg'), ['2']);
    expect(await bold('salt'), isEmpty);
  });

  testWidgets('headings and the owner\'s own step numbers are kept', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ComparedRecipe.plain(
            RecipeFactory.build(
              id: 'x',
              ingredients: ['2 ägg'],
              instructions: ['Vispa.', 'Stek.'],
            ).copyWith(
              structuredIngredients: const [
                RecipeIngredient(name: 'ägg', raw: '2 ägg', section: 'Smet'),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('SMET'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Stek.'), findsOneWidget);
  });
}
