import 'package:butlery/repositories/interfaces/repository.dart';
import 'package:butlery/models/search/search_result.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/avatar_write_outcome.dart';
import 'package:butlery/models/menu/menu_wish.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/profile_field.dart';
export 'package:butlery/models/profile_field.dart';

/// What `setHomeHousehold` answered: whether the stored choice changed, and
/// how many of the old household's weeks were copied to the person's own.
typedef HomeHouseholdChange = ({bool changed, int weeksCopied});

/// The consent behind the stored allergen list was given or withdrawn on
/// another device since the edit's list was read; nothing was written.
class AllergenConsentChangedException implements Exception {
  const AllergenConsentChangedException(this.stored);

  /// What the server holds.
  final UserAllergenPreferences stored;

  @override
  String toString() => 'AllergenConsentChangedException';
}

/// Repository interface for user profile data operations and management.
/// This interface extends the base Repository pattern to provide specialized
/// user profile operations including profile management, statistics tracking,
/// notification settings, and social features integration. It manages user
/// data persistence and synchronization across the Butlery social platform.
/// **Key User Operations:**
/// - **Profile Management**: CRUD operations for user profiles and settings
/// - **Statistics Tracking**: Friend counts, recipe metrics, and activity stats
/// - **Notification Management**: FCM token handling and notification preferences
/// - **Search and Discovery**: User search and profile discovery features
/// - **Social Integration**: Base user document management for social features
/// - **Online Status**: Real-time presence and availability tracking
/// **Social Platform Integration:**
/// This repository serves as the foundation for social features by managing
/// user profiles that integrate with friends, groups, and sharing systems.
/// It ensures consistent user data across all social interactions.
/// **Firebase Integration:**
/// Manages user profiles in Firestore with proper indexing for search and
/// discovery features. Also handles FCM token management for push notifications
/// and maintains user presence information for social features.
/// **Usage Examples:**
/// ```dart
/// final userRepo = ServiceLocator.get<UserRepository>();
/// // Create or update user profile
/// final profile = UserProfile(
///   id: currentUserId,
///   displayName: 'John Doe',
///   email: 'john@example.com',
/// );
/// await userRepo.saveProfile(profile, fields: ProfileField.all);
/// // Search for users
/// final searchResults = await userRepo.searchProfiles('john');
/// for (final user in searchResults) {
///   displayUserCard(user);
/// }
/// // Update notification settings
/// await userRepo.updateNotificationSettings(userId, true);
/// await userRepo.updateFCMToken(userId, fcmToken);
/// ```
abstract class UserRepository extends Repository<UserProfile> {
  /// Persist the given profile (create or update), writing only the keys of
  /// [fields] (BUT-2513). A field the save did not change must be left out:
  /// this device's copy can be older than the server's, and after a failed
  /// settings read its settings are empty. The first save of a new profile
  /// passes [ProfileField.all].
  Future<void> saveProfile(
    UserProfile profile, {
    required Set<ProfileField> fields,
  });

  /// Gives the own profile the search words of its name when they are missing
  /// or belong to another name (BUT-2614). This device's copy only decides
  /// whether to ask; the words are made from the name the server holds, so a
  /// former name is not published again. Throws without a connection when
  /// there is something to ask.
  Future<void> fillOwnNameWordPrefixes(String userId);

  /// Sets the profile picture to [url] only if the profile still holds
  /// [expected] (what the user was looking at when they chose the new one),
  /// in one transaction, writing nothing but `avatarUrl`. Needs the server:
  /// offline it throws, so a caller that must not guess retries later.
  Future<AvatarWriteOutcome> setAvatarIfUnchanged(
    String userId, {
    required String? expected,
    required String url,
  });

  /// Fetch a profile by id.
  Future<UserProfile?> fetchProfile(String userId);

  /// Whether the signed-in user's private settings document exists. A missing
  /// public profile can sit beside saved settings (BUT-2515); the caller
  /// that re-creates the profile must then leave those settings alone.
  /// Throws when the server cannot be reached.
  Future<bool> settingsDocumentExists(String userId);

  /// Authoritative SERVER read of a user's current `isSearchable` flag from
  /// public_profiles — deliberately NOT cache-first (see the implementation).
  ///
  /// BUT-1637: [UserService.createOrUpdateProfile] uses this to decide whether
  /// to restore a minor's opt-in after a save writes
  /// `public_profiles.isSearchable` (the [UserProfile.toFirestore] chokepoint).
  /// A cache-first read could report a stale `true` after the user opted out on
  /// another device, which would let an unrelated save silently re-grant
  /// discoverability they turned off. Returns false for a missing doc; throws
  /// on an unreachable server (callers fail closed → treat as not searchable).
  Future<bool> fetchPersistedSearchable(String userId);

  /// Fetch multiple profiles by their ids.
  Future<List<UserProfile>> fetchProfiles(List<String> userIds);

  /// Update statistics for a profile.
  Future<void> updateProfileStats(String userId, {int? friendsCount});

  /// Update the online status for a user.
  Future<void> updateOnlineStatus(String userId, bool isOnline);

  /// Search for profiles matching a query.
  Future<List<UserProfile>> searchProfiles(String query);

  /// Like [searchProfiles] but carries a `failed` flag (BUT-1442): true when
  /// the backend did not answer the whole search and nobody was found, or no
  /// name query was answered at all, so callers can show a degraded notice
  /// instead of a neutral "no results" state. A zero-match search that was
  /// answered in full has `failed == false`. [searchProfiles] delegates to this and returns `.hits`.
  Future<SearchResult<UserProfile>> searchProfilesResult(String query);

  /// Check if a display name is available
  Future<bool> isDisplayNameAvailable(String displayName);

  /// Update FCM token for push notifications
  Future<void> updateFCMToken(String userId, String token);

  /// Update notification settings
  Future<void> updateNotificationSettings(String userId, bool enabled);

  /// Store the app language so the server can write pushes in it.
  Future<void> updatePreferredLocale(String userId, String localeCode);

  /// Clear FCM token (e.g., on logout)
  Future<void> clearFCMToken(String userId);

  /// Ensure base user document exists in 'users' collection for friends system
  Future<void> ensureBaseUserDocument(String userId);

  /// BUT-2481: when the owner last signed out their other devices, or null.
  /// One read of `users/{userId}`; the field is written by the server only.
  Future<DateTime?> fetchSessionsRevokedAt(String userId);

  /// Update allergen preferences for a user, and in the SAME write every
  /// allergen share of theirs in [sharedCopies] (DPIA R4, BUT-2267): either
  /// both land or neither does, so a household never filters on a list its
  /// owner has already changed.
  ///
  /// [replaces] is the list the edit was built on. Throws
  /// [AllergenConsentChangedException] when the stored consent is neither that
  /// list's nor [preferences]' own, so an old copy on another device cannot
  /// undo a withdrawal or empty a list. Null, for a withdrawal, overwrites
  /// whatever is stored.
  Future<void> updateAllergenPreferences(
    String userId,
    UserAllergenPreferences preferences, {
    required UserAllergenPreferences? replaces,
    List<HouseholdAllergenShare> sharedCopies = const [],
  });

  /// The evidence that the user gave or withdrew consent to storing their own
  /// allergen list (BUT-2569). Kept apart from the list, because withdrawing
  /// erases the record stored with it. Best effort: never throws.
  Future<void> logOwnAllergenConsent(
    String userId, {
    required bool granted,
    String? version,
  });

  /// BUT-1220: persist the one-time activity-feed hint flag with a targeted
  /// single-field `update()` — never a full-document set. A background/automatic
  /// profile mutation must not clobber fields owned by other writers
  /// (`friendsCount`, mutated by friend-creation transactions) or moderators
  /// (`isHidden`/`hiddenAt`), which a stale full-profile set would do.
  Future<void> markActivityFeedHintSeen(String userId);

  /// BUT-1050: persist the auto-add-bought-to-pantry preference with a targeted
  /// single-field set on the private settings sub-doc — never a full-document
  /// set (same clobber-safety reasoning as [markActivityFeedHintSeen]).
  Future<void> setAutoAddBoughtToPantry(String userId, bool enabled);

  /// BUT-1465: persist the household-allergen-filter opt-out with a targeted
  /// single-field set on the private settings sub-doc (same clobber-safety
  /// reasoning as [setAutoAddBoughtToPantry]). `enabled` = filter by the whole
  /// household's allergens; false = owner's allergens only.
  Future<void> setUseHouseholdAllergens(String userId, bool enabled);

  /// BUT-2362: persist the per-meal allergen choice with the same targeted
  /// single-field set as [setUseHouseholdAllergens].
  Future<void> setUseMealAllergenScope(String userId, bool enabled);

  /// BUT-2483: persist whether corrections may be sent, with a targeted
  /// single-field set in the private settings doc.
  Future<void> setShareFoodCorrections(String userId, bool enabled);

  /// Persist the nutrition portion size (Malin 2026-12-20) with a targeted
  /// single-field set in the private settings doc.
  Future<void> setPortionSize(String userId, PortionSize size);

  /// Persist the new-recipes-are-public preference with a targeted
  /// single-field set in the private settings doc.
  Future<void> setNewRecipesShowOnProfile(String userId, bool enabled);

  /// BUT-2490: persist the saved weekly rules ("Fasta dagar") as one field of
  /// the private settings doc, replacing the whole list.
  Future<void> setRecurringDayRules(
    String userId,
    List<RecurringDayRule> rules,
  );

  /// BUT-2529: persist the week menu's saved wishes as one field of the
  /// private settings doc, replacing the whole list.
  Future<void> setSavedMenuWishes(String userId, List<MenuWish> wishes);

  /// BUT-2529: persist the wish the last menu was generated from, as one
  /// field of the private settings doc.
  Future<void> setLastMenuWish(String userId, LastMenuWish wish);

  /// BUT-2221: a targeted
  /// `update()` of the flag and a server-stamped change time, which the rules
  /// require to travel together; a full profile save never carries either.
  Future<void> setShowNameOnSharedDishes(String userId, bool enabled);

  /// BUT-2561 del 5c: set or clear (null) "Mitt hem" through the
  /// `setHomeHousehold` callable. Throws
  /// the callable's `FirebaseFunctionsException` when it refuses or cannot be
  /// reached; only the signed-in user may set their own.
  Future<HomeHouseholdChange> setHomeHousehold(
    String userId,
    String? householdId,
  );

  /// BUT-1050: persist that the one-time "add bought items to pantry?" prompt
  /// has been shown, with a targeted single-field set on the private settings
  /// sub-doc.
  Future<void> markPantryAutoAddPrompted(String userId);

  /// Delete the `public_profiles/{userId}` document. GDPR Art. 17.
  /// Caller must own the profile (enforced via `validateOwnership`).
  Future<bool> deletePublicProfile(String userId);

  /// Delete the `users/{userId}` root document. GDPR Art. 17.
  /// Note: this targets the `users` collection (not `public_profiles`,
  /// where `collectionName` points). Caller must own the document.
  Future<bool> deleteUserRootDoc(String userId);

  /// BUT-1400: persist a Terms-of-Service acceptance record (`termsAcceptedAt`
  /// + `termsVersion`) on `users/{userId}`. Written once at account creation
  /// so we can demonstrate when, and to which ToS version, a user agreed —
  /// the accountability record the UI-only checkbox never produced. Caller
  /// must own the document (`validateSelfOperation`).
  Future<void> recordTermsAcceptance(String userId, String termsVersion);
}
