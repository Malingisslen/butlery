import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/services/persistence/account_pref_keys.dart';
import 'package:butlery/services/persistence_service.dart';
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';

// Local extended MockSharedPreferences for testing with control methods
class TestMockSharedPreferences extends MockSharedPreferences {
  final Map<String, Object> _data = {};
  bool _shouldThrow = false;

  // Control method for simulating errors
  void setShouldThrow(bool value) {
    _shouldThrow = value;
  }

  @override
  Future<bool> setString(String key, String value) async {
    if (_shouldThrow) throw Exception('Storage error');
    _data[key] = value;
    return true;
  }

  @override
  String? getString(String key) {
    if (_shouldThrow) throw Exception('Storage error');
    return _data[key] as String?;
  }

  @override
  Future<bool> remove(String key) async {
    if (_shouldThrow) throw Exception('Storage error');
    _data.remove(key);
    return true;
  }

  @override
  Set<String> getKeys() {
    return _data.keys.toSet();
  }

  @override
  Future<bool> clear() async {
    if (_shouldThrow) throw Exception('Storage error');
    _data.clear();
    return true;
  }

  // Helper methods for testing
  void setData(String key, String value) {
    _data[key] = value;
  }

  void clearData() {
    _data.clear();
  }

  bool hasKey(String key) {
    return _data.containsKey(key);
  }
}

void main() {
  late PersistenceService service;
  late TestMockSharedPreferences mockPrefs;

  setUpAll(() async {
    // Initialize base test infrastructure for consistency
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    mockPrefs = TestMockSharedPreferences();
    SharedPreferences.setMockInitialValues({});

    // Override SharedPreferences.getInstance to return our mock
    // Note: In real implementation, we'd inject SharedPreferences through constructor
    // For now, we'll test the service as-is
    service = PersistenceService(currentUserId: () => 'u1');
  });

  tearDown(() async {
    mockPrefs.clearData();
    mockPrefs.setShouldThrow(false);
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  group('PersistenceService', () {
    // BUT-1028: recipe-list scroll-offset persistence (View-layer restore).
    group('Recipe-list scroll offset', () {
      test('returns 0.0 when nothing has been persisted', () async {
        SharedPreferences.setMockInitialValues({});

        expect(await service.getRecipeListScrollOffset(), 0.0);
      });

      test('round-trips a saved offset', () async {
        SharedPreferences.setMockInitialValues({});

        await service.setRecipeListScrollOffset(1234.5);

        expect(await service.getRecipeListScrollOffset(), 1234.5);
      });

      test('overwrites a previous offset', () async {
        SharedPreferences.setMockInitialValues({});

        await service.setRecipeListScrollOffset(800.0);
        await service.setRecipeListScrollOffset(42.0);

        expect(await service.getRecipeListScrollOffset(), 42.0);
      });
    });
  });

  group('values that belong to one account', () {
    String? uid;
    late PersistenceService shared;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      uid = 'a';
      shared = PersistenceService(currentUserId: () => uid);
    });

    Future<List<Object?>> readAll() async => [
      await shared.getSearchHistory(),
      await shared.getRecipeTimeFilters(),
      await shared.getRecipeMealTypeFilters(),
      await shared.getRecipeRatingFilters(),
      await shared.getRecipeAllergenFilters(),
      await shared.getRecipeDietaryFilters(),
      await shared.getRecipePersonalTagFilters(),
      await shared.getRecipeExcludedPersonalTagFilters(),
      await shared.getRecipeFavoritesOnly(),
      await shared.getRecipeListScrollOffset(),
      await shared.getAccountBool(AccountPrefKeys.onboardingBannerDismissed),
    ];

    Future<void> writeAll() async {
      await shared.setSearchHistory(['q']);
      await shared.setRecipeTimeFilters(['t']);
      await shared.setRecipeMealTypeFilters(['m']);
      await shared.setRecipeRatingFilters(['r']);
      await shared.setRecipeAllergenFilters(['gluten']);
      await shared.setRecipeDietaryFilters(['vegan']);
      await shared.setRecipePersonalTagFilters(['p']);
      await shared.setRecipeExcludedPersonalTagFilters(['x']);
      await shared.setRecipeFavoritesOnly(true);
      await shared.setRecipeListScrollOffset(9);
      await shared.setAccountBool(
        AccountPrefKeys.onboardingBannerDismissed,
        true,
      );
    }

    const written = <Object?>[
      ['q'],
      ['t'],
      ['m'],
      ['r'],
      ['gluten'],
      ['vegan'],
      ['p'],
      ['x'],
      true,
      9.0,
      true,
    ];
    const nothing = <Object?>[
      <String>[],
      <String>[],
      <String>[],
      <String>[],
      <String>[],
      <String>[],
      <String>[],
      <String>[],
      false,
      0.0,
      null,
    ];

    test(
      'the next account reads none of them, and the first gets them back',
      () async {
        await writeAll();
        expect(await readAll(), written);

        uid = 'b';
        expect(await readAll(), nothing);

        uid = 'a';
        expect(await readAll(), written);
      },
    );

    test('signed out, nothing is read or written', () async {
      await writeAll();
      final prefs = await SharedPreferences.getInstance();
      final before = prefs.getKeys();

      for (final signedOut in [null, '']) {
        uid = signedOut;
        await writeAll();
        expect(await readAll(), nothing);
      }

      expect(prefs.getKeys(), before);
    });

    test('a value stored without an account is nobody\'s', () async {
      SharedPreferences.setMockInitialValues({
        AccountPrefKeys.searchHistory: ['old'],
        AccountPrefKeys.recipeAllergenFilters: ['gluten'],
      });

      expect(await shared.getSearchHistory(), isEmpty);
      expect(await shared.getRecipeAllergenFilters(), isEmpty);
    });
  });

  group('a stored value of the wrong type', () {
    test('falls back to the list view and no favourites filter', () async {
      SharedPreferences.setMockInitialValues({
        'butlery_view_mode': 'grid',
        'butlery_recipe_favorites_only_u1': 'yes',
      });
      final service = PersistenceService(currentUserId: () => 'u1');

      expect(await service.getIsGridView(), isFalse);
      expect(await service.getRecipeFavoritesOnly(), isFalse);
    });
  });
}
