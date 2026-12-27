/// User profile service with 30-min caching, social discovery, real-time auth sync, and privacy controls.

import 'dart:async';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/error_sanitizer.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/models/search/search_result.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:butlery/models/avatar_write_outcome.dart';
import 'package:butlery/models/menu/menu_wish.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/family/own_allergen_share_mirror.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service/home_household_writer.dart';
import 'package:butlery/services/user_service/profile_cache.dart';
import 'package:butlery/services/user_service/profile_lookups.dart';
import 'package:butlery/services/user_service/own_profile_port.dart';
import 'package:butlery/services/user_service/own_allergen_list_base.dart';
import 'package:butlery/services/user_service/own_allergen_settings_writer.dart';
import 'package:butlery/services/user_service/own_profile_loader.dart';
import 'package:butlery/services/user_service/profile_status_writer.dart';
import 'package:butlery/services/user_service/user_settings_writer.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/services/social/profile_searchability_service.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/mixins/firebase_service_mixin.dart';
import 'package:butlery/core/mixins/stream_management_mixin.dart';
import 'package:butlery/core/utils/validation_utils.dart';

class UserService extends ChangeNotifier
    with ErrorHandlingMixin, FirebaseServiceMixin, StreamManagementMixin
    implements
        OwnProfileReader,
        ProfileDirectory,
        OwnProfileEditor,
        ProfileSession {
  final UserRepository _repository;
  final AuthRepository _authRepository;
  final FirestoreRepository _firestoreRepository;

  final PermissionService Function() _permissionService;
  final ProfileSearchabilityService? Function() _profileSearchability;
  final OwnAllergenShareMirror _allergenShareMirror;

  UserService({
    required UserRepository repository,
    required AuthRepository authRepository,
    required FirestoreRepository firestoreRepository,
    required PermissionService Function() permissionService,
    required ProfileSearchabilityService? Function() profileSearchability,
    required OwnAllergenShareMirror allergenShareMirror,
  }) : _repository = repository,
       _authRepository = authRepository,
       _firestoreRepository = firestoreRepository,
       _permissionService = permissionService,
       _profileSearchability = profileSearchability,
       _allergenShareMirror = allergenShareMirror;

  @override
  FirestoreRepository get firestoreRepository => _firestoreRepository;

  /// BUT-1400: current Terms-of-Service version. Single source of truth for
  /// the per-user acceptance record — mirrors the `Version:` header in
  /// `assets/legal/terms_of_service_{en,sv}.md`. Bump both together when the
  /// ToS text changes so the stored `termsVersion` stays meaningful.
  static const String currentTermsVersion = '1.7';

  // Cache for performance (30 minutes)
  UserProfile? _currentUserProfile;
  final ProfileCache _cache = ProfileCache();
  late final ProfileLookups _lookups = ProfileLookups(
    repository: _repository,
    authRepository: _authRepository,
    cache: _cache,
  );
  late final OwnProfilePort _port = OwnProfilePort(
    userId: () => currentUserId,
    readProfile: () => _currentUserProfile,
    writeProfile: (profile) => _currentUserProfile = profile,
    cacheProfile: _cacheProfile,
    notifyListeners: notifyListeners,
    setError: _setError,
    clearError: _clearError,
    setLoading: _setLoading,
    hasError: () => hasError,
    setTermsPending: (pending) => _termsPending = pending,
  );
  late final OwnProfileLoader _loader = OwnProfileLoader(
    port: _port,
    repository: _repository,
    authRepository: _authRepository,
    settings: _settings,
  );
  late final UserSettingsWriter _settings = UserSettingsWriter(
    port: _port,
    repository: _repository,
    profileSearchability: _profileSearchability,
  );
  late final OwnAllergenSettingsWriter _allergens = OwnAllergenSettingsWriter(
    port: _port,
    repository: _repository,
    shareMirror: _allergenShareMirror,
  );
  late final ProfileStatusWriter _status = ProfileStatusWriter(
    port: _port,
    repository: _repository,
    authRepository: _authRepository,
  );
  late final HomeHouseholdWriter _home = HomeHouseholdWriter(
    port: _port,
    repository: _repository,
  );

  // State
  bool _isLoading = false;
  bool _isInitialized = false;
  String? _error;

  /// BUT-1322: "not passed" sentinel for nullable [createOrUpdateProfile]
  /// fields where an explicit null is a meaningful value (clear-to-default).
  static const Object _unset = Object();

  /// BUT-1322 (review): public alias of the sentinel so an editing surface can
  /// say "leave householdSize untouched" on a save where the user never edited
  /// it. Passing the current in-memory value instead would wipe the stored
  /// setting whenever the settings sub-doc read was degraded (fetchProfile
  /// swallows a failed sub-doc fetch into null).
  static const Object householdSizeUntouched = _unset;

  /// "Leave the profile picture as it is": the default of [createOrUpdateProfile]'s
  /// `avatarUrl`, so a save that is about something else neither clears the
  /// picture nor writes the copy this device holds back over a newer one.
  static const Object avatarUntouched = _unset;

  /// "Leave this field as it is" for `cookingSkillLevel`, `cuisineAffinities`
  /// and `bio`, where null (or an empty list) is the user clearing it
  /// (BUT-2509).
  static const Object profileFieldUntouched = _unset;

  bool _termsPending = false;

  @override
  bool get termsPending => _termsPending;

  // Getters
  @override
  UserProfile? get currentUserProfile => _currentUserProfile;
  @override
  bool get isLoading => _isLoading;
  @override
  String? get error => _error;
  @override
  bool get hasError => _error != null;
  @override
  String? get currentUserId => _permissionService().currentUserId;

  @override
  String? get profileDisplayName {
    final profileName = _currentUserProfile?.displayName;
    return (profileName != null && profileName.isNotEmpty) ? profileName : null;
  }

  @override
  String get attributionDisplayName => profileDisplayName.orEmpty();

  @override
  String? get profileAvatarUrl {
    final url = _currentUserProfile?.avatarUrl;
    return (url != null && url.isNotEmpty) ? url : null;
  }

  @override
  String? get currentDisplayName {
    final profileName = _currentUserProfile?.displayName;
    if (profileName != null && profileName.isNotEmpty) return profileName;
    final authName = _authRepository.currentUser?.displayName;
    return (authName != null && authName.isNotEmpty) ? authName : null;
  }

  @override
  UserAllergenPreferences get allergenPreferences =>
      _currentUserProfile?.allergenPreferences ??
      UserAllergenPreferences.defaults;

  @override
  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;
    AppLogger.info('🔄 Initialiserar UserService...');

    // Listen to auth state changes with StreamManagementMixin
    listenToStream(
      _authRepository.authStateChanges(),
      (user) {
        if (user != null) {
          _loader.loadCurrentUserProfileShared();
        } else {
          _currentUserProfile = null;
          _termsPending = false;
          _cache.clear();
          notifyListeners();
        }
      },
      name: 'auth_state_changes',
    );

    // Load current user if already authenticated
    if (_authRepository.currentUser != null) {
      await _loader.loadCurrentUserProfileShared();
    }
  }

  @override
  Future<UserProfile?> createOrUpdateProfile({
    required String displayName,
    Object? avatarUrl = _unset,
    bool? isSearchable,
    bool? allowEmailSearch,
    Object? cookingSkillLevel = _unset,
    Object? cuisineAffinities = _unset,
    Object? bio = _unset,
    bool? showOnlineStatus,
    bool? shareActivityToFeed,
    Map<String, bool>? activityFeedEventTypes,
    Object? householdSize = _unset,
    bool newProfileCompletedOnboarding = false,
  }) => _loader.createOrUpdateProfile(
    displayName: displayName,
    avatarUrl: avatarUrl,
    isSearchable: isSearchable,
    allowEmailSearch: allowEmailSearch,
    cookingSkillLevel: cookingSkillLevel,
    cuisineAffinities: cuisineAffinities,
    bio: bio,
    showOnlineStatus: showOnlineStatus,
    shareActivityToFeed: shareActivityToFeed,
    activityFeedEventTypes: activityFeedEventTypes,
    householdSize: householdSize,
    newProfileCompletedOnboarding: newProfileCompletedOnboarding,
  );

  /// BUT-1629: set a MINOR's search discoverability through the audited
  /// `setProfileSearchability` callable — the only path that works, since
  /// firestore.rules denies the client write and [UserProfile.toFirestore]
  /// zeroes the field. Keeps the cached profile in step with the server so a
  /// later save re-asserts the right value rather than a stale one.
  ///
  /// Returns the value the server stored, or null when the call failed (the
  /// caller should leave the toggle where it was and surface [error]).
  @override
  Future<bool?> setMinorSearchable(bool value) =>
      _settings.setMinorSearchable(value);

  @override
  Future<bool> setShowNameOnSharedDishes(bool enabled) =>
      _settings.setShowNameOnSharedDishes(enabled);

  @override
  Future<List<UserProfile>> searchUsers(String query) async =>
      (await searchUsersResult(query)).hits;

  @override
  Future<SearchResult<UserProfile>> searchUsersResult(String query) async {
    if (ValidationUtils.isNullOrWhitespace(query)) {
      return const SearchResult(
        hits: [],
        totalHits: 0,
        page: 0,
        totalPages: 1,
        processingTimeMs: 0,
      );
    }

    _setLoading(true);
    _clearError();

    try {
      final result = await _repository.searchProfilesResult(query);

      for (final profile in result.hits) {
        _cacheProfile(profile.uid, profile);
      }

      return result;
    } catch (e, stackTrace) {
      AppLogger.error('Search users failed: $e', stackTrace);
      _setError(sanitizeErrorForUser(e));
      return const SearchResult.failure();
    } finally {
      _setLoading(false);
    }
  }

  @override
  Future<UserProfile?> getUserProfile(String userId) =>
      _lookups.getUserProfile(userId);

  @override
  Future<ProfileBatchLookup> getUserProfiles(List<String> userIds) =>
      _lookups.getUserProfiles(userIds);

  @override
  Future<bool> isDisplayNameAvailable(String displayName) =>
      _lookups.isDisplayNameAvailable(displayName);

  @override
  Future<ProfileLookup> lookupUserProfile(String userId) =>
      _lookups.lookupUserProfile(userId);

  @override
  Future<void> updateOnlineStatus(bool isOnline) =>
      _status.updateOnlineStatus(isOnline);

  @override
  Future<void> updateProfileStats({int? friendsCount}) =>
      _status.updateProfileStats(friendsCount: friendsCount);

  /// BUT-916: the terms step's "Skapa konto". The acceptance is recorded
  /// first and awaited (not the best-effort record of an e-mail sign-up),
  /// then the profile is made with the name the user confirmed. False when
  /// either write failed; [error] then says so and nothing is half-made
  /// that would let the next load skip the step without a record.
  @override
  Future<bool> acceptProviderTerms({required String displayName}) =>
      _loader.acceptProviderTerms(displayName: displayName);

  @override
  Future<void> retryLoadProfile() => _loader.retryLoadProfile();

  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  void _setError(String message) {
    _error = message;
    notifyListeners();
  }

  @override
  void resetForLogout() {
    _isInitialized = false;
    _termsPending = false;
    _currentUserProfile = null;
    _cache.clear();
    _clearError();
  }

  void _clearError() {
    _error = null;
  }

  void _cacheProfile(String userId, UserProfile profile) =>
      _cache.put(userId, profile);

  @override
  void clearError() {
    _clearError();
    notifyListeners();
  }

  @override
  Future<void> updateFCMToken(String token) => _status.updateFCMToken(token);

  @override
  Future<void> updatePreferredLocale(
    String localeCode, {
    bool onlyIfUnset = false,
  }) => _settings.updatePreferredLocale(localeCode, onlyIfUnset: onlyIfUnset);

  @override
  Future<void> updateNotificationSettings(bool enabled) =>
      _settings.updateNotificationSettings(enabled);

  @override
  Future<bool> updateAllergenPreferences(
    UserAllergenPreferences preferences, {
    required OwnAllergenListBase builtOn,
  }) => _allergens.update(preferences, builtOn: builtOn);

  @override
  Future<bool> withdrawAllergenConsent() => _allergens.withdraw();

  @override
  Future<AvatarWriteOutcome> setQueuedAvatar({
    required String? expected,
    required String url,
  }) => _status.setQueuedAvatar(expected: expected, url: url);

  @override
  Future<void> markOnboardingComplete() => _status.markOnboardingComplete();

  @override
  Future<void> setAutoAddToPantry(bool enabled) =>
      _settings.setAutoAddToPantry(enabled);

  @override
  Future<void> setUseHouseholdAllergens(bool enabled) =>
      _settings.setUseHouseholdAllergens(enabled);

  @override
  Future<void> setUseMealAllergenScope(bool enabled) =>
      _settings.setUseMealAllergenScope(enabled);

  @override
  Future<void> setShareFoodCorrections(bool enabled) =>
      _settings.setShareFoodCorrections(enabled);

  @override
  Future<void> setPortionSize(PortionSize size) =>
      _settings.setPortionSize(size);

  @override
  Future<bool> setNewRecipesShowOnProfile(bool enabled) =>
      _settings.setNewRecipesShowOnProfile(enabled);

  @override
  Future<bool> setRecurringDayRules(List<RecurringDayRule> rules) =>
      _settings.setRecurringDayRules(rules);

  @override
  void usualWeeksSaved(String userId, SavedUsualWeeks saved) =>
      _settings.usualWeeksSaved(userId, saved);

  @override
  Future<bool> setSavedMenuWishes(List<MenuWish> wishes) =>
      _settings.setSavedMenuWishes(wishes);

  @override
  Future<void> rememberLastMenuWish(LastMenuWish wish) =>
      _settings.rememberLastMenuWish(wish);

  @override
  Future<void> markPantryAutoAddPrompted() =>
      _settings.markPantryAutoAddPrompted();

  @override
  Future<HomeHouseholdChange> setHomeHousehold(String? householdId) =>
      _home.setHomeHousehold(householdId);

  @override
  Future<void> markActivityFeedHintSeen() =>
      _settings.markActivityFeedHintSeen();

  /// Complete onboarding with preferences in a single atomic write.
  /// [onboardingSkippedAt] records a skip.
  ///
  /// BUT-1386 (ADR-0002): `birthYear` is NO LONGER written here. The
  /// `verifySignupAge` Cloud Function is the sole authority for the age gate
  /// and the only writer of birthYear (firestore.rules deny client writes of
  /// it). The onboarding ViewModel calls that CF before this method.
  @override
  Future<void> completeOnboardingWithPreferences(
    UserAllergenPreferences? preferences, {
    DateTime? onboardingSkippedAt,
    bool isMinor = false,
    bool isVerifiedAdult = false,
  }) => _status.completeOnboardingWithPreferences(
    preferences,
    onboardingSkippedAt: onboardingSkippedAt,
    isMinor: isMinor,
    isVerifiedAdult: isVerifiedAdult,
  );

  @override
  Future<void> clearFCMToken() => _status.clearFCMToken();

  @override
  void clearCache() {
    _cache.clear();
    AppLogger.info('🗑️ Profil-cache rensad');
  }

  @override
  Future<void> dispose() async {
    await disposeStreamResources();
    clearCache();
    super.dispose();
  }
}
