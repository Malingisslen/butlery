/// Intent-driven unit tests for [BackupService] — Batch 13 of Intent-Test Sprint.
///
/// Behaviours covered:
/// - exportToFile guards on empty recipe list before touching the file system
/// - exportToFile fails gracefully when Firebase auth is not initialised
///   (production never throws to the caller)
/// - importFromFile returns ImportResult.cancelled() when user dismisses picker
/// - importFromFile rejects null-bytes file, foreign-JSON envelopes, and
///   accepts both 'butlery_backup' (current) and 'butlery_export' (legacy) envelopes
/// - Duplicate detection is case-insensitive on recipe title and dedup-snapshot is
///   re-read from the service on every iteration (so live-updates affect import flow)
/// - Round-trip integrity: a recipe exported via toJson and re-read via
///   Recipe.fromJson preserves title, description, portions, timeMinutes,
///   rating, ingredients, instructions, imageUrls, personalTagIds, mealType
/// - Partial failure isolation: a malformed recipe mid-list does NOT roll back
///   already-imported recipes (NO transactional rollback — bug if it ever
///   silently appears)
/// - the original link and author survive; the "Importerat från säkerhetskopia"
///   label stands in only for a recipe without a source (BUT-2599)
/// - exportDate is parsed from the backup envelope into ImportResult.exportDate
/// - BUT-1137 FIXED: export now writes BOTH `user_id` and `user_email`,
///   importer reads `user_email`; the round-trip preserves the address.
///   Pinned by `exportEmail round-trips from user_email field (BUT-1137)`.
///   Legacy backups (pre-1137) without `user_email` are tolerated.
library;

import 'dart:convert';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'dart:typed_data';
import 'dart:io';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/recipe/heirloom_metadata.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/services/backup_service.dart';
import 'package:butlery/services/unified/types/recipe_types.dart'
    show RecipeOperationResult;
import 'package:clock/clock.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

/// Programmable FilePicker platform that lets a test answer the next
/// `FilePicker.pickFile(...)` call with cancellation, an error, a payload of
/// raw bytes, or a payload missing bytes.
class _FakeFilePickerPlatform extends FilePickerPlatform {
  PlatformFile? _next;
  Object? _throws;

  void respondWithCancellation() {
    _next = null;
    _throws = null;
  }

  void respondWithBytes(Uint8List bytes, {String name = 'backup.json'}) {
    _next = MockPlatformFile(name: name, bytes: bytes);
    _throws = null;
  }

  void respondWithNullBytes({String name = 'backup.json'}) {
    _next = MockPlatformFile(name: name, bytes: null);
    _throws = null;
  }

  void respondWithThrow(Object error) {
    _throws = error;
    _next = null;
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (_throws != null) throw _throws!;
    return _next;
  }
}

/// Builds the current-format envelope (matches what `exportToFile()` would
/// emit so import tests round-trip what export produces).
///
/// BUT-1137: exporter now writes BOTH `user_id` and `user_email`, so the
/// canonical test envelope mirrors that. Tests that want to simulate a
/// legacy backup (pre-1137) can pass `omitUserEmail: true`.
Map<String, dynamic> _backupEnvelope({
  required List<Recipe> recipes,
  String? exportedAt,
  String? userEmail,
  String version = '1.0',
  bool omitUserEmail = false,
}) {
  final resolvedEmail = userEmail ?? 'exporter@example.com';
  return {
    'butlery_backup': {
      'version': version,
      'exported_at': exportedAt ?? clock.now().toIso8601String(),
      'user_id': 'exporter-uid',
      if (!omitUserEmail) 'user_email': resolvedEmail,
      'recipe_count': recipes.length,
      'recipes': recipes.map((r) => r.toJson()).toList(),
    },
  };
}

Uint8List _utf8Bytes(Map<String, dynamic> json) {
  return Uint8List.fromList(utf8.encode(jsonEncode(json)));
}

void main() {
  late BackupService service;
  late Map<String, String>? tagNames;
  Object? tagsFailure;
  late int timesAskedForTags;
  late MockUnifiedRecipeService mockRecipeService;
  late MockFirebaseAuthRepository mockAuthRepo;
  late MockPersonalRecipeOperations mockPersonalOps;
  late _FakeFilePickerPlatform fakeFilePicker;
  late FilePickerPlatform originalFilePickerPlatform;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(<String>[]);
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());

    mockRecipeService = MockUnifiedRecipeService();
    mockAuthRepo = MockFirebaseAuthRepository();
    mockPersonalOps = MockPersonalRecipeOperations();

    mockAuthRepo.setAuthState(
      user: MockFactory.createMockUser(
        uid: 'test-uid',
        email: 'test@example.com',
      ),
      userId: 'test-uid',
    );
    mockRecipeService.setRecipeState(
      recipes: [],
      personalOperations: mockPersonalOps,
    );

    TestServiceLocator.registerMock<FirebaseAuthRepository>(mockAuthRepo);

    // Default: the save succeeds.
    when(
      () => mockPersonalOps.addUnifiedRecipe(any()),
    ).thenAnswer((_) async => RecipeOperationResult.success());

    // Swap the file_picker platform with a programmable fake so tests can
    // drive the picker without a real native channel.
    originalFilePickerPlatform = FilePickerPlatform.instance;
    fakeFilePicker = _FakeFilePickerPlatform();
    FilePickerPlatform.instance = fakeFilePicker;

    tagNames = null;
    tagsFailure = null;
    timesAskedForTags = 0;
    service = BackupService(
      recipeService: () => mockRecipeService,
      tagNames: () async {
        timesAskedForTags++;
        if (tagsFailure case final failure?) throw failure;
        return tagNames;
      },
    );
  });

  tearDown(() async {
    FilePickerPlatform.instance = originalFilePickerPlatform;
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  group('exportToFile — guards before touching the file system', () {
    /// Empty recipe list short-circuits with the Swedish "no recipes" message
    /// and never tries to allocate a file path or Firebase auth — proves the
    /// early-return is in front of the platform branch.
    test(
      'returns localized error when recipe service has no recipes',
      () async {
        mockRecipeService.setRecipeState(recipes: []);

        final result = await service.exportToFile();

        expect(result.success, isFalse);
        expect(result.message, equals('Inga recept att exportera'));
        expect(result.filePath, isNull);
        expect(result.recipeCount, isNull);
      },
    );

    /// Production constructs `FirebaseAuthRepository()` directly inside
    /// exportToFile. In a unit-test context Firebase isn't initialised, so
    /// the constructor throws — but the outer try/catch must convert that
    /// into a [BackupResult.error], NOT propagate. Pins "export never throws
    /// to caller" so a future refactor that drops the try/catch is caught.
    test(
      'returns BackupResult.error instead of throwing on Firebase failure',
      () async {
        mockRecipeService.setRecipeState(
          recipes: RecipeFactory.buildList(count: 2),
        );

        final result = await service.exportToFile();

        // The exception is logged, never put in the message.
        expect(result.success, isFalse);
        expect(result.filePath, isNull);
        expect(result.unexpected, isTrue);
        expect(result.message, equals('Säkerhetskopian kunde inte sparas.'));
      },
    );
  });

  group('importFromFile — file-picker boundary conditions', () {
    /// User dismisses the picker → ImportResult.cancelled() with cancelled=true
    /// and success=false. NOT an error result — must be distinguishable so
    /// the UI can show a no-op snackbar vs an error banner.
    test('returns cancelled (not error) when user dismisses picker', () async {
      fakeFilePicker.respondWithCancellation();

      final result = await service.importFromFile();

      expect(result.cancelled, isTrue);
      expect(result.success, isFalse);
      expect(
        result.errorMessage,
        isNull,
        reason: 'cancellation is not an error',
      );
    });

    /// PlatformFile arrived but with null bytes (e.g. cloud-provider import
    /// that didn't materialise) → must not crash, must return a readable
    /// error to the user.
    test('returns error (not crash) when picked file has null bytes', () async {
      fakeFilePicker.respondWithNullBytes();

      final result = await service.importFromFile();

      expect(result.success, isFalse);
      expect(result.cancelled, isFalse);
      expect(result.errorMessage, equals('Kunde inte läsa filen'));
    });

    /// File-picker itself throws (permission denied, etc.) — outer try/catch
    /// must turn it into an "unexpected" result, not propagate, and the
    /// exception text must not reach the message the user sees
    /// (content-style-guide.md:94).
    test('wraps unexpected file-picker exception without its text', () async {
      fakeFilePicker.respondWithThrow(StateError('disk on fire'));

      final result = await service.importFromFile();

      expect(result.success, isFalse);
      expect(result.unexpected, isTrue);
      expect(
        result.errorMessage,
        equals('Säkerhetskopian kunde inte läsas in.'),
      );
      expect(result.errorMessage, isNot(contains('disk on fire')));
    });
  });

  group('importFromFile — envelope validation', () {
    /// Foreign JSON top-level (no `butlery_backup` AND no `butlery_export`)
    /// → reject with "Filen är ingen säkerhetskopia från Butlery". Pins the "we only import our own
    /// format" contract.
    test(
      'rejects JSON missing both butlery_backup and butlery_export keys',
      () async {
        final foreign = {
          'some_other_app': {'recipes': []},
        };
        fakeFilePicker.respondWithBytes(_utf8Bytes(foreign));

        final result = await service.importFromFile();

        expect(result.success, isFalse);
        expect(
          result.errorMessage,
          contains('Filen är ingen säkerhetskopia från Butlery'),
        );
      },
    );

    /// Backward-compat: the legacy `butlery_export` wrapper must still be
    /// accepted (users running the old build shipped backups with that key).
    /// Bug if a future refactor removes the OR branch silently.
    test(
      'accepts legacy butlery_export envelope as equivalent to butlery_backup',
      () async {
        final legacy = {
          'butlery_export': {
            'version': '0.9',
            'exported_at': DateTime(2024, 6, 1).toIso8601String(),
            'recipes': [RecipeFactory.build(title: 'Legacy Pasta').toJson()],
          },
        };
        fakeFilePicker.respondWithBytes(_utf8Bytes(legacy));

        final result = await service.importFromFile();

        expect(result.totalRecipes, equals(1));
        expect(result.successCount, equals(1));
        expect(result.exportDate, equals(DateTime(2024, 6, 1)));
      },
    );

    /// Current `butlery_backup` envelope succeeds (sanity for the
    /// happy-path branch that does the work).
    test(
      'accepts current butlery_backup envelope and counts successes',
      () async {
        final recipes = RecipeFactory.buildList(
          count: 3,
          titlePrefix: 'Unique',
        );
        fakeFilePicker.respondWithBytes(
          _utf8Bytes(
            _backupEnvelope(
              recipes: recipes,
              exportedAt: DateTime(2025, 1, 15).toIso8601String(),
            ),
          ),
        );

        final result = await service.importFromFile();

        expect(result.totalRecipes, equals(3));
        expect(result.successCount, equals(3));
        expect(result.skipCount, equals(0));
        expect(result.exportDate, equals(DateTime(2025, 1, 15)));
      },
    );
  });

  group('importFromFile — duplicate detection contract', () {
    /// Duplicate detection compares titles lowercased. "PASTA carbonara"
    /// in the backup must collide with "Pasta Carbonara" already in the
    /// library — pin case-insensitivity so a "ToLower" removal breaks the test.
    test('detects duplicates by case-insensitive title match', () async {
      final existing = RecipeFactory.build(title: 'Pasta Carbonara');
      mockRecipeService.setRecipeState(
        recipes: [existing],
        personalOperations: mockPersonalOps,
      );

      final incoming = RecipeFactory.build(title: 'PASTA CARBONARA');
      fakeFilePicker.respondWithBytes(
        _utf8Bytes(_backupEnvelope(recipes: [incoming])),
      );

      final result = await service.importFromFile();

      expect(result.totalRecipes, equals(1));
      expect(result.successCount, equals(0));
      expect(result.skipCount, equals(1));
      expect(result.skippedTitles, equals(['PASTA CARBONARA']));
      verifyNever(
        () => mockPersonalOps.addUnifiedRecipe(any()),
      );
    });

    /// An owner copy shares its name with the recipe it was copied from, so
    /// the title alone must not make it a duplicate, and the import has to
    /// store it through the path that keeps the flag.
    test('imports an owner copy beside its original, flag kept', () async {
      final original = RecipeFactory.build(title: 'Pasta Carbonara');
      mockRecipeService.setRecipeState(
        recipes: [original],
        personalOperations: mockPersonalOps,
      );
      when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
        (_) async => RecipeOperationResult.success(),
      );
      final copy = RecipeFactory.build(
        title: 'Pasta Carbonara',
      ).copyWith(isOwnerCopy: true);
      fakeFilePicker.respondWithBytes(
        _utf8Bytes(_backupEnvelope(recipes: [copy])),
      );

      final result = await service.importFromFile();

      expect(result.successCount, equals(1));
      expect(result.skipCount, equals(0));
      final stored =
          verify(
                () => mockPersonalOps.addUnifiedRecipe(captureAny()),
              ).captured.single
              as Recipe;
      expect(stored.title, 'Pasta Carbonara');
      expect(stored.isOwnerCopy, isTrue);
    });

    test('a restored recipe keeps what it makes', () async {
      mockRecipeService.setRecipeState(
        recipes: [],
        personalOperations: mockPersonalOps,
      );
      final buns = RecipeFactory.build(
        title: 'Kanelbullar',
      ).copyWith(portions: null, yieldText: '20 bullar');
      fakeFilePicker.respondWithBytes(
        _utf8Bytes(_backupEnvelope(recipes: [buns])),
      );

      await service.importFromFile();

      final stored =
          verify(
                () => mockPersonalOps.addUnifiedRecipe(captureAny()),
              ).captured.single
              as Recipe;
      expect(stored.yieldText, '20 bullar');
    });

    test(
      'a restored owner copy keeps a missing part and its step headings',
      () async {
        mockRecipeService.setRecipeState(
          recipes: [],
          personalOperations: mockPersonalOps,
        );
        when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
          (_) async => RecipeOperationResult.success(),
        );
        final dish =
            RecipeFactory.build(
              title: 'Dillkött',
              instructions: ['Koka köttet', 'Rör ihop sås'],
            ).copyWith(
              isOwnerCopy: true,
              instructionSections: ['', 'Dillsås'],
              embeddedParts: const [
                EmbeddedPart(
                  heading: 'Dillsås',
                  sourceTitle: 'Dillsås',
                  status: EmbeddedPartStatus.missing,
                ),
              ],
            );
        fakeFilePicker.respondWithBytes(
          _utf8Bytes(_backupEnvelope(recipes: [dish])),
        );

        await service.importFromFile();

        final stored =
            verify(
                  () => mockPersonalOps.addUnifiedRecipe(captureAny()),
                ).captured.single
                as Recipe;
        expect(stored.core.instructionSections, ['', 'Dillsås']);
        expect(stored.hasMissingParts, isTrue);
      },
    );

    test(
      'a restored ordinary dish keeps a missing part and its step headings',
      () async {
        mockRecipeService.setRecipeState(
          recipes: [],
          personalOperations: mockPersonalOps,
        );
        when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
          (_) async => RecipeOperationResult.success(),
        );
        final dish =
            RecipeFactory.build(
              title: 'Dillkött',
              instructions: ['Koka köttet', 'Rör ihop sås'],
            ).copyWith(
              instructionSections: ['', 'Dillsås'],
              embeddedParts: const [
                EmbeddedPart(
                  heading: 'Dillsås',
                  sourceTitle: 'Dillsås',
                  status: EmbeddedPartStatus.missing,
                ),
              ],
            );
        fakeFilePicker.respondWithBytes(
          _utf8Bytes(_backupEnvelope(recipes: [dish])),
        );

        await service.importFromFile();

        final stored =
            verify(
                  () => mockPersonalOps.addUnifiedRecipe(captureAny()),
                ).captured.single
                as Recipe;
        expect(stored.isOwnerCopy, isFalse);
        expect(stored.core.instructionSections, ['', 'Dillsås']);
        expect(stored.hasMissingParts, isTrue);
      },
    );

    test(
      'an owner copy the service refuses is reported, not counted',
      () async {
        when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
          (_) async => RecipeOperationResult.failure('refused'),
        );
        final copy = RecipeFactory.build(
          title: 'Pasta Carbonara',
        ).copyWith(isOwnerCopy: true);
        fakeFilePicker.respondWithBytes(
          _utf8Bytes(_backupEnvelope(recipes: [copy])),
        );

        final result = await service.importFromFile();

        expect(result.successCount, equals(0));
        expect(result.skipCount, equals(1));
        expect(result.errors, equals(['Pasta Carbonara']));
      },
    );

    /// Empty existing library + N unique titles in backup → all imported.
    /// Pins the happy path of the dedup branch (no false-positive collisions).
    test('imports all when no titles collide with existing library', () async {
      final recipes = [
        RecipeFactory.build(title: 'Köttbullar'),
        RecipeFactory.build(title: 'Janssons frestelse'),
      ];
      fakeFilePicker.respondWithBytes(
        _utf8Bytes(_backupEnvelope(recipes: recipes)),
      );

      final result = await service.importFromFile();

      expect(result.successCount, equals(2));
      expect(result.skipCount, equals(0));
    });
  });

  group('importFromFile — partial-failure isolation', () {
    /// Recipe 2-of-3 has malformed JSON shape. Production logs the error,
    /// adds it to `errors`, increments skipCount, and CONTINUES with the
    /// rest. Recipes 1 and 3 must still be imported. Pins "no
    /// transactional rollback" — a future refactor that decides "all-or-
    /// nothing" would break this test, which forces an explicit decision.
    test(
      'continues importing remaining recipes when one is malformed',
      () async {
        final good1 = RecipeFactory.build(title: 'Good One').toJson();
        // Malformed: `core` is non-Map; RecipeCore.fromJson cast will throw.
        final bad = {'core': 'not-a-map', 'type': 0};
        final good2 = RecipeFactory.build(title: 'Good Two').toJson();

        final envelope = {
          'butlery_backup': {
            'version': '1.0',
            'exported_at': DateTime(2025, 5, 1).toIso8601String(),
            'recipes': [good1, bad, good2],
          },
        };
        fakeFilePicker.respondWithBytes(_utf8Bytes(envelope));

        final result = await service.importFromFile();

        expect(result.totalRecipes, equals(3));
        expect(
          result.successCount,
          equals(2),
          reason:
              'good recipes either side of the malformed entry must still '
              'be imported (no rollback)',
        );
        expect(result.skipCount, equals(1));
        expect(result.errors.length, equals(1));
        expect(
          result.errors.first,
          contains('Okänt recept'),
          reason:
              'malformed entry without a `title` field uses the localised '
              'fallback label',
        );
      },
    );

    /// One of the saves throws (Firestore quota, network…).
    /// The exception must be captured per-recipe and NOT abort the import
    /// loop — pin per-recipe error isolation at the repository boundary.
    ///
    /// BUT-1139 fix: the error message now sources the recipe title from
    /// `core.title` (current nested shape) with a fallback to top-level
    /// `title`, so users importing a 200-recipe backup see WHICH recipe
    /// failed instead of N identical "Okänt recept" lines.
    test('isolates per-recipe repository failures into errors list', () async {
      final recipes = [
        RecipeFactory.build(title: 'Will Succeed'),
        RecipeFactory.build(title: 'Will Fail'),
      ];

      when(
        () => mockPersonalOps.addUnifiedRecipe(
          any(that: isA<Recipe>().having((r) => r.title, 'title', 'Will Fail')),
        ),
      ).thenThrow(StateError('quota exceeded'));

      fakeFilePicker.respondWithBytes(
        _utf8Bytes(_backupEnvelope(recipes: recipes)),
      );

      final result = await service.importFromFile();

      expect(result.successCount, equals(1));
      expect(result.skipCount, equals(1));
      expect(result.errors.length, equals(1));
      expect(
        result.errors.first,
        isNot(contains('quota exceeded')),
        reason:
            'the raw exception goes to the log, not to the user-facing list',
      );
      expect(result.errors.first, isNot(contains('StateError')));
      expect(result.errors, equals(['Will Fail']));
      // BUT-1139: error message now contains the REAL recipe title
      // (sourced from core.title) so users know which entry failed.
      expect(
        result.errors.first,
        contains('Will Fail'),
        reason:
            'BUT-1139 fix: per-recipe error label resolves via '
            'core.title (nested) instead of top-level title',
      );
      expect(
        result.errors.first,
        isNot(contains('Okänt recept')),
        reason: 'fallback label must NOT win when a real title is available',
      );
    });
  });

  group('importFromFile — the save is refused', () {
    test('a refused save counts as failed, not as restored', () async {
      final recipes = [
        RecipeFactory.build(title: 'Saved'),
        RecipeFactory.build(title: 'Not Saved'),
      ];

      when(
        () => mockPersonalOps.addUnifiedRecipe(
          any(that: isA<Recipe>().having((r) => r.title, 'title', 'Not Saved')),
        ),
      ).thenAnswer((_) async => RecipeOperationResult.failure('refused'));

      fakeFilePicker.respondWithBytes(
        _utf8Bytes(_backupEnvelope(recipes: recipes)),
      );

      final result = await service.importFromFile();

      expect(result.successCount, equals(1));
      expect(result.failedCount, equals(1));
      expect(result.errors, equals(['Not Saved']));
    });
  });

  group('importFromFile — round-trip integrity', () {
    Future<Recipe> restore(Recipe source, {DateTime? at}) async {
      fakeFilePicker.respondWithBytes(
        _utf8Bytes(_backupEnvelope(recipes: [source])),
      );
      await withClock(
        Clock.fixed(at ?? DateTime(2025, 3, 15)),
        service.importFromFile,
      );
      return verify(
            () => mockPersonalOps.addUnifiedRecipe(captureAny()),
          ).captured.single
          as Recipe;
    }

    /// The dish content goes out through toJson and comes back whole: a field
    /// left out here is lost to the user for good.
    test('the whole dish survives an export and a restore', () async {
      final source = Recipe(
        core: RecipeCore(
          id: 'old-id',
          title: 'Köttbullar med potatismos',
          description: 'Klassiska svenska köttbullar',
          ingredients: ['500 g köttfärs', '1 dl ströbröd'],
          structuredIngredients: const [
            RecipeIngredient(
              amount: 500,
              unit: 'g',
              name: 'köttfärs',
              raw: '500 g köttfärs',
              section: 'Färs',
            ),
            RecipeIngredient(
              amount: 1,
              unit: 'dl',
              name: 'ströbröd',
              raw: '1 dl ströbröd',
            ),
          ],
          instructions: ['Stek', 'Servera'],
          imageUrls: ['https://example.com/a.jpg', 'https://example.com/b.jpg'],
          mealType: 'Middag',
          portions: 6,
          timeMinutes: 45,
          prepTimeMinutes: 15,
          cookTimeMinutes: 30,
          cuisine: 'Svensk',
          difficulty: 'Lätt',
          rating: 4.8,
          personalTagIds: ['svensk', 'middag'],
          createdBy: 'exporter-uid',
        ),
        type: RecipeType.personal,
      );

      final core = (await restore(source)).core;

      expect(core.title, 'Köttbullar med potatismos');
      expect(core.description, 'Klassiska svenska köttbullar');
      expect(core.ingredients, ['500 g köttfärs', '1 dl ströbröd']);
      expect(core.structuredIngredients!.first.section, 'Färs');
      expect(core.structuredIngredients!.first.amount, 500);
      expect(core.instructions, ['Stek', 'Servera']);
      expect(core.imageUrls, [
        'https://example.com/a.jpg',
        'https://example.com/b.jpg',
      ]);
      expect(core.mealType, 'Middag');
      expect(core.portions, 6);
      expect(core.timeMinutes, 45);
      expect(core.prepTimeMinutes, 15);
      expect(core.cookTimeMinutes, 30);
      expect(core.cuisine, 'Svensk');
      expect(core.difficulty, 'Lätt');
      expect(core.rating, 4.8);
      expect(core.personalTagIds, ['svensk', 'middag']);
    });

    /// BUT-2599: the restore label used to overwrite the original's link.
    test('the original link and author survive a restore', () async {
      final restored = await restore(
        RecipeFactory.build(
          title: 'Original Source',
          sourceUrl: 'https://example.com/original',
        ).copyWith(sourceAuthor: 'Anna Källström'),
      );

      expect(restored.sourceUrl, 'https://example.com/original');
      expect(restored.sourceAuthor, 'Anna Källström');
    });

    for (final (name, url) in [('no', null), ('a blank', '  ')]) {
      test('a recipe with $name source says it came from a backup', () async {
        final restored = await restore(
          RecipeFactory.build(title: 'Mormors').copyWith(sourceUrl: url),
        );

        expect(
          restored.sourceUrl,
          'Importerat från säkerhetskopia 15 mars 2025',
        );
      });
    }

    test('a restore brings back no verdict, public flag or counter', () async {
      final restored = await restore(
        RecipeFactory.build(title: 'Synlig').copyWith(
          isPublic: true,
          showOnProfile: true,
          cookCount: 7,
          relatedRecipeIds: ['another-recipe'],
          tagResult: TagResult.pending(),
          tagOverrides: TagOverrides(
            allergenOverrides: {'gluten': TriState.free},
          ),
        ),
      );

      expect(restored.core.isPublic, isFalse);
      expect(restored.core.showOnProfile, isFalse);
      expect(restored.core.cookCount, isNull);
      expect(restored.core.relatedRecipeIds, isNull);
      expect(restored.core.tagResult, isNull);
      expect(restored.core.tagOverrides, isNull);
    });

    /// The scan's file belongs to the old recipe and goes when that one does.
    test('a restore does not bring back the heirloom scan', () async {
      final source = RecipeFactory.build(title: 'Farmors').copyWith(
        heirloom: HeirloomMetadata(
          sourceImageUrl: 'https://example.com/lapp.jpg',
          writerName: 'Farmor Elsa',
          addedAt: DateTime(2025),
          addedByUserId: 'exporter-uid',
        ),
      );
      expect(
        Recipe.fromJson(source.toJson()).core.heirloom,
        isNotNull,
        reason: 'premise: the backup file does hold it',
      );

      expect((await restore(source)).core.heirloom, isNull);
    });

    test("the exporter's own recipe is saved as the user's own, another "
        "person's keeps its creator for the save to strip", () async {
      final own = await restore(
        RecipeFactory.build(title: 'Egen', createdBy: 'exporter-uid'),
      );
      expect(own.createdBy, isEmpty);

      final foreign = await restore(
        RecipeFactory.build(title: 'Delad', createdBy: 'alice-uid'),
      );
      expect(foreign.createdBy, 'alice-uid');
    });

    test("own tag names come back, another person's stay behind", () async {
      Recipe tagged(String title, String creator) =>
          RecipeFactory.build(title: title, createdBy: creator).copyWith(
            personalTagIds: ['tag-1'],
            personalTags: [
              RecipePersonalTag.manual(tagId: 'tag-1', name: 'Till mamma'),
            ],
          );

      final own = await restore(tagged('Egen', 'exporter-uid'));
      expect(own.core.personalTags!.single.name, 'Till mamma');

      final foreign = await restore(tagged('Delad', 'alice-uid'));
      expect(foreign.core.personalTags, isNull);
    });
  });

  group('importFromFile — tags changed since the backup (BUT-2715)', () {
    Recipe tagged(String title) =>
        RecipeFactory.build(title: title, createdBy: 'exporter-uid').copyWith(
          personalTagIds: ['gone', 'renamed'],
          personalTags: [
            RecipePersonalTag.manual(tagId: 'gone', name: 'Borta'),
            RecipePersonalTag.manual(tagId: 'renamed', name: 'Gammalt'),
          ],
        );

    Future<List<Recipe>> restored(List<Recipe> recipes) async {
      fakeFilePicker.respondWithBytes(
        _utf8Bytes(_backupEnvelope(recipes: recipes)),
      );
      await service.importFromFile();
      return verify(
        () => mockPersonalOps.addUnifiedRecipe(captureAny()),
      ).captured.cast<Recipe>();
    }

    test('a deleted tag stays gone, a renamed one has its new name, and the '
        'tags are read once', () async {
      tagNames = {'renamed': 'Nytt'};

      final saved = await restored([tagged('A'), tagged('B')]);

      expect(saved, hasLength(2));
      for (final recipe in saved) {
        expect(recipe.core.personalTagIds, ['renamed']);
        expect(recipe.core.personalTags!.single.name, 'Nytt');
      }
      expect(timesAskedForTags, 1);
    });

    test('with no answer the tags stay as the file has them', () async {
      final saved = await restored([tagged('A')]);

      expect(saved.single.core.personalTagIds, ['gone', 'renamed']);
      expect(saved.single.core.personalTags!.map((t) => t.name), [
        'Borta',
        'Gammalt',
      ]);
    });

    test('a failed read is no answer: every recipe comes in with its tags, '
        'and it is not asked again', () async {
      tagsFailure = StateError('not signed in');

      final saved = await restored([tagged('A'), tagged('B')]);

      expect(saved, hasLength(2));
      for (final recipe in saved) {
        expect(recipe.core.personalTagIds, ['gone', 'renamed']);
      }
      expect(timesAskedForTags, 1);
    });

    test('a file without tags does not read them', () async {
      await restored([
        RecipeFactory.build(title: 'A').copyWith(personalTagIds: null),
      ]);
      expect(timesAskedForTags, 0);
    });
  });

  group('importFromFile — metadata parsing', () {
    /// `exported_at` ISO8601 must round-trip into ImportResult.exportDate.
    /// Pins the export-timestamp contract so a UI showing "exporterad 14
    /// januari 2025" stays accurate.
    test('parses exported_at ISO8601 into ImportResult.exportDate', () async {
      final envelope = _backupEnvelope(
        recipes: [RecipeFactory.build()],
        exportedAt: DateTime.utc(2025, 1, 14, 10, 30).toIso8601String(),
      );
      fakeFilePicker.respondWithBytes(_utf8Bytes(envelope));

      final result = await service.importFromFile();

      expect(result.exportDate, isNotNull);
      expect(
        result.exportDate!.toUtc(),
        equals(DateTime.utc(2025, 1, 14, 10, 30)),
      );
    });

    /// BUT-1137 FIXED: exporter now writes BOTH `user_id` and `user_email`,
    /// so a backup made by the current exporter round-trips its email
    /// through `ImportResult.exportEmail`. Pre-fix the exporter only wrote
    /// `user_id` while the importer only read `user_email`, so the field
    /// was always null on round-trip — making the "exporterad av <email>"
    /// UI permanently blank.
    test('exportEmail round-trips from user_email field (BUT-1137)', () async {
      final withEmail = _backupEnvelope(
        recipes: [RecipeFactory.build()],
        userEmail: 'alice@example.com',
      );
      fakeFilePicker.respondWithBytes(_utf8Bytes(withEmail));
      final withEmailResult = await service.importFromFile();
      expect(withEmailResult.exportEmail, equals('alice@example.com'));

      // Reset fake for second call.
      mockRecipeService.setRecipeState(
        recipes: [],
        personalOperations: mockPersonalOps,
      );
      // Default envelope mirrors what the post-1137 exporter emits
      // (includes user_email). The round-trip must surface that email.
      final envelopeAsExporterEmits = _backupEnvelope(
        recipes: [RecipeFactory.build(title: 'Different Title')],
      );
      fakeFilePicker.respondWithBytes(_utf8Bytes(envelopeAsExporterEmits));
      final fromRealExporterResult = await service.importFromFile();

      expect(
        fromRealExporterResult.exportEmail,
        equals('exporter@example.com'),
        reason:
            'BUT-1137: post-fix exporter writes user_email, importer '
            'reads it — round-trip preserves the address',
      );
    });

    /// Backward compatibility sentinel: legacy backups produced BEFORE
    /// BUT-1137 omitted `user_email`. The importer must still tolerate
    /// the missing field (exportEmail goes to null, not a crash).
    test('exportEmail tolerates legacy backups missing user_email', () async {
      final legacyEnvelope = _backupEnvelope(
        recipes: [RecipeFactory.build(title: 'Legacy backup')],
        omitUserEmail: true,
      );
      fakeFilePicker.respondWithBytes(_utf8Bytes(legacyEnvelope));

      final result = await service.importFromFile();

      expect(
        result.exportEmail,
        isNull,
        reason: 'pre-1137 backups had no user_email — import must not crash',
      );
    });

    /// Empty `recipes` array is structurally valid (a backup with zero
    /// recipes) — must not crash, returns totals all zero. Pins
    /// "empty list != malformed file".
    test(
      'handles backup with empty recipes list as zero-success import',
      () async {
        fakeFilePicker.respondWithBytes(
          _utf8Bytes(_backupEnvelope(recipes: [])),
        );

        final result = await service.importFromFile();

        expect(result.success, isTrue);
        expect(result.totalRecipes, equals(0));
        expect(result.successCount, equals(0));
        expect(result.skipCount, equals(0));
        expect(result.errors, isEmpty);
      },
    );
  });

  group('result classes — public contract sanity', () {
    /// `ImportResult.cancelled()` must be distinguishable from
    /// `ImportResult.error(...)` so the UI can branch on intent.
    test('cancelled and error are distinct ImportResult shapes', () {
      final cancelled = ImportResult.cancelled();
      final errored = ImportResult.error('boom');

      expect(cancelled.cancelled, isTrue);
      expect(cancelled.errorMessage, isNull);
      expect(errored.cancelled, isFalse);
      expect(errored.errorMessage, equals('boom'));
      expect(cancelled.success, isFalse);
      expect(errored.success, isFalse);
    });

    /// BackupResult.success populates filePath + recipeCount; .error leaves
    /// them null. Lets a UI safely render "saved to <path>" only when both
    /// fields are non-null.
    test(
      'BackupResult.success vs .error populate optional fields distinctly',
      () {
        final ok = BackupResult.success(
          message: 'Saved',
          filePath: '/tmp/x.json',
          recipeCount: 7,
        );
        final fail = BackupResult.error('Disk full');

        expect(ok.success, isTrue);
        expect(ok.filePath, equals('/tmp/x.json'));
        expect(ok.recipeCount, equals(7));
        expect(fail.success, isFalse);
        expect(fail.filePath, isNull);
        expect(fail.recipeCount, isNull);
      },
    );
  });

  group(
    'importFromFile — failures reach the log without content (BUT-2230)',
    () {
      test('a malformed backup is labelled by its type, not its text', () {
        Object? caught;
        try {
          json.decode('{"butlery_backup": {"title": "Mormors köttbullar" x}}');
        } catch (e) {
          caught = e;
        }
        // The raw text quotes the file; the label must not.
        expect(caught.toString(), contains('Mormors'));
        final label = BackupService.importFailureLabel(caught!);
        expect(label, 'FormatException');
        expect(label, isNot(contains('Mormors')));
      });

      test('no import catch hands the exception object to the logger', () {
        final source = File(
          'lib/services/backup_service.dart',
        ).readAsStringSync();
        final importBody = source.substring(
          source.indexOf('Future<ImportResult> importFromFile()'),
          source.indexOf('String _formatDate('),
        );
        final calls = RegExp(
          r'AppLogger\.error\(([^;]*)\);',
        ).allMatches(importBody);
        expect(calls, hasLength(3));
        for (final call in calls) {
          expect(call.group(1), contains('importFailureLabel(e)'));
          expect(call.group(1), isNot(matches(RegExp(r',\s*e\s*,'))));
        }
      });
    },
  );
}
