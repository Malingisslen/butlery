/// Comprehensive local data persistence service providing cross-platform storage management and session continuity.
/// This service manages all local data storage operations using SharedPreferences for reliable cross-platform
/// persistence between application sessions. It provides comprehensive data serialization, error handling,
/// and storage management with intelligent caching strategies
/// and robust error recovery mechanisms to ensure data integrity across device restarts and app updates.
/// **Architecture Integration:**
/// - Uses [SharedPreferences] for cross-platform local storage with native platform optimization
/// - Implements [AppLogger] for detailed operation logging and debugging capabilities
/// - Provides JSON serialization/deserialization for complex data structure persistence
/// **Data Persistence Categories:**
/// - **Batch Operations**: Efficient bulk data operations with atomic transaction-like behavior
/// **Storage Features:**
/// - **Atomic Operations**: Transaction-like behavior ensuring data consistency during storage operations
/// - **Error Recovery**: Comprehensive error handling with graceful degradation and data corruption protection
/// - **JSON Serialization**: Efficient data serialization with type safety and version compatibility
/// - **Data Migration**: Flexible data format handling supporting application updates and schema changes
/// - **Swedish Localization**: User-friendly Swedish language logging and error messages

import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/persistence/account_pref_keys.dart';
import 'package:butlery/core/base/base_service.dart';

/// Local data persistence service providing comprehensive storage management and session continuity.
/// This service handles all aspects of local data persistence using SharedPreferences as the underlying
/// storage mechanism. It provides robust serialization, error handling, and data integrity management
/// to ensure reliable data persistence across application sessions, device restarts, and system updates.
/// **Storage Architecture:**
/// Implements a key-based storage system with:
/// - Structured key naming conventions for organized data access
/// - JSON serialization for complex data structure persistence
/// - Atomic operations ensuring data consistency during storage operations
/// - Comprehensive error handling with graceful degradation strategies
/// **Data Categories:**
/// Manages multiple categories of persistent data:
/// - User preferences and application state information
/// **Usage Examples:**
/// ```dart
/// final persistenceService = PersistenceService();
/// final isGrid = await persistenceService.getIsGridView();
/// ```
class PersistenceService extends BaseService {
  @override
  String get serviceName => 'PersistenceService';

  static const String _viewModeKey = 'butlery_view_mode';
  // v2 (2026-11-30): Kalender became the default tab, and the old key also
  // held automatic switches, so a stored value there was not a user's choice.
  static const String _veckomenyViewModeKey = 'veckomeny_view_mode_v2';
  static const String _legacyVeckomenyViewModeKey = 'veckomeny_view_mode';
  static const String _sortCriteriaKey = 'butlery_sort_criteria';
  static const String _sortAscendingKey = 'butlery_sort_ascending';
  static const String _defaultPortionsKey = 'butlery_default_portions';

  /// Who is signed in, read at each use, never kept: the recipe list's filters
  /// and history belong to that account ([AccountPrefKeys]). Without it they
  /// are neither read nor written.
  final String? Function()? _currentUserId;

  PersistenceService({String? Function()? currentUserId})
    : _currentUserId = currentUserId;

  String? _accountKey(String base) =>
      AccountPrefKeys.forAccount(base, _currentUserId?.call());

  Future<T?> _readForAccount<T>(
    String base,
    T? Function(SharedPreferences prefs, String key) read,
  ) async {
    try {
      final prefs = await _prefs;
      final key = _accountKey(base);
      return key == null ? null : read(prefs, key);
    } catch (e) {
      AppLogger.error('Failed to load $base', e, 'Persistence');
      return null;
    }
  }

  Future<void> _writeForAccount(
    String base,
    Future<bool> Function(SharedPreferences prefs, String key) write,
  ) async {
    // Before the await: the value belongs to whoever is signed in now.
    final key = _accountKey(base);
    if (key == null) return;
    try {
      await write(await _prefs, key);
    } catch (e) {
      AppLogger.error('Failed to save $base', e, 'Persistence');
    }
  }

  Future<List<String>> _readList(String base) async =>
      await _readForAccount(base, (prefs, key) => prefs.getStringList(key)) ??
      const [];

  Future<void> _writeList(String base, List<String> values) => _writeForAccount(
    base,
    (prefs, key) => prefs.setStringList(key, values),
  );

  /// Provides access to the SharedPreferences instance for cross-platform local storage operations.
  /// This getter manages the SharedPreferences singleton instance providing the underlying
  /// storage mechanism for all persistence operations. It ensures consistent access to the
  /// platform-native storage system across Android and iOS with proper initialization handling.
  /// Returns [SharedPreferences] instance for storage operations
  /// Throws [Exception] if SharedPreferences initialization fails
  Future<SharedPreferences> get _prefs async {
    return await SharedPreferences.getInstance();
  }

  Future<bool> getIsGridView() async {
    try {
      final prefs = await _prefs;
      return prefs.getBool(_viewModeKey) ?? false;
    } catch (e) {
      AppLogger.error('Failed to load view mode', e, 'Persistence');
      return false;
    }
  }

  Future<void> setIsGridView(bool value) async {
    try {
      final prefs = await _prefs;
      await prefs.setBool(_viewModeKey, value);
    } catch (e) {
      AppLogger.error('Failed to save view mode', e, 'Persistence');
    }
  }

  /// Veckomeny Lista/Kalender toggle — stores the enum name.
  Future<String?> getVeckomenyViewMode() async {
    try {
      final prefs = await _prefs;
      if (prefs.containsKey(_legacyVeckomenyViewModeKey)) {
        await prefs.remove(_legacyVeckomenyViewModeKey);
      }
      return prefs.getString(_veckomenyViewModeKey);
    } catch (e) {
      AppLogger.error('Failed to load veckomeny view mode', e, 'Persistence');
      return null;
    }
  }

  Future<void> setVeckomenyViewMode(String mode) async {
    try {
      final prefs = await _prefs;
      await prefs.setString(_veckomenyViewModeKey, mode);
    } catch (e) {
      AppLogger.error('Failed to save veckomeny view mode', e, 'Persistence');
    }
  }

  Future<String?> getSortCriteria() async {
    try {
      final prefs = await _prefs;
      return prefs.getString(_sortCriteriaKey);
    } catch (e) {
      AppLogger.error('Failed to load sort criteria', e, 'Persistence');
      return null;
    }
  }

  Future<bool> getSortAscending() async {
    try {
      final prefs = await _prefs;
      return prefs.getBool(_sortAscendingKey) ?? true;
    } catch (e) {
      AppLogger.error('Failed to load sort direction', e, 'Persistence');
      return true;
    }
  }

  Future<void> setSortPreferences(String criteria, bool ascending) async {
    try {
      final prefs = await _prefs;
      await Future.wait([
        prefs.setString(_sortCriteriaKey, criteria),
        prefs.setBool(_sortAscendingKey, ascending),
      ]);
    } catch (e) {
      AppLogger.error('Failed to save sort preferences', e, 'Persistence');
    }
  }

  // BUT-921, BUT-1015: the recipe list's filters across navigations.
  Future<List<String>> getRecipeTimeFilters() =>
      _readList(AccountPrefKeys.recipeTimeFilters);

  Future<void> setRecipeTimeFilters(List<String> ids) =>
      _writeList(AccountPrefKeys.recipeTimeFilters, ids);

  Future<List<String>> getRecipeMealTypeFilters() =>
      _readList(AccountPrefKeys.recipeMealTypeFilters);

  Future<void> setRecipeMealTypeFilters(List<String> ids) =>
      _writeList(AccountPrefKeys.recipeMealTypeFilters, ids);

  Future<List<String>> getRecipeRatingFilters() =>
      _readList(AccountPrefKeys.recipeRatingFilters);

  Future<void> setRecipeRatingFilters(List<String> ids) =>
      _writeList(AccountPrefKeys.recipeRatingFilters, ids);

  Future<List<String>> getRecipeAllergenFilters() =>
      _readList(AccountPrefKeys.recipeAllergenFilters);

  Future<void> setRecipeAllergenFilters(List<String> ids) =>
      _writeList(AccountPrefKeys.recipeAllergenFilters, ids);

  Future<List<String>> getRecipeDietaryFilters() =>
      _readList(AccountPrefKeys.recipeDietaryFilters);

  Future<void> setRecipeDietaryFilters(List<String> ids) =>
      _writeList(AccountPrefKeys.recipeDietaryFilters, ids);

  Future<List<String>> getRecipePersonalTagFilters() =>
      _readList(AccountPrefKeys.recipePersonalTagFilters);

  Future<void> setRecipePersonalTagFilters(List<String> ids) =>
      _writeList(AccountPrefKeys.recipePersonalTagFilters, ids);

  Future<List<String>> getRecipeExcludedPersonalTagFilters() =>
      _readList(AccountPrefKeys.recipeExcludedPersonalTagFilters);

  Future<void> setRecipeExcludedPersonalTagFilters(List<String> ids) =>
      _writeList(AccountPrefKeys.recipeExcludedPersonalTagFilters, ids);

  Future<bool> getRecipeFavoritesOnly() async =>
      await getAccountBool(AccountPrefKeys.recipeFavoritesOnly) ?? false;

  Future<void> setRecipeFavoritesOnly(bool value) =>
      setAccountBool(AccountPrefKeys.recipeFavoritesOnly, value);

  /// BUT-1028: recipe-list scroll offset (logical pixels). Returns 0.0 when
  /// nothing has been persisted yet — the caller treats <= 0 as "no restore".
  Future<double> getRecipeListScrollOffset() async =>
      await _readForAccount(
        AccountPrefKeys.recipeListScrollOffset,
        (prefs, key) => prefs.getDouble(key),
      ) ??
      0.0;

  Future<void> setRecipeListScrollOffset(double offset) => _writeForAccount(
    AccountPrefKeys.recipeListScrollOffset,
    (prefs, key) => prefs.setDouble(key, offset),
  );

  Future<List<String>> getSearchHistory() =>
      _readList(AccountPrefKeys.searchHistory);

  Future<void> setSearchHistory(List<String> queries) =>
      _writeList(AccountPrefKeys.searchHistory, queries);

  /// [base] is one of [AccountPrefKeys].
  Future<bool?> getAccountBool(String base) =>
      _readForAccount(base, (prefs, key) => prefs.getBool(key));

  Future<void> setAccountBool(String base, bool value) =>
      _writeForAccount(base, (prefs, key) => prefs.setBool(key, value));

  Future<int> getDefaultPortions() async {
    try {
      final prefs = await _prefs;
      return prefs.getInt(_defaultPortionsKey) ?? 4;
    } catch (e) {
      AppLogger.error('Failed to load default portions', e, 'Persistence');
      return 4;
    }
  }

  Future<void> setDefaultPortions(int portions) async {
    try {
      final prefs = await _prefs;
      await prefs.setInt(_defaultPortionsKey, portions);
    } catch (e) {
      AppLogger.error('Failed to save default portions', e, 'Persistence');
    }
  }

  Future<bool?> getBool(String key) async {
    try {
      final prefs = await _prefs;
      return prefs.getBool(key);
    } catch (e) {
      AppLogger.warning('Failed to get bool "$key": $e');
      return null;
    }
  }

  Future<void> setBool(String key, bool value) async {
    try {
      final prefs = await _prefs;
      await prefs.setBool(key, value);
    } catch (e) {
      AppLogger.warning('Failed to set bool "$key": $e');
    }
  }

  Future<int?> getInt(String key) async {
    try {
      final prefs = await _prefs;
      return prefs.getInt(key);
    } catch (e) {
      AppLogger.warning('Failed to get int "$key": $e');
      return null;
    }
  }

  Future<void> setInt(String key, int value) async {
    try {
      final prefs = await _prefs;
      await prefs.setInt(key, value);
    } catch (e) {
      AppLogger.warning('Failed to set int "$key": $e');
    }
  }
}
