import 'dart:async';

import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/import_manager_result.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/recipe/original_diff.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_compare_viewmodel.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/own_recipes_only.dart';

class _MockService extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

const _site = 'https://www.matbloggen.se/kottbullar';

SourceArtefact _artefact(SourceArtefactType type, String payload) =>
    SourceArtefact(
      type: type,
      payload: payload,
      fetchedAt: DateTime(2026, 11, 2),
    );

void main() {
  late _MockService service;
  late MockImportManager importManager;
  late Recipe mine;

  /// What the app holds in memory; a save replaces it.
  late Recipe? stored;

  Recipe original({
    String title = 'Köttbullar',
    List<String> ingredients = const ['500 g köttfärs', '1 ägg', '1 tsk salt'],
  }) => RecipeFactory.build(
    id: 'from-import',
    title: title,
    ingredients: ingredients,
    instructions: ['Blanda.', 'Stek.'],
  );

  void rereadGives(FutureOr<ImportManagerResult> Function() answer) => when(
    () => importManager.reimportFromArtefact(
      any(),
      sourceUrl: any(named: 'sourceUrl'),
    ),
  ).thenAnswer((_) async => answer());

  List<OriginalDifference> ofKind(
    RecipeCompareViewModel viewModel,
    DifferenceKind kind,
  ) => [
    for (final d in viewModel.diff!.differences)
      if (d.kind == kind) d,
  ];

  void chooseAll(RecipeCompareViewModel viewModel, DifferenceKind kind) {
    for (final d in ofKind(viewModel, kind)) {
      viewModel.choose(d, chosen: true);
    }
  }

  RecipeCompareViewModel build({
    Recipe? recipe,
    bool canEdit = true,
    bool canShowPages = true,
  }) {
    final viewModel = RecipeCompareViewModel(
      recipe: recipe ?? mine,
      canEdit: canEdit,
      recipeService: service,
      importManager: () => importManager,
      canShowPages: canShowPages,
    );
    addTearDown(() {
      if (!viewModel.isDisposed) viewModel.dispose();
    });
    return viewModel;
  }

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(RecipeFactory.build());
    registerFallbackValue(_artefact(SourceArtefactType.url, _site));
  });

  setUp(() {
    service = _MockService();
    importManager = MockImportManager();
    mine = RecipeFactory.build(
      id: 'mine',
      title: 'Köttbullar',
      ingredients: ['800 g köttfärs', '1 nypa kärlek', '1 ägg'],
      instructions: ['Blanda.', 'Stek.'],
      sourceUrl: _site,
    );
    stored = mine;
    when(() => service.getRecipeById('mine')).thenAnswer((_) => stored);
    when(() => service.updateRecipe(any())).thenAnswer((call) async {
      stored = call.positionalArguments.single as Recipe;
      return true;
    });
    when(
      () => service.readSourceText(any()),
    ).thenAnswer((_) async => 'Sidans text');
    rereadGives(() => ImportManagerResult.success(original()));
  });

  group('the original', () {
    test('is the page, and nothing is read from the server for it', () async {
      final viewModel = build();
      await viewModel.loadSavedText();
      expect(viewModel.page, Uri.parse(_site));
      expect(viewModel.host, 'www.matbloggen.se');
      verifyNever(() => service.readSourceText(any()));
    });

    test('a page that cannot be shown gives way to the saved text, read '
        'once', () async {
      final viewModel = build()..pageCouldNotBeShown();
      expect(viewModel.isReadingSavedText, isTrue);
      await pumpEventQueue();
      viewModel.pageCouldNotBeShown();
      await viewModel.loadSavedText();
      expect(viewModel.page, isNull);
      expect(viewModel.host, 'www.matbloggen.se');
      expect(viewModel.savedText, 'Sidans text');
      expect(viewModel.savedTextIsPage, isTrue);
      verify(() => service.readSourceText('mine')).called(1);
    });

    test('of a recipe that is not the user\'s own is never asked for as '
        'saved text', () async {
      final viewModel = build(canEdit: false)..pageCouldNotBeShown();
      await pumpEventQueue();
      expect(viewModel.savedText, isNull);
      expect(viewModel.canReread, isFalse);
      expect(await viewModel.reread(), RereadOutcome.cancelled);
      verifyNever(() => service.readSourceText(any()));
    });

    test(
      'of a pasted or dictated recipe is its text, without a read',
      () async {
        final viewModel = build(
          recipe: RecipeFactory.build(id: 'mine').copyWith(
            sourceArtefact: _artefact(SourceArtefactType.textPaste, 'Klistrat'),
          ),
        );
        await viewModel.loadSavedText();
        expect(viewModel.page, isNull);
        expect(viewModel.externalUrl, isNull);
        expect(viewModel.savedText, 'Klistrat');
        expect(viewModel.savedTextIsPage, isFalse);
        expect(viewModel.canReread, isTrue);
        verifyNever(() => service.readSourceText(any()));
      },
    );

    test('of a social post is never the site\'s page', () {
      final viewModel = build(
        recipe: mine.copyWith(
          sourceUrl: 'https://www.tiktok.com/@a/video/1',
          sourceArtefact: _artefact(SourceArtefactType.tiktokCaption, 'Text'),
        ),
      );
      expect(viewModel.page, isNull);
      expect(viewModel.savedText, 'Text');
      expect(viewModel.externalUrl, contains('tiktok'));
    });

    test('is not the page where the app cannot show one', () {
      expect(build(canShowPages: false).page, isNull);
    });

    test('a failed read of the saved text ends in no text', () async {
      when(() => service.readSourceText(any())).thenThrow(StateError('nej'));
      final viewModel = build()..pageCouldNotBeShown();
      await pumpEventQueue();
      expect(viewModel.savedText, isNull);
      expect(viewModel.isReadingSavedText, isFalse);
    });
  });

  group('Visa skillnader', () {
    test('chooses nothing and saves nothing', () async {
      final viewModel = build();
      expect(await viewModel.reread(), RereadOutcome.differences);
      expect(ofKind(viewModel, DifferenceKind.missing), isNotEmpty);
      expect(
        ofKind(viewModel, DifferenceKind.different).map((d) => d.mine),
        contains('800 g köttfärs'),
      );
      expect(viewModel.chosenCount, 0);
      expect(viewModel.diff!.differences.any(viewModel.isChosen), isFalse);
      verifyNever(() => service.updateRecipe(any()));
    });

    test('a second time uses the original already read, and forgets what was '
        'chosen', () async {
      final viewModel = build();
      await viewModel.reread();
      chooseAll(viewModel, DifferenceKind.missing);
      expect(await viewModel.reread(), RereadOutcome.differences);
      expect(viewModel.chosenCount, 0);
      verify(
        () => importManager.reimportFromArtefact(
          any(),
          sourceUrl: any(named: 'sourceUrl'),
        ),
      ).called(1);
    });

    test('reads the page again for a recipe without a stored source', () async {
      await build().reread();
      final from =
          verify(
                () => importManager.reimportFromArtefact(
                  captureAny(),
                  sourceUrl: _site,
                ),
              ).captured.single
              as SourceArtefact;
      expect(from.type, SourceArtefactType.url);
      expect(from.payload, _site);
    });

    test('reads the link the recipe has now, not the one it was imported '
        'from', () async {
      await build(
        recipe: mine.copyWith(
          sourceArtefact: _artefact(
            SourceArtefactType.url,
            'https://www.gammal.se/kottbullar',
          ),
        ),
      ).reread();
      final from =
          verify(
                () => importManager.reimportFromArtefact(
                  captureAny(),
                  sourceUrl: _site,
                ),
              ).captured.single
              as SourceArtefact;
      expect(from.payload, _site);
    });

    test('says when the import quota stopped the reading', () async {
      final denied = RateLimitDenied(
        message: 'raw',
        retryAfter: const Duration(hours: 1),
        limitType: LimitType.perDay,
        suggestedAction: FallbackAction.values.first,
      );
      rereadGives(() => ImportManagerResult.rateLimit(denied));
      final viewModel = build();
      expect(await viewModel.reread(), RereadOutcome.failed);
      expect(viewModel.rereadStoppedBy, denied.swedishMessage);
    });

    test('the same recipe has no differences', () async {
      rereadGives(() => ImportManagerResult.success(mine));
      expect(await build().reread(), RereadOutcome.noDifferences);
    });

    test('a failure, an error and a poorer reading all fail', () async {
      final viewModel = build();
      rereadGives(() => throw StateError('nät'));
      expect(await viewModel.reread(), RereadOutcome.failed);
      rereadGives(
        () => ImportManagerResult.success(original(ingredients: ['salt'])),
      );
      expect(await viewModel.reread(), RereadOutcome.failed);
      expect(viewModel.isRereading, isFalse);
    });

    test('gives up after 45 seconds and stops the reading', () {
      fakeAsync((async) {
        ImportCancel? switchSeen;
        when(
          () => importManager.reimportFromArtefact(
            any(),
            sourceUrl: any(named: 'sourceUrl'),
          ),
        ).thenAnswer((_) {
          switchSeen = ImportCancel.current;
          return Completer<ImportManagerResult>().future;
        });
        RereadOutcome? outcome;
        unawaited(build().reread().then((o) => outcome = o));
        async.elapse(const Duration(seconds: 44));
        expect(outcome, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(outcome, RereadOutcome.failed);
        expect(switchSeen!.isCancelled, isTrue);
      });
    });

    test('leaving stops the reading', () async {
      ImportCancel? switchSeen;
      final answer = Completer<ImportManagerResult>();
      when(
        () => importManager.reimportFromArtefact(
          any(),
          sourceUrl: any(named: 'sourceUrl'),
        ),
      ).thenAnswer((_) {
        switchSeen = ImportCancel.current;
        return answer.future;
      });
      final viewModel = build();
      final outcome = viewModel.reread();
      viewModel.dispose();
      expect(switchSeen!.isCancelled, isTrue);
      answer.complete(ImportManagerResult.success(original()));
      expect(await outcome, RereadOutcome.cancelled);
    });
  });

  group('Uppdatera', () {
    test('takes the chosen rows and leaves the rest and everything of the '
        'user\'s own', () async {
      stored = mine = mine.copyWith(rating: 3.0, isPublic: true);
      final viewModel = build();
      await viewModel.reread();
      chooseAll(viewModel, DifferenceKind.missing);
      expect(await viewModel.saveChosen(), OriginalSaveOutcome.saved);
      expect(stored!.id, 'mine');
      expect(stored!.ingredients, containsAllInOrder(mine.ingredients));
      expect(stored!.ingredients, contains('1 tsk salt'));
      expect(stored!.rating, 3.0);
      expect(stored!.isPublic, isTrue);
      expect(stored!.imageUrls, mine.imageUrls);
      expect(stored!.sourceUrl, _site);
      expect(stored!.sourceText, isNull);
    });

    test(
      'saves nothing over an edit made meanwhile, and compares anew',
      () async {
        final viewModel = build();
        await viewModel.reread();
        chooseAll(viewModel, DifferenceKind.missing);
        stored = mine.copyWith(
          ingredients: [...mine.ingredients, '1 tsk salt'],
        );
        expect(
          await viewModel.saveChosen(),
          OriginalSaveOutcome.changedMeanwhile,
        );
        verifyNever(() => service.updateRecipe(any()));
        expect(
          ofKind(viewModel, DifferenceKind.missing).map((d) => d.original),
          isNot(contains('1 tsk salt')),
        );
      },
    );

    test('keeps a rating given meanwhile', () async {
      final viewModel = build();
      await viewModel.reread();
      chooseAll(viewModel, DifferenceKind.missing);
      stored = mine.copyWith(rating: 1.0);
      expect(await viewModel.saveChosen(), OriginalSaveOutcome.saved);
      expect(stored!.rating, 1.0);
    });

    test('says so when another device\'s version was kept', () async {
      when(() => service.updateRecipe(any())).thenAnswer((_) async {
        stored = mine.copyWith(title: 'Andra telefonens');
        return true;
      });
      final viewModel = build();
      await viewModel.reread();
      chooseAll(viewModel, DifferenceKind.missing);
      expect(
        await viewModel.saveChosen(),
        OriginalSaveOutcome.otherVersionKept,
      );
      expect(viewModel.undo, isNull);
    });

    test('a refused save, a thrown one and an empty choice all fail', () async {
      final viewModel = build();
      await viewModel.reread();
      chooseAll(viewModel, DifferenceKind.missing);
      when(() => service.updateRecipe(any())).thenAnswer((_) async => false);
      expect(await viewModel.saveChosen(), OriginalSaveOutcome.failed);
      when(() => service.updateRecipe(any())).thenThrow(StateError('nät'));
      expect(await viewModel.saveChosen(), OriginalSaveOutcome.failed);
      for (final d in ofKind(viewModel, DifferenceKind.missing)) {
        viewModel.choose(d, chosen: false);
      }
      expect(viewModel.chosenCount, 0);
      expect(await viewModel.saveChosen(), OriginalSaveOutcome.failed);
      expect(viewModel.undo, isNull);
    });
  });

  group('Ångra', () {
    test('gives the same recipe back, after the page is closed too', () async {
      final viewModel = build();
      await viewModel.reread();
      chooseAll(viewModel, DifferenceKind.different);
      chooseAll(viewModel, DifferenceKind.missing);
      await viewModel.saveChosen();
      final undo = viewModel.undo!;
      viewModel.dispose();
      expect(await undo(), isTrue);
      expect(RecipeContent.of(mine).matches(stored!), isTrue);
      expect(stored!.title, 'Köttbullar');
      expect(stored!.ingredients, ['800 g köttfärs', '1 nypa kärlek', '1 ägg']);
      expect(stored!.instructions, ['Blanda.', 'Stek.']);
      expect(stored!.core.portions, mine.core.portions);
      expect(stored!.core.timeMinutes, mine.core.timeMinutes);
      expect(stored!.description, mine.description);
    });

    test('writes nothing over what was changed after the update', () async {
      final viewModel = build();
      await viewModel.reread();
      chooseAll(viewModel, DifferenceKind.missing);
      await viewModel.saveChosen();
      final edited = stored = stored!.copyWith(title: 'Nytt namn');
      expect(await viewModel.undo!(), isFalse);
      expect(stored, same(edited));
    });
  });
}
