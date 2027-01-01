// lib/repositories/firebase/firebase_user_repository.dart

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:butlery/repositories/firebase/startup_account_fields.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/avatar_write_outcome.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/menu/menu_wish.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/models/search/search_result.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/modules/user_root_deletion_mixin.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/core/utils/later_name_words.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/extensions/iterable_extensions.dart';

/// Firebase Firestore implementation for user profile management and social discovery.
/// This repository implements the [UserRepository] interface using Firebase Firestore,
/// managing user profiles in the `public_profiles` collection with comprehensive search,
/// statistics tracking, and notification management. It provides the foundation for
/// social features while maintaining privacy and security controls.
/// **Architecture Design:**
/// Extends [BaseFirebaseRepository] to eliminate 45 lines of duplicate CRUD code while
/// providing specialized user profile operations. Uses the `public_profiles` collection
/// for searchable user data and integrates with authentication for security validation.
/// **Security and Privacy:**
/// - **Self-Operation Validation**: Users can only modify their own profiles and settings
/// - **Permission Logging**: Comprehensive audit trail for all profile operations
/// - **Field Validation**: Ensures data integrity for required profile fields
/// - **Privacy Controls**: Supports searchable profiles and email search opt-in
/// - **FCM Security**: Validates token updates to prevent unauthorized access
/// **Search and Discovery:**
/// - **Name Search**: Efficient searchable display name indexing with `displayNameLower`
/// - **Email Search**: Optional email-based discovery with user consent
/// - **Fallback Search**: Graceful degradation when indexed search fails
/// - **Search Privacy**: Users can control searchability through `isSearchable` flag
/// - **Result Ranking**: Prioritizes exact matches and alphabetical ordering
/// **Profile Statistics:**
/// Tracks and maintains user statistics including friend counts,
/// and activity metrics for profile display and social features integration.
/// **Notification Integration:**
/// - **FCM Token Management**: Secure FCM token storage and updates for push notifications
/// - **Notification Settings**: User-controlled notification preferences
/// - **Token Cleanup**: Proper token cleanup on logout for security
/// - **Timestamp Tracking**: FCM token update timestamps for debugging
/// **Usage Examples:**
/// ```dart
/// final userRepo = FirebaseUserRepository(
///   authRepository: ServiceLocator.get<AuthRepository>(),
/// );
/// // Create/update profile with validation
/// final profile = UserProfile(
///   uid: currentUserId,
///   displayName: 'John Doe',
///   isSearchable: true,
/// );
/// await userRepo.saveProfile(profile, fields: ProfileField.all);
/// // Search for users
/// final results = await userRepo.searchProfiles('john');
/// // Update notifications
/// await userRepo.updateFCMToken(userId, fcmToken);
/// await userRepo.updateNotificationSettings(userId, true);
/// ```
class FirebaseUserRepository extends BaseFirebaseRepository<UserProfile>
    with UserRootDeletionMixin
    implements UserRepository {
  FirebaseUserRepository({
    super.firestore,
    AuthRepository? authRepository,
    super.auditRepository,
    super.timestampProvider,
    FirebaseFunctions? functions,
    FirebaseAuditRepository? consentAudit,
  }) : _injectedFunctions = functions,
       _consentAudit = consentAudit,
       super(authRepository: authRepository ?? FirebaseAuthRepository());

  /// Only for [logOwnAllergenConsent]. Apart from the inherited
  /// `auditRepository`, which the app leaves unset here because every profile
  /// write would then cost an audit row.
  final FirebaseAuditRepository? _consentAudit;

  // Resolved lazily so constructing the repo in a unit test without Firebase
  // never calls `FirebaseFunctions.instanceFor`.
  final FirebaseFunctions? _injectedFunctions;
  FirebaseFunctions? _functionsCache;
  FirebaseFunctions get _functions => _functionsCache ??=
      (_injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'europe-west1'));
  @override
  String get collectionName => FirestoreCollections.publicProfiles;

  @override
  UserProfile fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      UserProfile.fromMap(doc.id, doc.data()!);

  @override
  Map<String, dynamic> toFirestore(UserProfile entity) => entity.toFirestore();

  @override
  String getId(UserProfile entity) => entity.uid;

  DocumentReference<Map<String, dynamic>> _settingsDoc(String userId) =>
      firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreCollections.userSettings)
          .doc('preferences');

  @override
  Future<bool> validateCreatePermission(
    String userId,
    UserProfile entity,
  ) async {
    // Users can only create their own profile
    // This prevents users from creating fake profiles for other users
    return userId == entity.uid;
  }

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    UserProfile? entity,
  ) async {
    // Anyone authenticated can read public profiles (for social features)
    // This enables friend search, recipe sharing, and social discovery
    // Privacy is controlled via the isSearchable flag within the profile
    return true;
  }

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    UserProfile entity,
  ) async {
    // Users can only update their own profile
    // This prevents unauthorized profile modifications
    return userId == entity.uid && userId == resourceId;
  }

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async {
    // Users can only delete their own profile
    // This supports GDPR Article 17 (Right to Erasure)
    return userId == resourceId;
  }

  /// Create or update the current user's profile, writing only the keys of
  /// [fields]; see [UserRepository.saveProfile].
  @override
  Future<void> saveProfile(
    UserProfile profile, {
    required Set<ProfileField> fields,
  }) async {
    // Validate user is updating their own profile
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: profile.uid,
      operation: 'update profile',
    );

    // Validate required fields (uid is not in toFirestore, it's the document ID)
    validateRequiredFields(
      data: profile.toFirestore(),
      requiredFields: ['displayName'],
      resourceType: 'user_profile',
    );

    // BUT-1285: toFirestoreEditable() leaves out server-owned fields
    // (friendsCount, isHidden/hiddenAt, publicRecipeCount, birthYear), so the
    // rules' diff() guard never sees them change.
    final editable = profile.toFirestoreEditable()
      ..['displayNameLower'] = profile.displayName.toLowerCase()
      ..['displayNameWordPrefixes'] = LaterNameWords.prefixes(
        profile.displayName,
      );
    final data = ProfileField.publicPart(editable, fields);
    // BUT-2264: clears an address an older save left on the public document.
    data['email'] = FieldValue.delete();
    // A merge write keeps every key it does not name, so leaving a field out
    // keeps the stored value.
    final settings = ProfileField.settingsPart(
      profile.toPrivateSettings(),
      fields,
    );
    // BUT-2509: removes the copy of "Om mig" older apps kept here. It is not
    // published.
    settings['bio'] = FieldValue.delete();
    final writes = Future.wait([
      collection.doc(profile.uid).set(data, SetOptions(merge: true)),
      _settingsDoc(profile.uid).set(settings, SetOptions(merge: true)),
    ]);
    // A minor's save forces isSearchable:false and the caller then re-asserts
    // an opt-in through a callable; that must land after this write, so it
    // waits for the server (BUT-1629).
    if (profile.isMinor) {
      await writes;
    } else {
      await awaitOrLeaveQueued(
        writes,
        what: 'profile ${profile.uid.maskedUserId}',
      );
    }

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'update',
      granted: true,
    );
  }

  @override
  Future<void> fillOwnNameWordPrefixes(String userId) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'fill name search words',
    );
    final ref = collection.doc(userId);
    final cached = await ref.get(const GetOptions(source: Source.cache));
    if (_missingNameWordPrefixes(cached.data()) == null) return;
    // This device's copy can hold a name the person has since left behind on
    // another device, and every signed-in account can read what is written
    // here, so the words come from the name the server holds.
    final current = await ref.get(const GetOptions(source: Source.server));
    final prefixes = _missingNameWordPrefixes(current.data());
    if (prefixes == null) return;
    await awaitOrLeaveQueued(
      ref.update({'displayNameWordPrefixes': prefixes}),
      what: 'name search words',
    );
    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'fill_name_word_prefixes',
      granted: true,
    );
  }

  /// The words [profile] should hold for its name, or null when it holds them.
  static List<String>? _missingNameWordPrefixes(Map<String, dynamic>? profile) {
    // Only a findable profile is searched by these words; a guest's and a
    // hidden-from-search profile are left as they are.
    if (profile == null || profile['isSearchable'] != true) return null;
    final wanted = LaterNameWords.prefixes(
      SerializationUtils.safeString(profile, 'displayName'),
    );
    final stored = profile['displayNameWordPrefixes'];
    final upToDate = stored == null
        ? wanted.isEmpty
        : stored is List && listEquals<Object?>(stored, wanted);
    return upToDate ? null : wanted;
  }

  @override
  Future<AvatarWriteOutcome> setAvatarIfUnchanged(
    String userId, {
    required String? expected,
    required String url,
  }) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update profile picture',
    );
    final ref = collection.doc(userId);
    final outcome = await runTransactionWithNativeErrors<AvatarWriteOutcome>(
      firestore,
      (tx) async {
        final snap = await tx.get(ref);
        final data = snap.data();
        if (!snap.exists || data == null) return AvatarWriteOutcome.accountGone;
        final held = _nonEmpty(data['avatarUrl']);
        if (held == url) return AvatarWriteOutcome.alreadySet;
        if (held != _nonEmpty(expected)) return AvatarWriteOutcome.superseded;
        // update(), never a merge-set: a profile that vanished meanwhile must
        // not be recreated from one field.
        tx.update(ref, {'avatarUrl': url});
        return AvatarWriteOutcome.set;
      },
    );
    if (outcome == AvatarWriteOutcome.set) {
      logPermissionCheck(
        userId: currentUser,
        resource: 'user_profile',
        operation: 'set_queued_avatar',
        granted: true,
      );
    }
    return outcome;
  }

  static String? _nonEmpty(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  @override
  Future<bool> settingsDocumentExists(String userId) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'read settings',
    );
    // Server only: a document never cached on this device reads as missing
    // offline, and the caller would then overwrite settings it cannot see.
    final snap = await _settingsDoc(
      userId,
    ).get(const GetOptions(source: Source.server));
    return snap.exists;
  }

  /// Fetch a profile by id. Returns `null` if it doesn't exist.
  ///
  /// Uses cache-first strategy since profile display is non-critical
  /// and profiles rarely change mid-session.
  @override
  Future<UserProfile?> fetchProfile(String userId) async {
    final profile = await readCacheFirst(userId);
    if (profile == null) return null;
    final currentUserId = authRepository.currentUser?.uid;
    if (currentUserId != null && currentUserId == userId) {
      try {
        final settingsDoc = await _settingsDoc(userId).get();
        if (_isPartialSettingsCopy(settingsDoc)) return profile;
        if (settingsDoc.exists && settingsDoc.data() != null) {
          final s = settingsDoc.data()!;
          return profile.copyWith(
            fcmToken: s['fcmToken'] as String?,
            fcmTokenUpdatedAt: SerializationUtils.parseDateTimeValue(
              s['fcmTokenUpdatedAt'],
            ),
            notificationsEnabled: s['notificationsEnabled'] as bool? ?? true,
            preferredLocale: s['preferredLocale'] as String?,
            allergenPreferences: s['allergenPreferences'] != null
                ? UserAllergenPreferences.fromOwnSettings(
                    s['allergenPreferences'] as Map<String, dynamic>,
                  )
                : null,
            hasCompletedOnboarding:
                s['hasCompletedOnboarding'] as bool? ?? false,
            // BUT-1220: the one-time activity-feed hint flag is persisted in
            // the private settings sub-doc (toPrivateSettings), not the public
            // profile doc, so it must be merged back here. Without this it
            // always read as the default false and the hint re-fired forever.
            hasSeenActivityFeedHint:
                s['hasSeenActivityFeedHint'] as bool? ?? false,
            // Written to this sub-doc by setAutoAddBoughtToPantry,
            // markPantryAutoAddPrompted and the onboarding skip; without the
            // merge they read as defaults after every login.
            autoAddBoughtToPantry: SerializationUtils.safeBool(
              s,
              'autoAddBoughtToPantry',
            ),
            pantryAutoAddPrompted: SerializationUtils.safeBool(
              s,
              'pantryAutoAddPrompted',
            ),
            onboardingSkippedAt: SerializationUtils.parseDateTimeValue(
              s['onboardingSkippedAt'],
            ),
            // BUT-1322: householdSize is a private preference persisted only
            // in this settings sub-doc (toPrivateSettings) — merge it back or
            // the portion-scaling default always reads null.
            householdSize: UserProfile.parseHouseholdSize(s['householdSize']),
            // BUT-2561 del 5c: "Mitt hem", written here only by the
            // setHomeHousehold callable.
            homeHouseholdId: UserProfile.parseHomeHouseholdId(
              s['homeHouseholdId'],
            ),
            usualWeeks: SavedUsualWeeks.of(s),
            // BUT-1465: the household-allergen-filter opt-out is written to the
            // settings sub-doc (setUseHouseholdAllergens) — merge it back or the
            // opt-out never survives a reload. safeBool (not `as bool?`) so a
            // non-bool stored value can't throw and skip the whole merge —
            // fail-safe default TRUE (filtering on) on any missing/unreadable value.
            useHouseholdAllergens: SerializationUtils.safeBool(
              s,
              'useHouseholdAllergens',
              defaultValue: true,
            ),
            // BUT-2362: same settings sub-doc, merged back the same way;
            // missing or unreadable reads as off.
            useMealAllergenScope: SerializationUtils.safeBool(
              s,
              'useMealAllergenScope',
            ),
            // Same settings sub-doc; missing or unreadable reads as on.
            shareFoodCorrections: SerializationUtils.safeBool(
              s,
              'shareFoodCorrections',
              defaultValue: true,
            ),
            // Same settings sub-doc; missing or unknown reads as normal.
            portionSize: PortionSize.parse(s['portionSize']),
            newRecipesShowOnProfile: SerializationUtils.safeBool(
              s,
              'newRecipesShowOnProfile',
            ),
            // BUT-2490: same settings sub-doc; an unreadable row is skipped.
            recurringDayRules: RecurringDayRules.fromDocument(s),
            // BUT-2529: same settings sub-doc, parsed as untrusted input.
            savedMenuWishes: MenuWishes.fromFirestoreList(
              s[MenuWishes.field],
            ),
            lastMenuWish: LastMenuWish.fromFirestore(s[LastMenuWish.field]),
            // BUT-674: isMinor lives ONLY on the private docs (root users/{uid}
            // for rules + this settings sub-doc, both CF-written, server-
            // authoritative) — it is deliberately NOT on the world-readable
            // public_profiles doc. So, like the hint flag above, it must be
            // merged back from settings here or the client's profile.isMinor
            // reads false forever and the analytics minimization never fires.
            isMinor: s['isMinor'] as bool? ?? false,
            // BUT-1663: provenance — these settings were genuinely read.
            settingsMerged: true,
          );
        }
        // No settings doc at all. That is not a failure: we looked, and this
        // user really has never written any preferences. An absent
        // allergenPreferences here IS a declaration, so mark it as read.
        return profile.copyWith(settingsMerged: true);
      } catch (e) {
        AppLogger.warning(
          'Failed to load private settings for ${userId.maskedUserId}: $e',
        );
        // BUT-1663: fall through WITHOUT settingsMerged. Swallowing this made a
        // failed read look identical to "the user never set anything" — every
        // settings-backed field, allergenPreferences included, is null either
        // way. The public profile is still worth returning (callers render it
        // fine), but nothing may read its null allergen set as a declaration.
      }
    }
    return profile;
  }

  /// Whether the device holds only this user's own later changes, not the
  /// document: a merge write on a document that was never cached leaves a copy
  /// with the written keys alone. A whole copy has the allergen key, written
  /// with a new profile even when null, or the server's `isMinor`.
  static bool _isPartialSettingsCopy(
    DocumentSnapshot<Map<String, dynamic>> settings,
  ) {
    if (!settings.metadata.isFromCache) return false;
    final data = settings.data();
    return data == null ||
        !(data.containsKey('allergenPreferences') ||
            data.containsKey('isMinor'));
  }

  @override
  Future<bool> fetchPersistedSearchable(String userId) async {
    // BUT-1637: authoritative, SERVER-source read of the caller's current
    // discoverability — deliberately NOT cache-first. UserService gates the
    // post-save re-assert of a minor's opt-in on this: a cache-first read could
    // report a stale `true` after the user opted out on another device (no
    // snapshot listener keeps the local cache synced), which would let an
    // unrelated profile save silently re-grant discoverability they turned off.
    // Reading from the server closes that hole; on an unreachable server this
    // throws and the caller fails closed (treats the minor as not searchable).
    final doc = await getCollectionRef()
        .doc(userId)
        .get(const GetOptions(source: Source.server));
    return doc.data()?['isSearchable'] == true;
  }

  /// Fetch multiple profiles in batches (Firestore `whereIn` cap).
  @override
  Future<List<UserProfile>> fetchProfiles(List<String> userIds) async {
    if (userIds.isEmpty) return [];

    final results = <UserProfile>[];

    for (final batch in userIds.chunked(kFirestoreWhereInLimit)) {
      final query = await collection
          .where(FieldPath.documentId, whereIn: batch)
          .get();
      for (final doc in query.docs) {
        results.add(fromFirestore(doc));
      }
    }

    return results;
  }

  /// Update profile statistics such as friend count.
  @override
  Future<void> updateProfileStats(String userId, {int? friendsCount}) async {
    // Validate user is updating their own stats
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update profile stats',
    );

    final updates = <String, dynamic>{};
    if (friendsCount != null) updates['friendsCount'] = friendsCount;

    if (updates.isNotEmpty) {
      await awaitOrLeaveQueued(
        collection.doc(userId).update(updates),
        what: 'profile stats',
      );

      logPermissionCheck(
        userId: currentUser,
        resource: 'user_profile',
        operation: 'update_stats',
        granted: true,
        details: 'Updated: ${updates.keys.join(', ')}',
      );
    }
  }

  /// Update the online status for a user.
  @override
  Future<void> updateOnlineStatus(String userId, bool isOnline) async {
    // Validate user is updating their own status
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update online status',
    );

    await collection.doc(userId).update({
      'isOnline': isOnline,
      'lastActiveAt': timestampProvider.serverTimestamp(),
    });

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'update_online_status',
      granted: true,
    );
  }

  @override
  Future<List<UserProfile>> searchProfiles(String query) async =>
      (await searchProfilesResult(query)).hits;

  /// Profiles whose name holds [normalizedQuery] at the start of a word after
  /// the first, which the search on `displayNameLower` cannot find. At most
  /// [room] documents are read. The stored prefixes only find candidates; the
  /// name itself decides, so nobody can be found by a name they do not show.
  Future<({List<DocumentSnapshot<Map<String, dynamic>>> docs, bool failed})>
  _laterNameWordDocs(
    String normalizedQuery, {
    required int room,
  }) async {
    final prefix = LaterNameWords.searchPrefix(normalizedQuery);
    if (room <= 0 || prefix == null || normalizedQuery.contains('@')) {
      return (
        docs: const <DocumentSnapshot<Map<String, dynamic>>>[],
        failed: false,
      );
    }
    try {
      final found = await collection
          .where('isSearchable', isEqualTo: true)
          .where('displayNameWordPrefixes', arrayContains: prefix)
          .limit(room)
          .get();
      return (
        docs: [
          for (final doc in found.docs)
            if (LaterNameWords.matches(
              SerializationUtils.safeString(doc.data(), 'displayName'),
              normalizedQuery,
            ))
              doc,
        ],
        failed: found.metadata.isFromCache,
      );
    } catch (e) {
      AppLogger.warning('searchProfiles: Search on later names failed: $e');
      return (
        docs: const <DocumentSnapshot<Map<String, dynamic>>>[],
        failed: true,
      );
    }
  }

  /// Search for users by display name or email. Carries `failed` so callers
  /// can show a degraded notice instead of "no results": set when every name
  /// query errored (BUT-1442), and when nothing was found and any part of the
  /// search went unanswered (BUT-2723), since "nobody matched" is then unknown.
  @override
  Future<SearchResult<UserProfile>> searchProfilesResult(String query) async {
    const int limit = 20;
    if (query.trim().isEmpty) {
      return const SearchResult(
        hits: [],
        totalHits: 0,
        page: 0,
        totalPages: 1,
        processingTimeMs: 0,
      );
    }
    final normalizedQuery = query.trim().toLowerCase();
    final results = <UserProfile>[];
    final seen = <String>{};
    final uid = currentUserId;

    // True the moment any name query returns, even with zero docs.
    var searchSucceeded = false;
    var partUnanswered = false;

    // Try optimized indexed search first
    bool usedFallback = false;
    try {
      AppLogger.debug(
        'searchProfiles: Attempting indexed search for query: $normalizedQuery',
      );

      // isHidden is filtered here, not in the query: only moderation ever
      // writes the field (the owner's save drops it, BUT-1285), and an
      // equality filter excludes every doc that lacks it, so a server-side
      // `isHidden == false` matched nobody who was never moderated.
      final nameQuery = await collection
          .where('isSearchable', isEqualTo: true)
          .where('displayNameLower', isGreaterThanOrEqualTo: normalizedQuery)
          .where('displayNameLower', isLessThan: '$normalizedQuery\uf8ff')
          .limit(limit)
          .get();
      searchSucceeded = true;
      // Firestore answers from the phone's cache, without throwing, when it
      // cannot reach the server.
      partUnanswered = nameQuery.metadata.isFromCache;

      final later = await _laterNameWordDocs(
        normalizedQuery,
        room: limit - nameQuery.docs.length,
      );
      partUnanswered = partUnanswered || later.failed;

      for (final doc in [...nameQuery.docs, ...later.docs]) {
        if (doc.id == uid) continue;
        final profile = fromFirestore(doc);
        if (profile.isHidden) continue;
        if (!seen.contains(profile.uid)) {
          results.add(profile);
          seen.add(profile.uid);
        }
      }

      AppLogger.info(
        'searchProfiles: Indexed search successful: found ${results.length} results',
      );
    } catch (e) {
      // If indexed search fails (likely missing composite index), use fallback
      usedFallback = true;
      partUnanswered = true;
      AppLogger.warning(
        'searchProfiles: Indexed search failed, using fallback: $e',
      );

      try {
        final slowQuery = await collection
            .where('isSearchable', isEqualTo: true)
            .limit(100)
            .get();
        searchSucceeded = true;

        for (final doc in slowQuery.docs) {
          if (doc.id == uid) continue;
          final profile = fromFirestore(doc);
          if (profile.isHidden) continue;
          if (profile.displayName.toLowerCase().contains(normalizedQuery) &&
              !seen.contains(profile.uid)) {
            results.add(profile);
            seen.add(profile.uid);
            if (results.length >= limit) break;
          }
        }

        AppLogger.info(
          'searchProfiles: Fallback search successful: found ${results.length} results',
        );
      } catch (fallbackError) {
        AppLogger.error(
          'searchProfiles: Fallback search also failed: $fallbackError',
        );

        // If both indexed and fallback fail, try most basic query
        try {
          final basicQuery = await collection.limit(50).get();
          searchSucceeded = true;

          for (final doc in basicQuery.docs) {
            if (doc.id == uid) continue;
            try {
              final profile = fromFirestore(doc);
              // Check if profile is searchable and matches query
              if (profile.isSearchable &&
                  !profile.isHidden &&
                  profile.displayName.toLowerCase().contains(normalizedQuery) &&
                  !seen.contains(profile.uid)) {
                results.add(profile);
                seen.add(profile.uid);
                if (results.length >= limit) break;
              }
            } catch (docError) {
              // Skip malformed documents
              AppLogger.warning(
                'searchProfiles: Skipping malformed document ${doc.id}: $docError',
              );
            }
          }

          AppLogger.info(
            'searchProfiles: Basic search completed: found ${results.length} results',
          );
        } catch (basicError) {
          AppLogger.error(
            'searchProfiles: All search methods failed: $basicError',
          );
        }
      }
    }

    // BUT-2264: the address is not on the public document, so an exact-address
    // search asks the server, which answers only for accounts that allow it.
    if (normalizedQuery.contains('@') && results.length < 5) {
      try {
        final response = await _functions
            .httpsCallable('findUserByEmail')
            .call<Map<dynamic, dynamic>>({'email': normalizedQuery});
        final foundUid = response.data['uid'];
        if (foundUid is String && !seen.contains(foundUid)) {
          final profile = await fetchProfile(foundUid);
          if (profile != null && !profile.isHidden) {
            results.add(profile);
            seen.add(foundUid);
          }
        }
      } on FirebaseFunctionsException catch (emailError) {
        // A half-typed address is refused as malformed: nobody has it.
        if (emailError.code != 'invalid-argument') partUnanswered = true;
        AppLogger.warning('searchProfiles: Email search failed: $emailError');
      } catch (emailError) {
        partUnanswered = true;
        AppLogger.warning('searchProfiles: Email search failed: $emailError');
      }
    }

    // Exact matches first, then names that start with the query.
    int rank(UserProfile profile) {
      final name = profile.displayName.toLowerCase();
      if (name == normalizedQuery) return 0;
      return name.startsWith(normalizedQuery) ? 1 : 2;
    }

    results.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.displayName.compareTo(b.displayName);
    });

    final failed = !searchSucceeded || (results.isEmpty && partUnanswered);
    AppLogger.info(
      'searchProfiles: Search completed: ${results.length} total results, '
      'used fallback: $usedFallback, failed: $failed',
    );

    return SearchResult(
      hits: results,
      totalHits: results.length,
      page: 0,
      totalPages: 1,
      processingTimeMs: 0,
      failed: failed,
    );
  }

  /// Check if a display name is available (case sensitive).
  @override
  Future<bool> isDisplayNameAvailable(String displayName) async {
    final query = await collection
        .where('displayName', isEqualTo: displayName.trim())
        .limit(1)
        .get();
    if (query.docs.isEmpty) return true;
    final currentId = currentUserId;
    return query.docs.first.id == currentId;
  }

  /// Update FCM token for push notifications
  @override
  Future<void> updateFCMToken(String userId, String token) async {
    // Validate user is updating their own FCM token
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update FCM token',
    );

    await _settingsDoc(userId).set({
      'fcmToken': token,
      'fcmTokenUpdatedAt': timestampProvider.serverTimestamp(),
    }, SetOptions(merge: true));

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'update_fcm_token',
      granted: true,
    );
  }

  /// Update notification settings
  @override
  Future<void> updateNotificationSettings(String userId, bool enabled) async {
    // Validate user is updating their own settings
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update notification settings',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'notificationsEnabled': enabled}, SetOptions(merge: true)),
      what: 'notification setting',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'update_notification_settings',
      granted: true,
    );
  }

  @override
  Future<void> updatePreferredLocale(String userId, String localeCode) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update preferred locale',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'preferredLocale': localeCode}, SetOptions(merge: true)),
      what: 'preferred locale',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'update_preferred_locale',
      granted: true,
    );
  }

  /// Clear FCM token (e.g., on logout)
  @override
  Future<void> clearFCMToken(String userId) async {
    // Validate user is clearing their own FCM token
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'clear FCM token',
    );

    await _settingsDoc(userId).set({
      'fcmToken': null,
      'fcmTokenUpdatedAt': null,
    }, SetOptions(merge: true));

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'clear_fcm_token',
      granted: true,
    );
  }

  /// Ensure base user document exists in 'users' collection for friends system
  @override
  Future<void> ensureBaseUserDocument(String userId) async {
    final usersCollection = firestore.collection(FirestoreCollections.users);
    await usersCollection.doc(userId).set({
      'uid': userId,
      'createdAt': timestampProvider.serverTimestamp(),
      'lastActiveAt': timestampProvider.serverTimestamp(),
      'initialized': true,
    }, SetOptions(merge: true));
  }

  @override
  Future<DateTime?> fetchSessionsRevokedAt(String userId) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'read sessions revoked notice',
    );
    final user = authRepository.currentUser;
    final fields = await StartupAccountFields.read(
      firestore: firestore,
      userId: userId,
      lastSignIn: user?.uid == userId ? user?.metadata.lastSignInTime : null,
      reader: AccountReader.signOutNotice,
      load: () async =>
          (await firestore
                  .collection(FirestoreCollections.users)
                  .doc(userId)
                  .get())
              .data(),
    );
    final value = fields['sessionsRevokedAt'];
    return value is Timestamp ? value.toDate() : null;
  }

  /// BUT-1400: record the Terms-of-Service acceptance event on `users/{uid}`.
  /// `termsAcceptedAt` uses a server timestamp so the record is authoritative;
  /// `termsVersion` pins it to the accepted ToS version. Merge-write so it
  /// never clobbers profile fields owned by other writers. Called once at
  /// account creation by [UserService].
  @override
  Future<void> recordTermsAcceptance(String userId, String termsVersion) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'record terms acceptance',
    );

    await firestore.collection(FirestoreCollections.users).doc(userId).set({
      'termsAcceptedAt': timestampProvider.serverTimestamp(),
      'termsVersion': termsVersion,
    }, SetOptions(merge: true));

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'record_terms_acceptance',
      granted: true,
    );
  }

  // Profile propagation is handled by Cloud Function (on-profile-updated.ts)

  /// `resourceType` of the user's own allergen consent in `audit_logs`, apart
  /// from the household share's and the account consent's rows.
  static const ownAllergenConsentResourceType = 'own_allergen_preferences';

  @override
  Future<void> logOwnAllergenConsent(
    String userId, {
    required bool granted,
    String? version,
  }) async {
    await _consentAudit?.logPermissionCheck(
      userId: userId,
      operation: granted ? 'consent_granted' : 'consent_revoked',
      resourceType: ownAllergenConsentResourceType,
      resourceId: userId,
      granted: true,
      metadata: {'consentVersion': ?version},
    );
  }

  /// Update allergen preferences for a user
  @override
  Future<void> updateAllergenPreferences(
    String userId,
    UserAllergenPreferences preferences, {
    required UserAllergenPreferences? replaces,
    List<HouseholdAllergenShare> sharedCopies = const [],
  }) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update allergen preferences',
    );
    if (preferences.needsOwnConsent) {
      throw SecurityViolationException(
        'An allergen list may only be stored under its owner\'s consent',
      );
    }
    for (final share in sharedCopies) {
      // The share repository's own write guard, repeated because this write
      // does not go through it: only a consented statement about oneself.
      if (share.userId != currentUser || !share.isValidConsent) {
        throw SecurityViolationException(
          'An allergen share may only be updated by its member, under consent',
          details: 'share=${share.id}',
        );
      }
    }

    // Strict on purpose: the write also updates household shares, which the
    // server refuses once the household changed, and a refusal after the 2 s
    // would drop the allergen declaration itself.
    await runTransactionWithNativeErrors<void>(firestore, (tx) async {
      if (replaces != null) {
        final snapshot = await tx.get(_settingsDoc(userId));
        final map = snapshot.data()?['allergenPreferences'];
        final stored = map is Map<String, dynamic>
            ? UserAllergenPreferences.fromOwnSettings(map)
            : UserAllergenPreferences.none;
        if (!stored.isSameListAs(replaces) &&
            !stored.isSameListAs(preferences)) {
          throw AllergenListChangedException(stored);
        }
      }
      tx.set(_settingsDoc(userId), {
        'allergenPreferences': preferences.toOwnSettings(),
      }, SetOptions(merge: true));
      for (final share in sharedCopies) {
        tx.update(
          firestore
              .collection(FirestoreCollections.householdAllergenShares)
              .doc(share.id),
          share.toFirestore(),
        );
      }
    });

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'update_allergen_preferences',
      granted: true,
    );
  }

  @override
  Future<void> markActivityFeedHintSeen(String userId) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'mark activity-feed hint seen',
    );

    // BUT-1220: the hint flag lives in the private settings sub-doc
    // (toPrivateSettings), which is where fetchProfile reads it back from. A
    // merge:true single-field set touches only this field — it never overwrites
    // the public profile doc, so it can't clobber friendsCount (mutated by
    // friend-creation transactions) or moderator-owned isHidden/hiddenAt.
    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'hasSeenActivityFeedHint': true}, SetOptions(merge: true)),
      what: 'activity feed hint',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'mark_activity_feed_hint_seen',
      granted: true,
    );
  }

  @override
  Future<void> setAutoAddBoughtToPantry(String userId, bool enabled) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set auto-add-bought-to-pantry',
    );

    // BUT-1050: the preference lives in the private settings sub-doc
    // (toPrivateSettings). A merge:true single-field set touches only this field
    // and never overwrites the public profile doc, so it can't clobber
    // friendsCount (friend-creation transactions) or isHidden/hiddenAt.
    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'autoAddBoughtToPantry': enabled}, SetOptions(merge: true)),
      what: 'auto-add to pantry',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_auto_add_bought_to_pantry',
      granted: true,
    );
  }

  @override
  Future<void> setUseHouseholdAllergens(String userId, bool enabled) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set use-household-allergens',
    );

    // BUT-1465: household-allergen-filter opt-out lives in the private settings
    // sub-doc (toPrivateSettings). A merge:true single-field set touches only
    // this field and never overwrites the public profile doc.
    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'useHouseholdAllergens': enabled}, SetOptions(merge: true)),
      what: 'household allergens',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_use_household_allergens',
      granted: true,
    );
  }

  @override
  Future<void> setUseMealAllergenScope(String userId, bool enabled) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set use-meal-allergen-scope',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'useMealAllergenScope': enabled}, SetOptions(merge: true)),
      what: 'meal allergen scope',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_use_meal_allergen_scope',
      granted: true,
    );
  }

  @override
  Future<void> setShareFoodCorrections(String userId, bool enabled) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set share-food-corrections',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'shareFoodCorrections': enabled}, SetOptions(merge: true)),
      what: 'share food corrections',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_share_food_corrections',
      granted: true,
    );
  }

  @override
  Future<void> setPortionSize(String userId, PortionSize size) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set portion-size',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'portionSize': size.storageValue}, SetOptions(merge: true)),
      what: 'portion size',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_portion_size',
      granted: true,
    );
  }

  /// The v1 list is deleted in the same write, so an older app's list never
  /// shadows or resurrects what this version saved.
  @visibleForTesting
  static Map<String, Object?> fixedDaysSettingsWrite(
    List<RecurringDayRule> rules,
  ) => {
    RecurringDayRules.field: RecurringDayRules.toFirestoreMap(rules),
    RecurringDayRules.legacyField: FieldValue.delete(),
  };

  /// `mergeFields`, not `merge`: a deep merge would keep cells the user removed.
  @visibleForTesting
  static final SetOptions fixedDaysWriteOptions = SetOptions(
    mergeFields: [RecurringDayRules.field, RecurringDayRules.legacyField],
  );

  @override
  Future<void> setRecurringDayRules(
    String userId,
    List<RecurringDayRule> rules,
  ) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set recurring-day-rules',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(userId).set(
        fixedDaysSettingsWrite(rules),
        fixedDaysWriteOptions,
      ),
      what: 'recurring day rules',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_recurring_day_rules',
      granted: true,
    );
  }

  @override
  Future<void> setSavedMenuWishes(
    String userId,
    List<MenuWish> wishes,
  ) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set saved-menu-wishes',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(userId).set({
        MenuWishes.field: MenuWishes.toFirestoreList(wishes),
      }, SetOptions(merge: true)),
      what: 'saved menu wishes',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_saved_menu_wishes',
      granted: true,
    );
  }

  @override
  Future<void> setLastMenuWish(String userId, LastMenuWish wish) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set last-menu-wish',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(userId).set({
        LastMenuWish.field: wish.toFirestore(),
      }, SetOptions(merge: true)),
      what: 'last menu wish',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_last_menu_wish',
      granted: true,
    );
  }

  @override
  Future<void> setNewRecipesShowOnProfile(String userId, bool enabled) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set new-recipes-show-on-profile',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'newRecipesShowOnProfile': enabled}, SetOptions(merge: true)),
      what: 'new recipes public',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_new_recipes_show_on_profile',
      granted: true,
    );
  }

  @override
  Future<void> setShowNameOnSharedDishes(String userId, bool enabled) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'set show-name-on-shared-dishes',
    );

    await awaitOrLeaveQueued(
      collection.doc(userId).update({
        'showNameOnSharedDishes': enabled,
        'showNameOnSharedDishesChangedAt': FieldValue.serverTimestamp(),
      }),
      what: 'show name on shared dishes',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_show_name_on_shared_dishes',
      granted: true,
    );
  }

  @override
  Future<HomeHouseholdChange> setHomeHousehold(
    String userId,
    String? householdId,
  ) async {
    final currentUser = requireCurrentUserId();
    if (currentUser != userId) {
      logPermissionCheck(
        userId: currentUser,
        resource: 'user_profile',
        operation: 'set_home_household',
        granted: false,
        details: 'asked for another account',
        auditRepository: auditRepository,
      );
      throw PermissionDeniedException(
        'Users can only set their own home household',
        operation: 'set home household',
        userId: currentUser,
      );
    }
    final Object? data;
    try {
      final result = await _functions
          .httpsCallable('setHomeHousehold')
          .call<Object?>(<String, dynamic>{'householdId': householdId});
      data = result.data;
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'permission-denied' || e.code == 'failed-precondition') {
        logPermissionCheck(
          userId: currentUser,
          resource: 'user_profile',
          operation: 'set_home_household',
          granted: false,
          details: e.message,
          auditRepository: auditRepository,
        );
      }
      rethrow;
    }
    final answer = data is Map ? data : const <Object?, Object?>{};
    final weeksCopied = answer['weeksCopied'];
    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'set_home_household',
      granted: true,
    );
    return (
      changed: answer['changed'] == true,
      weeksCopied: weeksCopied is num ? weeksCopied.toInt() : 0,
    );
  }

  @override
  Future<void> markPantryAutoAddPrompted(String userId) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'mark pantry auto-add prompted',
    );

    await awaitOrLeaveQueued(
      _settingsDoc(
        userId,
      ).set({'pantryAutoAddPrompted': true}, SetOptions(merge: true)),
      what: 'pantry prompt',
    );

    logPermissionCheck(
      userId: currentUser,
      resource: 'user_profile',
      operation: 'mark_pantry_auto_add_prompted',
      granted: true,
    );
  }

  @override
  Future<bool> deletePublicProfile(String userId) async {
    // GDPR cascade: caller must own this profile.
    final currentUser = requireCurrentUserId();
    await validateOwnership(
      currentUserId: currentUser,
      resourceOwnerId: userId,
      resourceType: collectionName,
    );
    // `collection` points at `public_profiles` (per `collectionName` above).
    await collection.doc(userId).delete();
    AppLogger.info('Deleted public_profiles/${userId.maskedUserId}');
    // GDPR Article 17 erasure must leave an audit entry on the SUCCESS path —
    // validateOwnership only logs on deny. Mirror the granted:true logging that
    // every other mutating method here does, and forward auditRepository so the
    // entry PERSISTS to the trail (BUT-1286), not just the console.
    //
    // BUT-1287 (behavioral note): passing auditRepository here is what flips
    // this success-path log from console-only to Firestore-persisted. Without
    // the argument logPermissionCheck() still emits to AppLogger but writes
    // nothing durable. The presence of `auditRepository:` is
    // the load-bearing difference; do not drop it when refactoring.
    logPermissionCheck(
      userId: currentUser,
      resource: 'public_profile/$userId',
      operation: 'delete',
      granted: true,
      auditRepository: auditRepository,
    );
    return true;
  }

  // deleteUserRootDoc is provided by UserRootDeletionMixin — it deletes the
  // root `users/{userId}` doc, which lives outside this repository's
  // `public_profiles` collection (BUT-734).
}
