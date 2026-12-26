import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/services/import/text_import_strategy.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/viewmodels/photo_import/photo_import_draft.dart';
import 'package:butlery/viewmodels/photo_import/draft_image_store_io.dart'
    as image_store;

import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/di/test_service_locator.dart';

/// BUT-910 — the photo-import draft must survive what kills the ViewModel
/// (nav-away disposes it) and die on what the user explicitly ends (clear,
/// post-save). These tests pin that contract end to end: codec shape, on-disk
/// image staging, and the VM persist → dispose → restore round-trip.
void main() {
  const recipeText = '''
Pannkakor
Ingredienser:
3 dl vetemjöl
2 ägg
Gör så här:
Vispa ihop smeten och stek i smör.''';

  group('PhotoImportDraft codec', () {
    test(
      'encode returns null when there is no OCR text — key gets removed',
      () {
        expect(
          encodePhotoImportDraft(const PhotoImportDraft(ocrText: '')),
          isNull,
        );
      },
    );

    test('round-trips text, image path and timestamp', () {
      const draft = PhotoImportDraft(
        ocrText: recipeText,
        imagePath: '/tmp/photo_import_draft.img.gz',
        savedAtMs: 1234567890,
      );
      final decoded = decodePhotoImportDraft(encodePhotoImportDraft(draft)!);
      expect(decoded!.ocrText, recipeText);
      expect(decoded.imagePath, draft.imagePath);
      expect(decoded.savedAtMs, draft.savedAtMs);
    });

    test('round-trips what the AI missed and the names it related', () {
      final draft = PhotoImportDraft(
        ocrText: recipeText,
        aiRecipes: PhotoAiRecipes(
          [RecipeFactory.build(title: 'Pannkakor')],
          droppedRecipeCount: 1,
          relatedNames: const ['Sylt'],
        ),
      );
      final ai = decodePhotoImportDraft(
        encodePhotoImportDraft(draft)!,
      )!.aiRecipes!;
      expect(ai.recipes.single.title, 'Pannkakor');
      expect(ai.droppedRecipeCount, 1);
      expect(ai.relatedNames, ['Sylt']);
    });

    for (final stored in ['{"recipes":[{}]}', '{"recipes":[]}']) {
      test('stored recipes $stored fall back to the text', () {
        final decoded = decodePhotoImportDraft(
          '{"ocrText":"Pannkakor","aiRecipes":$stored}',
        )!;
        expect(decoded.ocrText, 'Pannkakor');
        expect(decoded.aiRecipes, isNull);
      });
    }

    test('decode treats a blob without OCR text as no-draft', () {
      expect(decodePhotoImportDraft('{"imagePath":"/tmp/x"}'), isNull);
    });
  });

  group('draft image store (io)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('butlery_draft_test');
      image_store.debugDraftImageDirOverride = tempDir;
    });

    tearDown(() {
      image_store.debugDraftImageDirOverride = null;
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('stage → read round-trips the exact bytes through gzip', () async {
      final bytes = Uint8List.fromList(List.generate(4096, (i) => i % 251));
      final path = await image_store.stageDraftImage(bytes);
      expect(path, isNotNull);
      final restored = await image_store.readDraftImage(path);
      expect(restored, bytes);
    });

    test(
      'delete removes the staged file; read of a gone file is null',
      () async {
        final path = await image_store.stageDraftImage(
          Uint8List.fromList([1, 2, 3]),
        );
        await image_store.deleteDraftImage(path);
        expect(File(path!).existsSync(), isFalse);
        expect(await image_store.readDraftImage(path), isNull);
      },
    );
  });

  group('PhotoImportViewModel draft persistence', () {
    late Directory tempDir;
    late MockPersonalRecipeOperations mockPersonalOps;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await BaseUnitTest.setupUnit();
      registerFallbackValue(RecipeFactory.build());
    });

    setUp(() {
      // The VM constructor fires OCR-service init, which reads
      // SharedPreferences via OCRUsageTracker — mock it so the
      // fire-and-forget init doesn't throw. Fresh values per test also
      // isolate the draft key between tests.
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      tempDir = Directory.systemTemp.createTempSync('butlery_draft_vm_test');
      image_store.debugDraftImageDirOverride = tempDir;
      mockPersonalOps = MockPersonalRecipeOperations();
      when(
        () => mockPersonalOps.addUnifiedRecipe(any()),
      ).thenAnswer((_) async => RecipeOperationResult.success('Added'));
    });

    tearDown(() async {
      image_store.debugDraftImageDirOverride = null;
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    PhotoImportViewModel makeVm() => PhotoImportViewModel(
      // Real ImportManager (single TextImportStrategy) so restoreDraft's
      // re-parse exercises the actual parser, not a DI mock.
      importManager: ImportManager.withStrategies(
        mockPersonalOps,
        [TextImportStrategy()],
      ),
    );

    test('draft survives VM disposal and restores image + text + parse '
        'into a fresh VM (the nav-away rescue)', () async {
      final bytes = Uint8List.fromList(List.generate(512, (i) => i % 7));
      final vm1 = makeVm();
      await vm1.persistPhotoDraft(imageBytes: bytes, ocrText: recipeText);
      vm1.dispose();

      final vm2 = makeVm();
      expect(await vm2.restoreDraft(), isTrue);
      expect(vm2.ocrText, recipeText);
      expect(vm2.imageBytes, bytes);
      // The re-parse repopulated the recipe state the user saw before nav
      // (title fidelity is the parser's own test suite's job).
      expect(vm2.parsedRecipe, isNotNull);
      vm2.dispose();
    });

    test('a VM with draft persistence off writes nothing and leaves an '
        'ordinary import\'s draft untouched', () async {
      final bytes = Uint8List.fromList([1, 2, 3]);
      final ordinary = makeVm();
      await ordinary.persistPhotoDraft(imageBytes: bytes, ocrText: recipeText);
      ordinary.dispose();

      final part = makeVm()..disableDraftPersistence();
      await part.persistPhotoDraft(
        imageBytes: Uint8List.fromList([9, 9]),
        ocrText: 'Vaniljkräm\n2 äggulor',
      );
      expect(await part.loadPersistedDraft(), isNull);
      await part.discardPersistedDraft();
      part.dispose();

      final later = makeVm();
      final draft = await later.loadPersistedDraft();
      expect(draft?.ocrText, recipeText);
      expect(File(draft!.imagePath!).existsSync(), isTrue);
      later.dispose();
    });

    test(
      'clearPhoto (explicit user clear) discards draft and staged image',
      () async {
        final vm = makeVm();
        await vm.persistPhotoDraft(
          imageBytes: Uint8List.fromList([9, 9, 9]),
          ocrText: recipeText,
        );
        final staged = (await vm.loadPersistedDraft())!.imagePath;
        expect(File(staged!).existsSync(), isTrue);

        vm.clearPhoto();

        // `clearPhoto` fires the discard unawaited, and that discard awaits
        // real file and prefs I/O in sequence. A bare `pumpEventQueue()` is 20 microtask pumps, which
        // does not bound real file I/O — under a multi-directory batch's disk
        // contention it loses the race, and this test went red once in three
        // such runs on 2026-08-07 while passing alone every time.
        //
        // Polled rather than pumped, with a ceiling. This still reddens if the
        // discard never runs (the failure the test exists for); it only stops
        // reddening when the discard is merely SLOW. The wait cannot move into
        // production: `clearPhoto` is called from a UI handler and the draft
        // mixin's own doc keeps the discard fire-and-forget on purpose.
        //
        // `Stopwatch`, deliberately: `scripts/check_test_real_time.sh` forbids
        // wall-clock reads in new unit tests, and neither `flutter analyze` nor
        // a green run reports one — it fails at the commit hook and in CI.
        // The guard matches the forbidden call TEXTUALLY, so it fires on a
        // comment that merely names it; that is why this sentence does not.
        //
        // Polled on the LAST step of the discard (clearing prefs), not the
        // file: waiting for the file to vanish leaves the prefs half
        // unbounded and just moves the same flake one step later.
        final sw = Stopwatch()..start();
        while ((await vm.loadPersistedDraft()) != null &&
            sw.elapsed < const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }

        expect(await vm.loadPersistedDraft(), isNull);
        expect(File(staged).existsSync(), isFalse);
        vm.dispose();
      },
    );

    test('discard by another account still removes the staged image', () async {
      var owner = 'alice';
      PhotoImportViewModel vmFor() => PhotoImportViewModel(
        importManager: ImportManager.withStrategies(
          mockPersonalOps,
          [TextImportStrategy()],
        ),
        draftManager: AutoSaveManager<PhotoImportDraft>(
          storageKey: 'photo_import_draft_v1',
          encode: encodePhotoImportDraft,
          decode: decodePhotoImportDraft,
          ownerIdProvider: () => owner,
        ),
      );

      final vm1 = vmFor();
      await vm1.persistPhotoDraft(
        imageBytes: Uint8List.fromList([4, 5, 6]),
        ocrText: recipeText,
      );
      final staged = (await vm1.loadPersistedDraft())!.imagePath;
      expect(File(staged!).existsSync(), isTrue);
      vm1.dispose();

      owner = 'bob';
      final vm2 = vmFor();
      await vm2.discardPersistedDraft();

      expect(File(staged).existsSync(), isFalse);
      vm2.dispose();
    });

    test('restoreDraft returns false when nothing was persisted', () async {
      final vm = makeVm();
      expect(await vm.restoreDraft(), isFalse);
      expect(vm.hasOcrResult, isFalse);
      vm.dispose();
    });

    test('restoreDraft degrades to text-only when the OS purged the staged '
        'image', () async {
      final vm1 = makeVm();
      await vm1.persistPhotoDraft(
        imageBytes: Uint8List.fromList([1, 2, 3]),
        ocrText: recipeText,
      );
      final staged = (await vm1.loadPersistedDraft())!.imagePath;
      File(staged!).deleteSync();
      vm1.dispose();

      final vm2 = makeVm();
      expect(await vm2.restoreDraft(), isTrue);
      expect(vm2.ocrText, recipeText);
      expect(vm2.imageBytes, isNull);
      vm2.dispose();
    });
  });
}
