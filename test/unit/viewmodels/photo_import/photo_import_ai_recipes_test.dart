/// Every recipe an AI reading finds on a photo reaches the recipe list, so the
/// picker shows as it does when the phone splits a page.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/services/import/parsers/unread_line_detector.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/feedback/import_correction_snapshot.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/services/import/photo_import_strategy.dart';
import 'package:butlery/services/ocr/device_text_recognizer.dart';
import 'package:butlery/services/ocr_extraction_service.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';

import '../../../fixtures/ocr_test_data.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MissingRecognizer implements DeviceTextRecognizer {
  @override
  bool get isAvailable => true;

  @override
  Future<RecognitionResult?> recognize(Uint8List imageBytes) async => null;

  @override
  Future<void> dispose() async {}
}

class _OnlineConnectivity extends Fake
    implements ConnectivityMonitoringService {
  @override
  bool get isConnectedToInternet => true;
}

class _ScriptedVision extends Fake implements LlmEnhancementService {
  _ScriptedVision(this.script);

  final List<ImportResultV2> script;
  int calls = 0;

  @override
  Future<ImportResultV2> extractFromImage(
    Uint8List imageBytes, {
    String? context,
    bool isHandwritten = false,
  }) async => script[calls++];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockImportManager manager;
  late PhotoImportViewModel vm;

  Recipe recipe(
    String title, {
    List<String> ingredients = const ['1 dl mjöl'],
    List<String> steps = const ['Blanda.'],
  }) => RecipeFactory.build(
    id: 'ai_${title.isEmpty ? 'untitled' : title}',
    title: title,
    ingredients: ingredients,
    instructions: steps,
  );

  ImportManagerResult answer(List<Recipe> recipes, {bool continues = false}) =>
      ImportManagerResult.success(
        recipes.first,
        aiRecipes: PhotoAiRecipes(
          recipes,
          firstContinuesFromPreviousPage: continues,
        ),
      );

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    await BaseUnitTest.setupUnit();
    registerFallbackValue(RecipeFactory.build());
    registerFallbackValue(ConsentPurposes.defaults());
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    OCRExtractionService.createForTesting(
      testDeviceRecognizer: _MissingRecognizer(),
      testOnDeviceEnabled: () => true,
      registerAsInstance: true,
    );
    manager = MockImportManager();
    vm =
        PhotoImportViewModel(
            importManager: manager,
            connectivity: _OnlineConnectivity(),
          )
          ..hasAiConsentOverride = (() async => true)
          ..grantAiConsentOverride = (() async => true);
  });

  tearDown(() async {
    vm.dispose();
    OCRExtractionService.resetForTesting();
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  void visionAnswers(List<ImportManagerResult> results) {
    var i = 0;
    when(
      () => manager.importSinglePhoto(any(), options: any(named: 'options')),
    ).thenAnswer((_) async => results[i++]);
  }

  Future<void> readThroughOffer(int pages) async {
    for (var i = 0; i < pages; i++) {
      vm.stagePageForTesting(OCRTestImages.uniqueImage(i + 1));
    }
    await vm.readPages();
    await vm.acceptAiOffer();
  }

  test(
    'one page with two recipes fills the list and opens the picker',
    () async {
      visionAnswers([
        answer([recipe('Ett'), recipe('Två')]),
      ]);

      await readThroughOffer(1);

      expect(vm.parsedRecipes.map((r) => r.title), ['Ett', 'Två']);
      expect(vm.hasMultipleRecipes, isTrue);
      expect(vm.parsedRecipe, isNull);
      expect(vm.parsedRecipes.every(vm.isAiFoundRecipe), isTrue);
      expect(vm.recipesReadByAi, isTrue);
    },
  );

  test('one page with one recipe behaves as a single import', () async {
    visionAnswers([
      answer([recipe('Ensam')]),
    ]);

    await readThroughOffer(1);

    expect(vm.parsedRecipes, hasLength(1));
    expect(vm.parsedRecipe?.title, 'Ensam');
  });

  ImportManagerResult withNames(ImportManagerResult r, List<String> names) =>
      ImportManagerResult.success(
        r.recipe,
        aiRecipes: r.aiRecipes,
        metadata: {'relatedRecipeNames': names},
      );

  test('one AI-read page carries its related names, and a new photo '
      'clears them', () async {
    visionAnswers([
      withNames(answer([recipe('Kalops')]), ['Pressgurka']),
    ]);

    await readThroughOffer(1);

    expect(vm.relatedRecipeNames, ['Pressgurka']);

    vm.clearPhoto();

    expect(vm.relatedRecipeNames, isEmpty);
  });

  test('pages joined into one recipe carry the union of their names '
      'without duplicates', () async {
    visionAnswers([
      withNames(answer([recipe('Bröd')]), ['Smör', 'Ost']),
      withNames(answer([recipe('')], continues: true), ['Ost', 'Sylt']),
    ]);

    await readThroughOffer(2);

    expect(vm.parsedRecipes, hasLength(1));
    expect(vm.relatedRecipeNames, ['Smör', 'Ost', 'Sylt']);
  });

  test('pages that make several recipes carry no names', () async {
    visionAnswers([
      withNames(answer([recipe('Ett')]), ['Smör']),
      withNames(answer([recipe('Två')]), ['Ost']),
    ]);

    await readThroughOffer(2);

    expect(vm.parsedRecipes, hasLength(2));
    expect(vm.relatedRecipeNames, isEmpty);
  });

  test('a lone continuation gets the placeholder title', () async {
    visionAnswers([
      answer([recipe('')], continues: true),
    ]);

    await readThroughOffer(1);

    expect(vm.parsedRecipe?.title, AppLocale.current.llmUnknownRecipe);
  });

  test(
    'two pages: the continuation is joined, with no text round trip',
    () async {
      visionAnswers([
        answer([
          recipe('Bröd', ingredients: ['5 dl mjöl'], steps: ['Knåda.']),
        ]),
        answer([
          recipe('', ingredients: ['1 tsk salt'], steps: ['Grädda.']),
          recipe('Kaka'),
        ], continues: true),
      ]);

      await readThroughOffer(2);

      expect(vm.parsedRecipes.map((r) => r.title), ['Bröd', 'Kaka']);
      expect(vm.parsedRecipes.first.ingredients, ['5 dl mjöl', '1 tsk salt']);
      expect(vm.parsedRecipes.first.instructions, ['Knåda.', 'Grädda.']);
      verifyNever(
        () => manager.autoParseMulti(
          any(),
          layout: any(named: 'layout'),
          channel: any(named: 'channel'),
          reflow: any(named: 'reflow'),
        ),
      );
    },
  );

  test(
    'a page answered with text keeps the text route for the pages',
    () async {
      visionAnswers([
        answer([recipe('Bröd')]),
        ImportManagerResult.assistance(extractedText: 'Rå text från sidan två'),
      ]);
      when(
        () => manager.autoParseMulti(
          any(),
          layout: any(named: 'layout'),
          channel: any(named: 'channel'),
          reflow: any(named: 'reflow'),
        ),
      ).thenAnswer(
        (_) async => BatchImportResult(
          results: const [],
          successfulRecipes: [recipe('Från text')],
          errors: const [],
          totalProcessed: 1,
          successCount: 1,
          failureCount: 0,
        ),
      );

      await readThroughOffer(2);

      expect(vm.parsedRecipe?.title, 'Från text');
      expect(vm.isAiFoundRecipe(vm.parsedRecipes.single), isFalse);
      expect(vm.recipesReadByAi, isFalse);
    },
  );

  test(
    'a recipe the AI could not read is still reported on the text route',
    () async {
      final bread = recipe('Bröd');
      visionAnswers([
        ImportManagerResult.success(
          bread,
          aiRecipes: PhotoAiRecipes([bread], droppedRecipeCount: 1),
        ),
        ImportManagerResult.assistance(extractedText: 'Rå text från sidan två'),
      ]);
      when(
        () => manager.autoParseMulti(
          any(),
          layout: any(named: 'layout'),
          channel: any(named: 'channel'),
          reflow: any(named: 'reflow'),
        ),
      ).thenAnswer(
        (_) async => BatchImportResult(
          results: const [],
          successfulRecipes: [recipe('Från text')],
          errors: const [],
          totalProcessed: 1,
          successCount: 1,
          failureCount: 0,
        ),
      );

      await readThroughOffer(2);

      expect(vm.parsedRecipe?.title, 'Från text');
      expect(vm.droppedRecipeCount, 1);
    },
  );

  test(
    'recipes the AI could not read are summed over pages and cleared by a new photo',
    () async {
      final a = recipe('Ett');
      final b = recipe('Två');
      visionAnswers([
        ImportManagerResult.success(
          a,
          aiRecipes: PhotoAiRecipes([a], droppedRecipeCount: 1),
        ),
        ImportManagerResult.success(
          b,
          aiRecipes: PhotoAiRecipes([b], droppedRecipeCount: 2),
        ),
      ]);

      await readThroughOffer(2);

      expect(vm.droppedRecipeCount, 3);

      vm.clearPhoto();

      expect(vm.droppedRecipeCount, 0);
    },
  );

  group('review snapshots for every AI-read recipe', () {
    late ParsedRecipeCache cache;

    setUp(() {
      // tryGet is null without an initialised container, which would make
      // capture a silent no-op and these tests vacuous.
      prod.ServiceLocator.initialize(DIContainer());
      cache = ParsedRecipeCache();
      TestServiceLocator.registerSingleton<ParsedRecipeCache>(cache);
    });

    tearDown(() {
      TestServiceLocator.unregister<ParsedRecipeCache>();
      prod.ServiceLocator.reset();
    });

    test(
      'a second recipe on the page keeps its unread line for the review',
      () async {
        const unread = '${UnreadLineDetector.unreadMarker} smör';
        visionAnswers([
          answer([
            recipe('Ett'),
            recipe('Två', ingredients: ['2 dl mjölk', unread]),
          ]),
        ]);

        await readThroughOffer(1);

        expect(vm.parsedRecipes, hasLength(2));
        final snapshot = cache.retrieve(vm.parsedRecipes[1].id);
        expect(snapshot, isNotNull);
        expect(
          snapshot!.metadata.parserVersion,
          ImportCorrectionSnapshot.reviewParserVersion,
        );
        expect(snapshot.metadata.source, ImportSource.photo);
        final rows = snapshot.ingredients.value!;
        expect(rows.map((r) => r.originalLine), ['2 dl mjölk', unread]);
        expect(rows.last.confidence, ParseConfidence.failed);
        expect(rows.first.confidence, isNot(ParseConfidence.failed));
        expect(cache.contains(vm.parsedRecipes.first.id), isTrue);
      },
    );

    test(
      'a recipe joined across pages has a snapshot of the joined lines',
      () async {
        visionAnswers([
          answer([
            recipe('Bröd', ingredients: ['5 dl mjöl'], steps: ['Knåda.']),
          ]),
          answer([
            recipe(
              '',
              ingredients: ['${UnreadLineDetector.unreadMarker} salt'],
              steps: ['Grädda.'],
            ),
          ], continues: true),
        ]);

        await readThroughOffer(2);

        final joined = vm.parsedRecipe!;
        expect(joined.ingredients, hasLength(2));
        final snapshot = cache.retrieve(joined.id)!;
        final rows = snapshot.ingredients.value!;
        expect(rows.map((r) => r.originalLine), joined.ingredients);
        expect(rows.last.confidence, ParseConfidence.failed);
      },
    );
  });

  test(
    'through the real manager and strategy the list and recipe agree',
    () async {
      final first = recipe('Ett');
      final vision = _ScriptedVision([
        ImportSuccess(
          recipe: first,
          aiRecipes: PhotoAiRecipes(
            [first, recipe('Två')],
            firstContinuesFromPreviousPage: true,
            droppedRecipeCount: 1,
          ),
          confidence: 0.8,
          pipeline: 'photo',
          tier: 4,
          method: 'llm-vision',
          usedLlm: true,
        ),
      ]);
      final real = ImportManager.withStrategies(
        MockPersonalRecipeOperations(),
        [PhotoImportStrategy(llmEnhancement: () => vision)],
      );

      final result = await real.importSinglePhoto(
        'photo',
        options: {
          'imageBytes': OCRTestImages.uniqueImage(7),
          'visionOnly': true,
        },
      );

      expect(result.isSuccess, isTrue);
      expect(result.aiRecipes!.recipes, hasLength(2));
      expect(identical(result.aiRecipes!.recipes.first, result.recipe), isTrue);
      expect(result.aiRecipes!.firstContinuesFromPreviousPage, isTrue);
      expect(result.aiRecipes!.droppedRecipeCount, 1);
    },
  );

  group('headings, portions and yield of every AI-read recipe', () {
    setUp(() => SharedPreferences.setMockInitialValues(const {}));

    Recipe grouped(
      String title,
      List<(String, String?)> rows, {
      int? portions,
      String? makes,
    }) => Recipe.personal(
      title: title,
      description: '',
      mealType: 'Middag',
      portions: portions,
      yieldText: makes,
      ingredients: [for (final (raw, _) in rows) raw],
      structuredIngredients: [
        for (final (raw, section) in rows)
          RecipeIngredient(raw: raw, name: raw, section: section),
      ],
      instructions: const ['Blanda.', 'Grädda i 8 minuter.'],
    );

    // "Smör" with no amount closes one recipe above the next one's servings:
    // parsed as text, that row reads as a title.
    List<Recipe> spread() => [
      grouped('Kanelbullar', [
        ('50 g jäst', 'Deg'),
        ('150 g smör', 'Deg'),
        ('150 g smör', 'Fyllning'),
        ('Smör', null),
      ], makes: '20 bullar'),
      grouped('Stekt kyckling', [('4 kycklingfiléer', null)], portions: 4),
    ];

    List<Object?> facts(PhotoImportViewModel vm) => [
      for (final r in vm.parsedRecipes)
        (
          r.title,
          r.portions,
          r.core.yieldText,
          [
            for (final i in r.structuredIngredients) '${i.section}: ${i.raw}',
          ].join('|'),
          r.instructions.join('|'),
        ),
    ];

    final expected = [
      (
        'Kanelbullar',
        null,
        '20 bullar',
        'Deg: 50 g jäst|Deg: 150 g smör|Fyllning: 150 g smör|null: Smör',
        'Blanda.|Grädda i 8 minuter.',
      ),
      (
        'Stekt kyckling',
        4,
        null,
        'null: 4 kycklingfiléer',
        'Blanda.|Grädda i 8 minuter.',
      ),
    ];

    Future<void> draftSaved() async {
      final sw = Stopwatch()..start();
      while (await vm.loadPersistedDraft() == null &&
          sw.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    test('are there straight after the reading', () async {
      visionAnswers([answer(spread())]);
      await readThroughOffer(1);
      expect(facts(vm), expected);
    });

    test('are there when the draft is restored, under new ids', () async {
      visionAnswers([answer(spread())]);
      await readThroughOffer(1);
      final ids = [for (final r in vm.parsedRecipes) r.id];
      await draftSaved();

      final later = PhotoImportViewModel(importManager: manager);
      expect(await later.restoreDraft(), isTrue);
      expect(facts(later), expected);
      expect(later.recipesReadByAi, isTrue);
      expect(later.canAskAiToRead, isFalse);
      expect([for (final r in later.parsedRecipes) r.id], isNot(ids));
      later.dispose();
      verifyNever(
        () => manager.autoParseMulti(
          any(),
          layout: any(named: 'layout'),
          channel: any(named: 'channel'),
          reflow: any(named: 'reflow'),
        ),
      );
    });

    test('are there when a page is added to a restored draft', () async {
      visionAnswers([
        answer(spread()),
        answer([
          grouped('Pannkakor', [('3 ägg', null)], portions: 2),
        ]),
      ]);
      await readThroughOffer(1);
      await draftSaved();

      final later =
          PhotoImportViewModel(
              importManager: manager,
              connectivity: _OnlineConnectivity(),
            )
            ..hasAiConsentOverride = (() async => true)
            ..grantAiConsentOverride = (() async => true);
      addTearDown(later.dispose);
      expect(await later.restoreDraft(), isTrue);
      later.stagePageForTesting(OCRTestImages.uniqueImage(9));
      await later.readPages();
      await later.acceptAiOffer();

      expect(facts(later), [
        ...expected,
        (
          'Pannkakor',
          2,
          null,
          'null: 3 ägg',
          'Blanda.|Grädda i 8 minuter.',
        ),
      ]);
      verifyNever(
        () => manager.autoParseMulti(
          any(),
          layout: any(named: 'layout'),
          channel: any(named: 'channel'),
          reflow: any(named: 'reflow'),
        ),
      );
    });

    test('are there when a page is moved or removed', () async {
      final [buns, chicken] = spread();
      visionAnswers([
        answer([buns]),
        answer([chicken]),
      ]);
      await readThroughOffer(2);
      expect(facts(vm), expected);

      await vm.reorderPage(0, 2);
      expect(facts(vm), expected.reversed);

      await vm.removePage(0);
      expect(facts(vm), [expected.first]);
      expect(vm.parsedRecipe?.core.yieldText, '20 bullar');
    });

    test('are there when an added page could not be read', () async {
      visionAnswers([answer(spread())]);
      await readThroughOffer(1);

      vm.stagePageForTesting(OCRTestImages.uniqueImage(9));
      await vm.readPages();
      await vm.declineAiOffer();

      expect(facts(vm), expected);
    });
  });

  // BUT-2706: the text box beside the photo lost the sub-headings the recipe
  // itself has.
  test('the read text keeps the sub-headings of rows and steps', () async {
    final base = recipe('Bullar');
    visionAnswers([
      answer([
        base.copyWith(
          structuredIngredients: const [
            RecipeIngredient(
              raw: '1 msk jäst',
              amount: 1,
              unit: 'msk',
              name: 'jäst',
              section: 'Deg',
            ),
            RecipeIngredient(
              raw: '2 msk kanel',
              amount: 2,
              unit: 'msk',
              name: 'kanel',
              section: 'Fyllning',
            ),
          ],
          ingredients: const ['1 msk jäst', '2 msk kanel'],
          instructions: const ['Knåda.', 'Bred på.'],
          instructionSections: const ['Deg', 'Fyllning:'],
        ),
      ]),
    ]);

    await readThroughOffer(1);

    expect(
      vm.ocrText,
      contains('Deg:\n1 msk jäst\nFyllning:\n2 msk kanel'),
    );
    expect(vm.ocrText, contains('Deg:\nKnåda.\nFyllning:\nBred på.'));
  });

  test('a row with no sub-heading is set apart from the group above', () async {
    final base = recipe('Bullar');
    visionAnswers([
      answer([
        base.copyWith(
          instructions: const ['Knåda.', 'Grädda.'],
          instructionSections: const ['Deg', ''],
        ),
      ]),
    ]);

    await readThroughOffer(1);

    expect(vm.ocrText, contains('Deg:\nKnåda.\n\nGrädda.'));
  });
}
