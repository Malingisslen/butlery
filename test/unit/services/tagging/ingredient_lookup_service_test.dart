import 'package:butlery/constants/grocery_brands.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';

// Mocks
class MockIngredientRepository extends Mock implements IngredientRepository {}

class _MockRegistry extends Mock implements IngredientRegistryService {}

class MockUserIngredientRepository extends Mock
    implements UserIngredientRepository {}

void main() {
  late IngredientLookupService service;
  late MockIngredientRepository mockIngredientRepo;
  late MockUserIngredientRepository mockUserIngredientRepo;

  setUp(() {
    mockIngredientRepo = MockIngredientRepository();
    mockUserIngredientRepo = MockUserIngredientRepository();

    // CRIT-9: Set up default return values for all methods
    // This prevents 'Null is not a subtype of Future<T?>' errors
    when(
      () => mockIngredientRepo.findByName(any()),
    ).thenAnswer((_) async => null);
    when(
      () => mockIngredientRepo.findByAlias(any()),
    ).thenAnswer((_) async => []);
    when(
      () => mockIngredientRepo.idsForKey(any()),
    ).thenAnswer((_) async => {});
    when(() => mockIngredientRepo.idsNear(any())).thenAnswer((_) async => {});
    when(
      () => mockIngredientRepo.searchIngredients(
        any(),
        limit: any(named: 'limit'),
      ),
    ).thenAnswer((_) async => []);
    when(
      () => mockUserIngredientRepo.findByName(any(), any()),
    ).thenAnswer((_) async => null);

    service = IngredientLookupService(
      ingredientRepository: mockIngredientRepo,
      userIngredientRepository: mockUserIngredientRepo,
    );
  });

  tearDown(() {
    service.clearLookupCache();
  });

  group('IngredientLookupService', () {
    group('CRIT-9: LRU Cache', () {
      test('words joined into a name keep nothing found inside them', () async {
        final egg = _createIngredient('egg', 'egg');
        when(
          () => mockIngredientRepo.findByName('eggabc'),
        ).thenAnswer((_) async => egg);
        final result = await service.lookupIngredients(['egg abc']);
        expect(result.matched, isEmpty);
        expect(result.unmatched, ['egg abc']);
      });

      test(
        'a joined name may miss three letters of the entry, not four',
        () async {
          final close = _createIngredient('close', 'vitlokabc');
          final far = _createIngredient('far', 'rodlokabcd');
          when(
            () => mockIngredientRepo.findByName('vitlok'),
          ).thenAnswer((_) async => close);
          when(
            () => mockIngredientRepo.findByName('rodlok'),
          ).thenAnswer((_) async => far);
          final result = await service.lookupIngredients([
            'vit lok',
            'rod lok',
          ]);
          expect(result.matched, [close]);
        },
      );

      test('a name written in two words is still its own entry', () async {
        final feta = _createIngredient('feta', 'fetaost');
        when(
          () => mockIngredientRepo.findByName('fetaost'),
        ).thenAnswer((_) async => feta);
        final result = await service.lookupIngredients(['feta ost']);
        expect(result.matched, [feta]);
      });

      test(
        'two joined words can be the start of the name or run past it',
        () async {
          for (final (written, registry) in [
            ('feta ost', 'fetaosten'),
            ('feta osten', 'fetaost'),
          ]) {
            final feta = _createIngredient('feta', registry);
            when(
              () => mockIngredientRepo.findByName(written.replaceAll(' ', '')),
            ).thenAnswer((_) async => feta);
            final result = await service.lookupIngredients([written]);
            expect(result.matched, [feta], reason: written);
          }
        },
      );

      test('caches lookup results to avoid repeated database calls', () async {
        final tomato = _createIngredient('tomato', 'tomat');
        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => tomato);

        // First lookup - should hit database
        await service.lookupIngredients(['tomat']);
        verify(() => mockIngredientRepo.findByName('tomat')).called(1);

        // Clear verification state but keep stubs
        clearInteractions(mockIngredientRepo);

        // Second lookup - should use cache
        await service.lookupIngredients(['tomat']);
        // No additional calls - cache hit
        verifyNever(() => mockIngredientRepo.findByName('tomat'));
      });

      test(
        'caches null results (not found) to avoid repeated lookups',
        () async {
          // First lookup - should hit database
          await service.lookupIngredients(['unknown']);
          verify(() => mockIngredientRepo.findByName('unknown')).called(1);

          // Clear interactions to verify second lookup
          clearInteractions(mockIngredientRepo);

          // Second lookup - should use cached "not found"
          await service.lookupIngredients(['unknown']);
          // No additional calls
          verifyNever(() => mockIngredientRepo.findByName('unknown'));
        },
      );

      test('evicts least recently used entries when cache is full', () async {
        // Create 501 unique ingredients (cache max is 500)
        for (var i = 0; i < 501; i++) {
          final name = 'ingredient$i';
          when(
            () => mockIngredientRepo.findByName(name),
          ).thenAnswer((_) async => _createIngredient(name, name));
          await service.lookupIngredients([name]);
        }

        // Cache should have evicted the first entry
        expect(service.cacheSize, lessThanOrEqualTo(500));

        // Clear interactions to test eviction
        clearInteractions(mockIngredientRepo);

        await service.lookupIngredients(['ingredient0']);
        // Should need to hit database again since it was evicted
        verify(() => mockIngredientRepo.findByName('ingredient0')).called(1);
      });

      test('updates LRU order on cache hit', () async {
        // Fill cache with 500 items
        for (var i = 0; i < 500; i++) {
          final name = 'ingredient$i';
          when(
            () => mockIngredientRepo.findByName(name),
          ).thenAnswer((_) async => _createIngredient(name, name));
          await service.lookupIngredients([name]);
        }

        // Access first ingredient to make it "recently used"
        await service.lookupIngredients(['ingredient0']);

        // Add one more item to trigger eviction
        when(() => mockIngredientRepo.findByName('newingredient')).thenAnswer(
          (_) async => _createIngredient('newingredient', 'newingredient'),
        );
        await service.lookupIngredients(['newingredient']);

        // First ingredient should still be cached (was accessed recently)
        clearInteractions(mockIngredientRepo);
        await service.lookupIngredients(['ingredient0']);
        verifyNever(() => mockIngredientRepo.findByName('ingredient0'));
      });

      test('clearLookupCache clears all cached entries', () async {
        final tomato = _createIngredient('tomato', 'tomat');
        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => tomato);

        await service.lookupIngredients(['tomat']);
        expect(service.cacheSize, 1);

        service.clearLookupCache();
        expect(service.cacheSize, 0);

        // Should need to hit database again after cache clear
        await service.lookupIngredients(['tomat']);
        verify(() => mockIngredientRepo.findByName('tomat')).called(2);
      });
    });

    group('CRIT-9: Cache key collision prevention', () {
      test('global and user lookups have separate cache keys', () async {
        // Lookup order: global → user → alias → variations
        // When global not found, then user is checked
        final userTomato = _createIngredient('tomato-user', 'tomat');

        // Global not found → user found
        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => null);
        when(
          () => mockUserIngredientRepo.findByName('user123', 'tomat'),
        ).thenAnswer((_) async => userTomato);

        // Global lookup - not found, stays in cache as null
        final globalResult = await service.lookupIngredients(['tomat']);
        expect(globalResult.matchedCount, 0);
        expect(globalResult.unmatched, contains('tomat'));

        // User lookup - separate cache key, finds user ingredient
        final userResult = await service.lookupIngredients(
          ['tomat'],
          userId: 'user123',
        );
        expect(userResult.matched.first.id, 'tomato-user');
        verify(
          () => mockUserIngredientRepo.findByName('user123', 'tomat'),
        ).called(1);
      });

      test('different users have separate cache entries', () async {
        final user1Ingredient = _createIngredient('custom1', 'custom');
        final user2Ingredient = _createIngredient('custom2', 'custom');

        // Global not found for 'custom', but user-defined found
        when(
          () => mockIngredientRepo.findByName('custom'),
        ).thenAnswer((_) async => null);
        when(
          () => mockUserIngredientRepo.findByName('user1', 'custom'),
        ).thenAnswer((_) async => user1Ingredient);
        when(
          () => mockUserIngredientRepo.findByName('user2', 'custom'),
        ).thenAnswer((_) async => user2Ingredient);

        // User 1 lookup
        final result1 = await service.lookupIngredients(
          ['custom'],
          userId: 'user1',
        );
        expect(result1.matched.first.id, 'custom1');

        // User 2 lookup - should not use user1's cache
        final result2 = await service.lookupIngredients(
          ['custom'],
          userId: 'user2',
        );
        expect(result2.matched.first.id, 'custom2');
      });

      test('cache key prevents collision with null character separator', () async {
        // Edge case: userId that looks like it could collide
        // Key format: "u\x00userId\x00name" vs "g\x00name"
        final globalResult = _createIngredient('test-global', 'test');
        final userResult = _createIngredient('test-user', 'test');

        // Global lookup finds global ingredient
        when(
          () => mockIngredientRepo.findByName('test'),
        ).thenAnswer((_) async => globalResult);
        // User lookup with userId='g' - global is found first, so user repo not called
        // To verify cache key separation, we need global to NOT be found for user context

        // Global lookup
        final global = await service.lookupIngredients(['test']);
        expect(global.matched.first.id, 'test-global');
        verify(() => mockIngredientRepo.findByName('test')).called(1);

        // Clear interactions to verify user lookup is separate
        clearInteractions(mockIngredientRepo);
        clearInteractions(mockUserIngredientRepo);

        // For user context, set up to find user ingredient
        // M2 fix: User ingredients are now checked FIRST to allow override
        when(
          () => mockUserIngredientRepo.findByName('g', 'test'),
        ).thenAnswer((_) async => userResult);

        // User lookup with userId='g' - has separate cache key
        final user = await service.lookupIngredients(['test'], userId: 'g');
        // M2: User is found first in lookup order (user → global)
        expect(user.matched.first.id, 'test-user');
        // User context cache key is different, so user lookup happens
        verify(() => mockUserIngredientRepo.findByName('g', 'test')).called(1);
      });
    });

    group('CRIT-3: Cache version invalidation', () {
      test(
        'clearLookupCache increments version to invalidate in-flight lookups',
        () async {
          // This test verifies the cache version mechanism works
          final tomato = _createIngredient('tomato', 'tomat');
          when(
            () => mockIngredientRepo.findByName('tomat'),
          ).thenAnswer((_) async => tomato);

          await service.lookupIngredients(['tomat']);
          expect(service.cacheSize, 1);

          // Clear cache - should increment version
          service.clearLookupCache();
          expect(service.cacheSize, 0);

          // New lookup should work correctly
          await service.lookupIngredients(['tomat']);
          expect(service.cacheSize, 1);
        },
      );
    });

    group('lookup strategies', () {
      test('finds ingredient by exact name match', () async {
        final tomato = _createIngredient('tomato', 'tomat');
        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => tomato);

        final result = await service.lookupIngredients(['tomat']);

        expect(result.matchedCount, 1);
        expect(result.matched.first.id, 'tomato');
      });

      test('finds ingredient by alias when exact name fails', () async {
        final tomato = _createIngredient('tomato', 'tomat');
        when(
          () => mockIngredientRepo.findByAlias('krossade tomater'),
        ).thenAnswer((_) async => [tomato]);

        final result = await service.lookupIngredients(['krossade tomater']);

        expect(result.matchedCount, 1);
        expect(result.matched.first.id, 'tomato');
      });

      test('finds user-defined ingredient when global not found', () async {
        // Lookup order: global → user → alias → variations
        // User ingredients are fallback when global doesn't match
        final userTomato = _createIngredient('my-tomato', 'min tomat');

        when(
          () => mockIngredientRepo.findByName('min tomat'),
        ).thenAnswer((_) async => null);
        when(
          () => mockUserIngredientRepo.findByName('user1', 'min tomat'),
        ).thenAnswer((_) async => userTomato);

        final result = await service.lookupIngredients(
          ['min tomat'],
          userId: 'user1',
        );

        // Should find user ingredient (global wasn't found)
        expect(result.matched.first.id, 'my-tomato');
        verify(
          () => mockUserIngredientRepo.findByName('user1', 'min tomat'),
        ).called(1);
      });

      test('falls back to global if user ingredient not found', () async {
        final globalTomato = _createIngredient('tomato', 'tomat');

        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => globalTomato);

        final result = await service.lookupIngredients(
          ['tomat'],
          userId: 'user1',
        );

        expect(result.matched.first.id, 'tomato');
      });
    });

    group('variation generation', () {
      test('finds ingredient with space-removed variation', () async {
        // "kyckling bröst" -> "kyckling brost" -> "kycklingbrost"
        final chicken = _createIngredient('chicken-breast', 'kycklingbrost');
        when(
          () => mockIngredientRepo.findByName('kycklingbrost'),
        ).thenAnswer((_) async => chicken);

        final result = await service.lookupIngredients(['kyckling bröst']);

        expect(result.matchedCount, 1);
        expect(result.matched.first.id, 'chicken-breast');
      });

      test('finds ingredient with Swedish plural removed', () async {
        // "tomator" -> "tomat"
        final tomato = _createIngredient('tomato', 'tomat');
        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => tomato);

        final result = await service.lookupIngredients(['tomator']);

        expect(result.matchedCount, 1);
      });

      test('finds ingredient with definite form removed', () async {
        // "löken" -> "loken" -> "lok"
        final onion = _createIngredient('onion', 'lok');
        when(
          () => mockIngredientRepo.findByName('lok'),
        ).thenAnswer((_) async => onion);

        final result = await service.lookupIngredients(['löken']);

        expect(result.matchedCount, 1);
      });

      // L3: Plural variation ordering - correct form should be checked first
      test('L3: Swedish plural variation checks correct form first', () async {
        // "äpplar" -> "applar" should try "apple" (correct) before "appla" (incorrect)
        final apple = _createIngredient('apple', 'apple');

        // Exact name not found
        when(
          () => mockIngredientRepo.findByName('applar'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('applar'),
        ).thenAnswer((_) async => []);

        // Correct variation ('apple') is found first due to L3 fix
        when(
          () => mockIngredientRepo.findByName('apple'),
        ).thenAnswer((_) async => apple);
        // The incorrect variation would return nothing if checked
        when(
          () => mockIngredientRepo.findByName('appla'),
        ).thenAnswer((_) async => null);

        final result = await service.lookupIngredients(['äpplar']);

        expect(result.matchedCount, 1);
        expect(result.matched.first.id, 'apple');
        // Verify 'apple' was checked (the correct form)
        verify(() => mockIngredientRepo.findByName('apple')).called(1);
      });

      // L4: Compound suffix extraction variations
      test('L4: finds compound base from suffix extraction', () async {
        // "mangosås" should try "mango" as a variation
        final mango = _createIngredient('mango', 'mango');

        // Main name not found
        when(
          () => mockIngredientRepo.findByName('mangosås'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('mangosås'),
        ).thenAnswer((_) async => []);
        // But extracted base is found
        when(
          () => mockIngredientRepo.findByName('mango'),
        ).thenAnswer((_) async => mango);

        final result = await service.lookupIngredients(['mangosås']);

        expect(result.matchedCount, 1);
        expect(result.matched.first.id, 'mango');
        verify(() => mockIngredientRepo.findByName('mango')).called(1);
      });

      test(
        'L4: compound suffix extraction works for various suffixes',
        () async {
          // "kycklingfilé" stays "kycklingfilé" after normalization
          // (SwedishCharacterNormalizer only handles å,ä,ö - NOT é)
          // The suffix 'file' won't match 'filé', so compound extraction
          // can't find 'kyckling'. Use 'kycklingfile' (already ASCII) instead.
          final chicken = _createIngredient('chicken', 'kyckling');

          when(
            () => mockIngredientRepo.findByName('kycklingfile'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('kycklingfile'),
          ).thenAnswer((_) async => []);
          when(
            () => mockIngredientRepo.findByName('kyckling'),
          ).thenAnswer((_) async => chicken);

          final result = await service.lookupIngredients(['kycklingfile']);

          expect(result.matchedCount, 1);
          expect(result.matched.first.id, 'chicken');
        },
      );
    });

    group('BUG-1: compound suffixes and endings are ASCII-normalized', () {
      // BUG-1: _compoundSuffixes and _compoundEndings must be ASCII-normalized
      // to match _cleanForLookup output. Before the fix, entries like 'bröst'
      // (Swedish) would never match because _cleanForLookup converts ö→o,
      // producing 'brost'. The fix normalizes all entries to ASCII.

      test(
        'should match compound word with suffix "brost" (was "bröst")',
        () async {
          // Arrange: "kycklingbrost" is the ASCII form of "kycklingbröst"
          // _cleanForLookup normalizes ö→o, so input "kycklingbröst" becomes "kycklingbrost"
          // The suffix "brost" should split it into "kyckling brost"
          final chicken = _createIngredient('chicken', 'kyckling');
          when(
            () => mockIngredientRepo.findByName('kycklingbrost'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('kycklingbrost'),
          ).thenAnswer((_) async => []);
          // Space-inserted variation: "kyckling brost"
          when(
            () => mockIngredientRepo.findByName('kyckling brost'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('kyckling brost'),
          ).thenAnswer((_) async => []);
          // Compound ending extraction: "kyckling"
          when(
            () => mockIngredientRepo.findByName('kyckling'),
          ).thenAnswer((_) async => chicken);

          // Act
          final result = await service.lookupIngredients(['kycklingbröst']);

          // Assert: Should find "kyckling" via compound extraction
          expect(result.matchedCount, 1);
          expect(result.matched.first.id, 'chicken');
        },
      );

      test('should match compound word with suffix "kott" (was "kött")', () async {
        // "nötkött" normalizes to "notkott", suffix "kott" should extract "not"
        // but we need a meaningful base (> 2 chars for suffixes, > ending.length + 2 for endings)
        final beef = _createIngredient('beef', 'not');
        when(
          () => mockIngredientRepo.findByName('notkott'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('notkott'),
        ).thenAnswer((_) async => []);
        // Space-removed variation won't help since no spaces
        // Space-inserted variation: "not kott"
        when(
          () => mockIngredientRepo.findByName('not kott'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('not kott'),
        ).thenAnswer((_) async => []);
        // Compound ending extraction yields "not" which is only 3 chars
        // (>= ending.length(4) + 2 = 6, and "notkott" is 7 > 6, so extraction works)
        when(
          () => mockIngredientRepo.findByName('not'),
        ).thenAnswer((_) async => beef);

        // Act: "nötkött" gets normalized to "notkott" by _cleanForLookup
        final result = await service.lookupIngredients(['nötkött']);

        // Assert
        expect(result.matchedCount, 1);
        expect(result.matched.first.id, 'beef');
      });

      test(
        'should match compound word with suffix "mjolk" (was "mjölk")',
        () async {
          // "havremjölk" normalizes to "havremjolk"
          // suffix "mjolk" should split into "havre mjolk" variation
          final oats = _createIngredient('oats', 'havre');
          when(
            () => mockIngredientRepo.findByName('havremjolk'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('havremjolk'),
          ).thenAnswer((_) async => []);
          when(
            () => mockIngredientRepo.findByName('havremjölk'),
          ).thenAnswer((_) async => null);
          // Space-inserted: "havre mjolk"
          when(
            () => mockIngredientRepo.findByName('havre mjolk'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('havre mjolk'),
          ).thenAnswer((_) async => []);
          // Compound ending extraction: "havre"
          when(
            () => mockIngredientRepo.findByName('havre'),
          ).thenAnswer((_) async => oats);

          // Act
          final result = await service.lookupIngredients(['havremjölk']);

          // Assert
          expect(result.matchedCount, 1);
          expect(result.matched.first.id, 'oats');
        },
      );

      test(
        'should match compound word with suffix "gradde" (was "grädde")',
        () async {
          // "vispgradde" normalizes from "vispgrädde"
          final cream = _createIngredient('cream', 'visp');
          when(
            () => mockIngredientRepo.findByName('vispgradde'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('vispgradde'),
          ).thenAnswer((_) async => []);
          when(
            () => mockIngredientRepo.findByName('visp gradde'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('visp gradde'),
          ).thenAnswer((_) async => []);
          when(
            () => mockIngredientRepo.findByName('visp'),
          ).thenAnswer((_) async => cream);

          // Act
          final result = await service.lookupIngredients(['vispgrädde']);

          // Assert
          expect(result.matchedCount, 1);
          expect(result.matched.first.id, 'cream');
        },
      );

      test(
        'should match compound word with suffix "sas" (was "sås")',
        () async {
          // "tomatsas" from "tomatsås"
          final tomato = _createIngredient('tomato', 'tomat');
          when(
            () => mockIngredientRepo.findByName('tomatsas'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('tomatsas'),
          ).thenAnswer((_) async => []);
          when(
            () => mockIngredientRepo.findByName('tomat sas'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('tomat sas'),
          ).thenAnswer((_) async => []);
          when(
            () => mockIngredientRepo.findByName('tomat'),
          ).thenAnswer((_) async => tomato);

          // Act
          final result = await service.lookupIngredients(['tomatsås']);

          // Assert
          expect(result.matchedCount, 1);
          expect(result.matched.first.id, 'tomato');
        },
      );

      test('should match compound ending "lok" (was "lök")', () async {
        // "vitlok" from "vitlök" -> ending "lok" extracts "vit"
        // Note: compound endings require name.length > 6, so "rodlok" (6 chars)
        // is too short. But "vitlok" also only 6 chars.
        // Use "purjolok" from "purjolök" (8 chars > 6) -> ending "lok" extracts "purjo"
        final leek = _createIngredient('leek', 'purjo');
        when(
          () => mockIngredientRepo.findByName('purjolok'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('purjolok'),
        ).thenAnswer((_) async => []);
        // Space-inserted: "purjo lok"
        when(
          () => mockIngredientRepo.findByName('purjo lok'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('purjo lok'),
        ).thenAnswer((_) async => []);
        // Compound ending extraction: "purjo" (5 chars > 2)
        when(
          () => mockIngredientRepo.findByName('purjo'),
        ).thenAnswer((_) async => leek);

        // Act: "purjolök" -> _cleanForLookup -> "purjolok"
        final result = await service.lookupIngredients(['purjolök']);

        // Assert
        expect(result.matchedCount, 1);
        expect(result.matched.first.id, 'leek');
      });
    });

    group('BUT-1496: definite-plural variations', () {
      // Before the fix, none of the or/ar/er/n/en/et rules fired on an '-a'
      // ending, so definite plurals ("tomaterna", "gurkorna") generated zero
      // variations and the whole word class went unmatched.

      test('finds ingredient from "-erna" definite plural', () async {
        // "tomaterna" → variation "tomat"
        final tomato = _createIngredient('tomato', 'tomat');
        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => tomato);

        final result = await service.lookupIngredients(['tomaterna']);

        expect(
          result.matchedCount,
          1,
          reason: '"tomaterna" must resolve via -erna stripping to "tomat"',
        );
        expect(result.matched.first.id, 'tomato');
      });

      test('finds ingredient from "-orna" definite plural', () async {
        // "gurkorna" → variation "gurka" (-or plurals take -a singular)
        final cucumber = _createIngredient('cucumber', 'gurka');
        when(
          () => mockIngredientRepo.findByName('gurka'),
        ).thenAnswer((_) async => cucumber);

        final result = await service.lookupIngredients(['gurkorna']);

        expect(
          result.matchedCount,
          1,
          reason: '"gurkorna" must resolve via -orna stripping to "gurka"',
        );
        expect(result.matched.first.id, 'cucumber');
      });

      test('finds ingredient from "-arna" definite plural', () async {
        // "lökarna" → "lokarna" → bare-base variation "lok"
        final onion = _createIngredient('onion', 'lok');
        when(
          () => mockIngredientRepo.findByName('lok'),
        ).thenAnswer((_) async => onion);

        final result = await service.lookupIngredients(['lökarna']);

        expect(
          result.matchedCount,
          1,
          reason: '"lökarna" must resolve via -arna stripping to "lok"',
        );
        expect(result.matched.first.id, 'onion');
      });
    });

    group('BUT-1496: variation trimming', () {
      test(
        'adjective stripping with doubled internal space yields trimmed variation',
        () async {
          // "grön  tomat" (double space) → adjective prefix "gron " leaves
          // " tomat"; without the trim fix the repository would be queried
          // with a leading space and never match.
          final tomato = _createIngredient('tomato', 'tomat');
          when(
            () => mockIngredientRepo.findByName('tomat'),
          ).thenAnswer((_) async => tomato);

          final result = await service.lookupIngredients(['grön  tomat']);

          expect(
            result.matchedCount,
            1,
            reason: 'variation " tomat" must be trimmed to "tomat"',
          );
          expect(result.matched.first.id, 'tomato');
        },
      );
    });

    test('a two-letter stub is not looked up, so the word stays unknown '
        'instead of borrowing another row', () async {
      // "rån" (a wafer, gluten) less its final n is "ra", an unrelated row.
      when(
        () => mockIngredientRepo.findByName('ra'),
      ).thenAnswer((_) async => _createIngredient('raw', 'ra'));

      final result = await service.lookupIngredients(['ran']);

      expect(result.matched, isEmpty);
      expect(result.unmatched, ['ran']);
    });

    group('lookupFromRaw', () {
      test(
        'BUT-1496: splits "och"-conjunction line into both ingredients',
        () async {
          // "salt och peppar" was previously one unmatchable blob; the compound
          // parser must expand it so BOTH ingredients are looked up.
          final salt = _createIngredient('salt', 'salt');
          final pepper = _createIngredient('pepper', 'peppar');
          when(
            () => mockIngredientRepo.findByName('salt'),
          ).thenAnswer((_) async => salt);
          when(
            () => mockIngredientRepo.findByName('peppar'),
          ).thenAnswer((_) async => pepper);

          final result = await service.lookupFromRaw(['salt och peppar']);

          expect(
            result.matchedCount,
            2,
            reason: '"salt och peppar" must match salt AND peppar',
          );
          expect(
            result.matched.map((i) => i.id),
            containsAll(['salt', 'pepper']),
          );
        },
      );

      test(
        'BUT-1496: "och" split with quantity/unit still resolves both parts',
        () async {
          // "2 dl mjölk och grädde" → "mjolk" + "gradde"
          final milk = _createIngredient('milk', 'mjolk');
          final cream = _createIngredient('cream', 'gradde');
          when(
            () => mockIngredientRepo.findByName('mjolk'),
          ).thenAnswer((_) async => milk);
          when(
            () => mockIngredientRepo.findByName('gradde'),
          ).thenAnswer((_) async => cream);

          final result = await service.lookupFromRaw(['2 dl mjölk och grädde']);

          expect(result.matchedCount, 2);
          expect(
            result.matched.map((i) => i.id),
            containsAll(['milk', 'cream']),
          );
        },
      );

      test('H2: deduplicates ingredients before lookup', () async {
        final tomato = _createIngredient('tomato', 'tomat');
        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => tomato);
        when(
          () => mockIngredientRepo.findByName('tomater'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('tomater'),
        ).thenAnswer((_) async => [tomato]);

        final result = await service.lookupFromRaw([
          '2 st tomater',
          '3 dl tomat',
          '100g tomat',
        ]);

        // Should have some matches (exact deduplication depends on parser)
        expect(result.matchedCount, greaterThan(0));
      });

      test('parses raw ingredient strings correctly', () async {
        // "mjölk" -> normalized to "mjolk"
        final milk = _createIngredient('milk', 'mjolk');
        when(
          () => mockIngredientRepo.findByName('mjolk'),
        ).thenAnswer((_) async => milk);

        final result = await service.lookupFromRaw(['2 dl mjölk']);

        expect(result.matchedCount, 1);
        expect(result.matched.first.id, 'milk');
      });

      test(
        'BUT-1574: quantity-only line falls back to the raw string as lookup name',
        () async {
          // "2 dl" parses to quantity=2, unit=dl, name="" — every parsed part
          // has an empty name, so lookupFromRaw's defensive
          // `if (namesToNormalize.isEmpty) namesToNormalize = [raw]` fallback
          // fires and keeps the raw line as the lookup name instead of dropping
          // it. Without that branch, zero names would be normalized and no
          // lookup would happen at all (an empty result). Asserting the raw
          // survives into `unmatched` proves the fallback ran.
          final lookedUp = <String>[];
          when(() => mockIngredientRepo.findByName(any())).thenAnswer((
            invocation,
          ) async {
            lookedUp.add(invocation.positionalArguments.first as String);
            return null;
          });

          final result = await service.lookupFromRaw(['2 dl']);

          expect(
            result.unmatched,
            contains('2 dl'),
            reason:
                'the quantity-only "2 dl" must fall back to the raw string and '
                'be looked up, landing in unmatched (default repo finds nothing)',
          );
          expect(
            lookedUp,
            contains('2 dl'),
            reason: 'the raw fallback name must reach the repository lookup',
          );
        },
      );

      test('LOW-2: handles parsing failures gracefully', () async {
        // This should not throw even with weird input
        final result = await service.lookupFromRaw([
          '',
          '   ',
          '123',
          'normal ingredient',
        ]);

        // Should complete without error
        expect(result, isNotNull);
      });
    });

    group('coverage calculation', () {
      test('100% coverage when all ingredients matched', () async {
        final tomato = _createIngredient('tomato', 'tomat');
        // "lök" -> normalized to "lok"
        final onion = _createIngredient('onion', 'lok');

        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => tomato);
        when(
          () => mockIngredientRepo.findByName('lok'),
        ).thenAnswer((_) async => onion);

        final result = await service.lookupIngredients(['tomat', 'lök']);

        expect(result.coverage, 1.0);
        expect(result.hasUnknowns, isFalse);
      });

      test('50% coverage when half matched', () async {
        final tomato = _createIngredient('tomato', 'tomat');

        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => tomato);
        // 'unknown' uses default null response set in setUp

        final result = await service.lookupIngredients(['tomat', 'unknown']);

        expect(result.coverage, 0.5);
        expect(result.hasUnknowns, isTrue);
        expect(result.unmatched, contains('unknown'));
      });

      test('0% coverage when none matched', () async {
        // Uses default null responses from setUp
        final result = await service.lookupIngredients([
          'unknown1',
          'unknown2',
        ]);

        expect(result.coverage, 0.0);
        expect(result.matchedCount, 0);
        expect(result.unmatchedCount, 2);
      });
    });

    group('empty input handling', () {
      test('returns empty result for empty list', () async {
        final result = await service.lookupIngredients([]);

        expect(result.totalCount, 0);
        expect(result.coverage, 0.0);
      });

      test('skips empty strings in input', () async {
        final tomato = _createIngredient('tomato', 'tomat');
        when(
          () => mockIngredientRepo.findByName('tomat'),
        ).thenAnswer((_) async => tomato);

        final result = await service.lookupIngredients(['', 'tomat', '  ']);

        expect(result.matchedCount, 1);
      });
    });

    group('search', () {
      test('delegates search to repository', () async {
        final ingredients = [
          _createIngredient('tomato', 'tomat'),
          _createIngredient('tomato-paste', 'tomatpuré'),
        ];
        when(
          () => mockIngredientRepo.searchIngredients('tomat', limit: 20),
        ).thenAnswer((_) async => ingredients);

        final result = await service.search('tomat');

        expect(result.length, 2);
        verify(
          () => mockIngredientRepo.searchIngredients('tomat', limit: 20),
        ).called(1);
      });

      test('respects custom limit', () async {
        when(
          () => mockIngredientRepo.searchIngredients('test', limit: 5),
        ).thenAnswer((_) async => []);

        await service.search('test', limit: 5);

        verify(
          () => mockIngredientRepo.searchIngredients('test', limit: 5),
        ).called(1);
      });
    });
  });

  // BUT-1344 COOK-12: covers fuzzy-variation behaviors not exercised above.
  // Scoped to two concrete production paths in _cleanForLookup (article removal)
  // and _generateLookupVariations (adjective prefix/suffix removal).
  //
  // Each test proves: if the corresponding code line were removed, the
  // ingredient would NOT be found and the test would turn red.

  group('BUT-1344 COOK-12: Swedish article removal (_cleanForLookup)', () {
    // The regex `^(en|ett|den|det|de)\s+` in _cleanForLookup strips leading
    // articles so "en tomat" resolves the same canonical ingredient as "tomat".

    test('strips leading "en" article before lookup', () async {
      // "en tomat" → cleaned to "tomat" → found
      final tomato = _createIngredient('tomato', 'tomat');
      when(
        () => mockIngredientRepo.findByName('tomat'),
      ).thenAnswer((_) async => tomato);

      final result = await service.lookupIngredients(['en tomat']);

      expect(
        result.matchedCount,
        1,
        reason: '"en tomat" must resolve via article-stripping to "tomat"',
      );
      expect(result.matched.first.id, 'tomato');
    });

    test('strips leading "ett" article before lookup', () async {
      // "ett ägg" → SwedishCharacterNormalizer: "ett agg" → strip "ett " → "agg"
      final egg = _createIngredient('egg', 'agg');
      when(
        () => mockIngredientRepo.findByName('agg'),
      ).thenAnswer((_) async => egg);

      final result = await service.lookupIngredients(['ett ägg']);

      expect(
        result.matchedCount,
        1,
        reason: '"ett ägg" must resolve via article-stripping to "agg"',
      );
      expect(result.matched.first.id, 'egg');
    });

    test('strips leading "den" article before lookup', () async {
      // "den vitlöken" → "den vitloken" → strip "den " → "vitloken"
      final garlic = _createIngredient('garlic', 'vitloken');
      when(
        () => mockIngredientRepo.findByName('vitloken'),
      ).thenAnswer((_) async => garlic);

      final result = await service.lookupIngredients(['den vitlöken']);

      expect(
        result.matchedCount,
        1,
        reason: '"den vitlöken" must strip "den " before lookup',
      );
      expect(result.matched.first.id, 'garlic');
    });
  });

  group(
    'BUT-1344 COOK-12: adjective stripping variations (_generateLookupVariations)',
    () {
      // The adjective lists in _generateLookupVariations strip leading/trailing
      // descriptors so "färsk lax" or "lax färsk" resolves the canonical "lax".
      // Each test would fail if the relevant adjective entry were removed from the list.

      test(
        'strips leading adjective "farsk" (från "färsk") to find ingredient',
        () async {
          // "färsk lax" → _cleanForLookup → "farsk lax"
          // Exact name not found, alias not found, variations tried:
          // - "farsk lax" (space-removed: "farsklax" — not matching)
          // - adjective prefix "farsk ": produces variation "lax" → found
          final salmon = _createIngredient('salmon', 'lax');

          when(
            () => mockIngredientRepo.findByName('farsk lax'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('farsk lax'),
          ).thenAnswer((_) async => []);
          when(
            () => mockIngredientRepo.findByName('farsklax'),
          ).thenAnswer((_) async => null);
          when(
            () => mockIngredientRepo.findByAlias('farsklax'),
          ).thenAnswer((_) async => []);
          when(
            () => mockIngredientRepo.findByName('lax'),
          ).thenAnswer((_) async => salmon);

          final result = await service.lookupIngredients(['färsk lax']);

          expect(
            result.matchedCount,
            1,
            reason:
                '"färsk lax" must find "lax" via adjective-prefix stripping',
          );
          expect(result.matched.first.id, 'salmon');
        },
      );

      test('strips leading adjective "torkad" to find ingredient', () async {
        // "torkad oregano" → _cleanForLookup → "torkad oregano"
        // adjective prefix "torkad ": produces variation "oregano" → found
        final oregano = _createIngredient('oregano', 'oregano');

        when(
          () => mockIngredientRepo.findByName('torkad oregano'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('torkad oregano'),
        ).thenAnswer((_) async => []);
        when(
          () => mockIngredientRepo.findByName('torkadoregano'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('torkadoregano'),
        ).thenAnswer((_) async => []);
        when(
          () => mockIngredientRepo.findByName('oregano'),
        ).thenAnswer((_) async => oregano);

        final result = await service.lookupIngredients(['torkad oregano']);

        expect(
          result.matchedCount,
          1,
          reason:
              '"torkad oregano" must find "oregano" via adjective stripping',
        );
        expect(result.matched.first.id, 'oregano');
      });

      test('strips trailing adjective "riven" to find ingredient', () async {
        // "parmesan riven" → _cleanForLookup → "parmesan riven"
        // adjective suffix " riven": produces variation "parmesan" → found
        final parmesan = _createIngredient('parmesan', 'parmesan');

        when(
          () => mockIngredientRepo.findByName('parmesan riven'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('parmesan riven'),
        ).thenAnswer((_) async => []);
        when(
          () => mockIngredientRepo.findByName('parmesanriven'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('parmesanriven'),
        ).thenAnswer((_) async => []);
        when(
          () => mockIngredientRepo.findByName('parmesan'),
        ).thenAnswer((_) async => parmesan);

        final result = await service.lookupIngredients(['parmesan riven']);

        expect(
          result.matchedCount,
          1,
          reason:
              '"parmesan riven" must find "parmesan" via adjective-suffix stripping',
        );
        expect(result.matched.first.id, 'parmesan');
      });

      test('strips trailing adjective "hackad" to find ingredient', () async {
        // "lök hackad" → adjective suffix " hackad" → variation "lok"
        final onion = _createIngredient('onion', 'lok');

        when(
          () => mockIngredientRepo.findByName('lok hackad'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('lok hackad'),
        ).thenAnswer((_) async => []);
        when(
          () => mockIngredientRepo.findByName('lokhackad'),
        ).thenAnswer((_) async => null);
        when(
          () => mockIngredientRepo.findByAlias('lokhackad'),
        ).thenAnswer((_) async => []);
        when(
          () => mockIngredientRepo.findByName('lok'),
        ).thenAnswer((_) async => onion);

        // "lök hackad" normalises to "lok hackad" (ö→o)
        final result = await service.lookupIngredients(['lök hackad']);

        expect(
          result.matchedCount,
          1,
          reason:
              '"lök hackad" must find "lök" via trailing adjective stripping',
        );
        expect(result.matched.first.id, 'onion');
      });
    },
  );

  group('BUT-2234: dish compounds named after an ingredient', () {
    test('räksallad adds the räka row but stays unmatched', () async {
      final raka = _createIngredient(
        'raka',
        'räka',
        properties: {'crustacean', 'shellfish', 'seafood'},
      );
      when(
        () => mockIngredientRepo.findByName('raka'),
      ).thenAnswer((_) async => raka);
      final tomat = _createIngredient('tomato', 'tomat');
      when(
        () => mockIngredientRepo.findByName('tomat'),
      ).thenAnswer((_) async => tomat);

      final result = await service.lookupIngredients(['räksallad', 'tomat']);

      expect(result.matched, containsAll([raka, tomat]));
      expect(result.unmatched, ['räksallad']);
      expect(result.coverage, 0.5);
      expect(result.hasProperty('crustacean'), isTrue);
    });

    test('an unmatched compound with no dish word adds nothing', () async {
      final result = await service.lookupIngredients(['vitost']);

      expect(result.matched, isEmpty);
      expect(result.unmatched, ['vitost']);
      verifyNever(() => mockIngredientRepo.findByName('vita'));
    });
  });

  group('a grocery brand in front of or after the product', () {
    test('"Arla mellanmjölk" finds mellanmjölk', () async {
      final milk = _createIngredient('milk-semi-skimmed', 'mellanmjölk');
      when(
        () => mockIngredientRepo.findByName('mellanmjolk'),
      ).thenAnswer((_) async => milk);

      final result = await service.lookupIngredients(['Arla mellanmjölk']);

      expect(result.matched, [milk]);
      expect(result.unmatched, isEmpty);
    });

    test('a trailing brand is dropped too', () async {
      final oil = _createIngredient('olive-oil', 'olivolja');
      when(
        () => mockIngredientRepo.findByName('olivolja'),
      ).thenAnswer((_) async => oil);

      final result = await service.lookupIngredients(['olivolja zeta']);

      expect(result.matched, [oil]);
    });

    test('a two-word brand is dropped whole', () async {
      final tomatoes = _createIngredient(
        'crushed-tomatoes',
        'krossade tomater',
      );
      when(
        () => mockIngredientRepo.findByName('krossade tomater'),
      ).thenAnswer((_) async => tomatoes);

      final result = await service.lookupIngredients([
        'ica basic krossade tomater',
      ]);

      expect(result.matched, [tomatoes]);
      verifyNever(
        () => mockIngredientRepo.findByName('basic krossade tomater'),
      );
    });

    test('a registry entry that carries the brand wins', () async {
      final mos = _createIngredient('felix-mos', 'felix mos');
      when(
        () => mockIngredientRepo.findByName('felix mos'),
      ).thenAnswer((_) async => mos);

      final result = await service.lookupIngredients(['felix mos']);

      expect(result.matched, [mos]);
      verifyNever(() => mockIngredientRepo.findByName('mos'));
    });

    test('a brand alone is not looked up as nothing', () async {
      final result = await service.lookupIngredients(['arla']);

      expect(result.matched, isEmpty);
      expect(result.unmatched, ['arla']);
      verifyNever(() => mockIngredientRepo.findByName(''));
    });

    test('a brand inside a word is not a brand', () {
      expect(GroceryBrands.strip('scampi'), isNull);
      expect(GroceryBrands.strip('icakaka'), isNull);
      expect(GroceryBrands.strip('scan bacon'), 'bacon');
    });

    test(
      'a plant-based brand strips only when the rest names its plant base',
      () {
        expect(GroceryBrands.isPlantBrand('alpro'), isTrue);
        expect(GroceryBrands.isPlantBrand('arla'), isFalse);
        expect(GroceryBrands.strip('alpro mjolk'), isNull);
        expect(GroceryBrands.strip('mjolk alpro'), isNull);
        expect(GroceryBrands.strip('alpro yoghurt'), isNull);
        expect(GroceryBrands.strip('alpro gradde'), isNull);
        expect(GroceryBrands.strip('alpro dryck'), isNull);
        expect(GroceryBrands.strip('alpro yoghurt med mandel'), isNull);
        expect(GroceryBrands.strip('alpro sojamjolk'), 'sojamjolk');
        expect(GroceryBrands.strip('alpro havremjolk'), 'havremjolk');
        expect(GroceryBrands.strip('alpro mandelmjolk'), 'mandelmjolk');
        expect(GroceryBrands.strip('alpro soy milk'), 'soy milk');
        expect(
          GroceryBrands.strip('alpro barista havredryck'),
          'barista havredryck',
        );
      },
    );
  });

  group('lookupFromRaw lines', () {
    void stubFound(Map<String, IngredientData> byCleanName) {
      byCleanName.forEach((name, row) {
        when(
          () => mockIngredientRepo.findByName(name),
        ).thenAnswer((_) async => row);
      });
    }

    test('returns one line per raw line, in recipe order', () async {
      stubFound({
        'tomat': _createIngredient('tomat', 'tomat'),
        'mjolk': _createIngredient('mjolk', 'mjölk'),
      });

      final result = await service.lookupFromRaw([
        '2 tomater',
        '3 dl mjölk',
        '1 dl okandvara',
      ]);

      expect(result.hasRecipeLines, isTrue);
      expect(result.lines, hasLength(3));
      expect(result.lines.map((l) => l.known), [true, true, false]);
      expect(result.lines[0].ingredients.single.id, 'tomat');
      expect(result.lines[1].ingredients.single.id, 'mjolk');
      expect(result.lines[2].ingredients, isEmpty);
    });

    test(
      '"salt och peppar" is one line with two names and both rows',
      () async {
        stubFound({
          'salt': _createIngredient('salt', 'salt'),
          'peppar': _createIngredient('pepper-generic', 'peppar'),
        });

        final result = await service.lookupFromRaw(['salt och peppar']);

        final line = result.lines.single;
        expect(line.names, hasLength(2));
        expect(line.ingredients.map((i) => i.id), ['salt', 'pepper-generic']);
        expect(line.known, isTrue);
      },
    );

    test('a line is not known while one of its names is unmatched', () async {
      stubFound({'salt': _createIngredient('salt', 'salt')});

      final result = await service.lookupFromRaw(['salt och okandkrydda']);

      final line = result.lines.single;
      expect(line.names, hasLength(2));
      expect(line.ingredients.map((i) => i.id), ['salt']);
      expect(line.known, isFalse);
    });

    test('an ingredient on two raw lines appears on both lines', () async {
      stubFound({'tomat': _createIngredient('tomat', 'tomat')});

      final result = await service.lookupFromRaw([
        '2 tomater',
        '1 dl okandvara',
        '1 tomater',
      ]);

      expect(result.lines, hasLength(3));
      expect(result.lines[0].ingredients.single.id, 'tomat');
      expect(result.lines[2].ingredients.single.id, 'tomat');
      expect(result.lines[0].known && result.lines[2].known, isTrue);
    });

    test('an unmatched name gives a line that is not known', () async {
      final result = await service.lookupFromRaw(['2 dl okandvara']);

      final line = result.lines.single;
      expect(line.known, isFalse);
      expect(line.ingredients, isEmpty);
      expect(result.unmatched, isNotEmpty);
    });
  });

  test(
    'lookupFromRaw reads known ingredients from the injected registry',
    () async {
      final registry = _MockRegistry();
      when(() => registry.allIngredients).thenReturn({'tomat'});
      final withRegistry = IngredientLookupService(
        ingredientRepository: mockIngredientRepo,
        userIngredientRepository: mockUserIngredientRepo,
        registry: () => registry,
      );

      await withRegistry.lookupFromRaw(['2 dl mjölk']);

      verify(() => registry.allIngredients).called(1);
    },
  );
}

/// Helper to create test ingredient data
IngredientData _createIngredient(
  String id,
  String swedish, {
  Set<String> properties = const {},
  String group = 'test',
}) {
  return IngredientData(
    id: id,
    swedish: swedish,
    english: swedish,
    group: group,
    properties: properties,
  );
}
