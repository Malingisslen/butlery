// lib/repositories/firebase/firebase_data_export_repository.dart

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show protected;
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';

/// Resource-type tag passed to [validateOwnership] for log/exception
/// breadcrumbs. Replaces the 16+ stringly-typed `resourceType` literals
/// that were previously copy-pasted across every export method.
enum ExportResourceType {
  menus('menus'),
  shoppingLists('shopping_lists'),
  friends('friends'),
  friendCategories('friend_categories'),
  socialRequests('social_requests'),
  conversations('conversations'),
  sharedContent('shared_content'),
  blocks('blocks'),
  userConsent('user_consent'),
  userSettings('user_settings'),
  // BUT-1992: three `users/{uid}` subcollections the deletion cascade erases
  // and the export previously omitted (Art. 15 ⊇ Art. 17).
  userIngredients('users/{uid}/ingredients'),
  userOnboarding('users/{uid}/onboarding'),
  userAcquisition('users/{uid}/acquisition'),
  // P5-U26b: overwritten versions kept 30 days behind "Återställ".
  userOverwrittenVersions('users/{uid}/overwritten_versions'),
  // BUT-907: deleted own recipes kept 30 days.
  userTrash('users/{uid}/trash'),
  // BUT-2486 part 5: fridge and freezer boxes.
  userMealBoxes('users/{uid}/meal_boxes'),
  // Källtext: the owner-only page text of each link-imported recipe.
  userRecipeSourceTexts('users/{uid}/recipe_source_texts'),
  // Steg 10E: the profile copies of recipes the user chose to show.
  userPublicRecipes('users/{uid}/public_recipes'),
  // BUT-2525: how many people have saved each of them.
  userPublicRecipeStats('users/{uid}/public_recipe_stats'),
  // BUT-681: the user's open recipe links.
  userRecipeLinks('users/{uid}/recipe_links'),
  userNotifications('user_notifications'),
  // BUT-1957. A DIFFERENT collection from `userNotifications` above, one word
  // apart: that one is the TOP-LEVEL `user_notifications`, this one is the
  // subcollection `users/{uid}/notifications`. The tag spells the path out so a
  // log line cannot be read as the other.
  userDeliveredNotifications('users/{uid}/notifications'),
  userModeration('user_moderation'),
  userNotificationPreferences('user_notification_preferences'),
  userFcmTokens('user_fcm_tokens'),
  categoryPreferences('category_preferences'),
  listCategoryOrders('list_category_orders'),
  users('users'),
  publicProfiles('public_profiles'),
  // BUT-1396: PII collections the deletion cascade erases but the export
  // previously omitted — a right-of-access gap (Art. 15).
  reports('reports'),
  // BUT-2151: live menus.
  realtimeResources('realtime_resources'),
  // BUT-1450: notification analytics the deletion cascade erases but the
  // export previously omitted (Art. 15 ⊇ Art. 17).
  notificationHistory('notification_history'),
  notificationBatches('notification_batches'),
  notificationEngagement('notification_engagement'),
  notificationDelivery('notification_delivery'),
  // Increment 5 (decision 12): pooled-rating events the deletion cascade
  // erases but the export previously omitted (Art. 15 ⊇ Art. 17).
  canonicalRatingEvents('canonical_rating_events'),
  // BUT-1732: shared shopping lists the deletion cascade scrubs but the
  // export omitted entirely (Art. 15 ⊇ Art. 17).
  sharedShoppingLists('shared_shopping_lists'),
  // BUT-2028: ingredient suggestions (Art. 15 ⊇ Art. 17).
  ingredientSuggestions('ingredient_suggestions'),
  // BUT-1693: a member's own shared allergen list (Art. 15 ⊇ Art. 17).
  householdAllergenShares('household_allergen_shares'),
  // P5-U27b: suggestions to shared recipes, made by or to the user
  // (Art. 15 ⊇ Art. 17: the cascade erases them with either account).
  recipeSuggestions('recipe_suggestions'),
  // Recipe invitations, both directions (Art. 15 ⊇ Art. 17).
  invitedRecipes('users/{uid}/invited_recipes'),
  recipeInviteMembers('recipe_invite_members'),
  // BUT-2114: the user's own likes, read by collection group.
  likes('likes'),
  // BUT-2118: the user's own ballot documents on live menus.
  liveMenuVotes('live_menu_votes'),
  // BUT-2413: the user's own chat poll votes, read by collection group.
  pollVotes('poll_votes'),
  // BUT-2082: titles of the recipes the user commented on or rated.
  recipeTitles('users/{owner}/recipes title');

  const ExportResourceType(this.tag);
  final String tag;
}

/// Single repository that owns the residual user-scoped Firestore reads
/// needed by the GDPR data-export pipeline.
///
/// **Why this exists:** Several export-only collections (menus, shopping
/// lists, settings, notification preferences, friend categories,
/// friends subcollection, social_requests,
/// blocks, conversations + messages, FCM tokens, category preferences,
/// list category orders, public profile, private profile, consent
/// subcollection) don't have typed interface-level repositories yet.
///
/// Rather than scatter `FirebaseFirestore.instance` calls across the
/// export-manager facade, every direct read funnels through this one
/// repository. Each method:
///   - Calls `validateOwnership` to confirm the authenticated caller is
///     the user being exported (defence-in-depth on top of Firestore rules).
///   - Returns raw `{id, data}` shapes (or single `data` for doc reads)
///     so the export pipeline can sanitize timestamps without a model.
///
/// **Future direction:** As real typed repositories grow `exportXxxByUser`
/// methods (the BUT-498 / BUT-501 pattern), the corresponding methods on
/// this gateway can be removed. This is a transitional layer, not a
/// permanent home.
///
/// This class deliberately does NOT implement
/// [butlery_repositories_interfaces_repository.Repository] — it has no
/// single entity model; it's a query gateway.
class FirebaseDataExportRepository extends BaseFirebaseRepository<Object> {
  FirebaseDataExportRepository({
    super.firestore,
    required super.authRepository,
  });

  @override
  String get collectionName => 'users';

  // The Repository<Object> abstractions below are unused — this gateway
  // doesn't expose CRUD on a single model. They throw to make accidental
  // use loud.
  @override
  Object fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      throw UnsupportedError('FirebaseDataExportRepository is read-only');

  @override
  Map<String, dynamic> toFirestore(Object entity) =>
      throw UnsupportedError('FirebaseDataExportRepository is read-only');

  @override
  String getId(Object entity) =>
      throw UnsupportedError('FirebaseDataExportRepository is read-only');

  // Gateway is read-only via the export* methods; the four CRUD permission
  // hooks would bypass `_guardSelfExport`'s per-resource ownership check if
  // ever invoked. Throw so a stray call surfaces immediately rather than
  // silently returning a misleading allow/deny.
  @override
  Future<bool> validateCreatePermission(String userId, Object entity) async =>
      throw UnsupportedError('FirebaseDataExportRepository is read-only');
  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    Object? entity,
  ) async =>
      throw UnsupportedError('FirebaseDataExportRepository is read-only');
  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    Object entity,
  ) async =>
      throw UnsupportedError('FirebaseDataExportRepository is read-only');
  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async =>
      throw UnsupportedError('FirebaseDataExportRepository is read-only');

  /// Guard helper: confirm the authenticated caller is exporting their
  /// own data. Every public method funnels through this.
  ///
  /// BUT-1773: this gateway is constructed WITHOUT a `FirebaseAuditRepository`
  /// on purpose. The single
  /// row per REQUEST is written one layer up, in
  /// [DataExportService._logExportAudit]. Do not pass an audit repository in.
  Future<void> _guardSelfExport(
    String userId,
    ExportResourceType resource,
  ) async {
    await validateOwnership(
      currentUserId: requireCurrentUserId(),
      resourceOwnerId: userId,
      resourceType: resource.tag,
    );
  }

  /// BUT-740: list-shape helper. Runs [query] after self-export guard,
  /// returns either `[{id, data}]` (when [includeIds] is true) or `[data]`
  /// (when false). Replaces the ~16 near-identical
  /// `_guardSelfExport → query.limit(n).get() → map → toList` blocks.
  Future<List<Map<String, dynamic>>> _queryList(
    Query<Map<String, dynamic>> query,
    String userId,
    ExportResourceType resource, {
    int limit = 500,
    bool includeIds = true,
  }) async {
    await _guardSelfExport(userId, resource);
    final snapshot = await query.limit(limit).get();
    if (includeIds) {
      return snapshot.docs
          .map((doc) => <String, dynamic>{'id': doc.id, 'data': doc.data()})
          .toList();
    }
    return snapshot.docs.map((doc) => doc.data()).toList();
  }

  /// BUT-740: single-doc-shape helper. Runs `[ref].get()` after self-export
  /// guard, returns the data map or null. Replaces the 6 single-doc
  /// `_guardSelfExport → ref.get() → exists ? data : null` blocks.
  Future<Map<String, dynamic>?> _readDoc(
    DocumentReference<Map<String, dynamic>> ref,
    String userId,
    ExportResourceType resource,
  ) async {
    await _guardSelfExport(userId, resource);
    final doc = await ref.get();
    return doc.exists ? doc.data() : null;
  }

  // ── content_export_manager residuals ──

  /// Top-level `menus` where `sharedByUserId == userId` — menus the user
  /// has shared with others.
  Future<List<Map<String, dynamic>>> exportSharedMenusByOwner(
    String userId, {
    int maxDocuments = 1000,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.menus)
        .where('sharedByUserId', isEqualTo: userId),
    userId,
    ExportResourceType.menus,
    limit: maxDocuments,
  );

  /// `users/{uid}/unified_shopping_lists` with each list's nested `items`
  /// subcollection. Returns `{id, data, items: [{id, data}]}` shapes.
  ///
  /// BUT-1697: this must stay on the same constant as
  /// [FirebaseShoppingRepository.collectionName]. It previously read the
  /// pre-rename `shopping_lists` name, which nothing writes and which
  /// `firestore.rules` does not even grant — so the Article 15/20 export of
  /// personal shopping lists returned an empty list for every user.
  Future<List<Map<String, dynamic>>> exportPersonalShoppingLists(
    String userId, {
    int maxLists = 1000,
    int maxItemsPerList = 500,
  }) async {
    await _guardSelfExport(userId, ExportResourceType.shoppingLists);
    final listsSnapshot = await firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.unifiedShoppingLists)
        .limit(maxLists)
        .get();

    final results = <Map<String, dynamic>>[];
    for (final listDoc in listsSnapshot.docs) {
      final items = <Map<String, dynamic>>[];
      try {
        final itemsSnapshot = await listDoc.reference
            .collection(FirestoreCollections.items)
            .limit(maxItemsPerList)
            .get();
        for (final itemDoc in itemsSnapshot.docs) {
          items.add(<String, dynamic>{
            'id': itemDoc.id,
            'data': itemDoc.data(),
          });
        }
      } catch (e) {
        // Items may be embedded in the list doc itself; not every list
        // has an items subcollection. Logged at debug only.
        AppLogger.debug(
          '[DataExportRepo] no items subcollection for list ${listDoc.id}',
        );
      }
      results.add(<String, dynamic>{
        'id': listDoc.id,
        'data': listDoc.data(),
        'items': items,
      });
    }
    return results;
  }

  // ── social_export_manager residuals ──

  /// `users/{uid}/friends` subcollection.
  Future<List<Map<String, dynamic>>> exportFriendsSubcollection(
    String userId, {
    int maxDocuments = 1000,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userFriends),
    userId,
    ExportResourceType.friends,
    limit: maxDocuments,
  );

  /// `users/{uid}/friend_categories` subcollection.
  Future<List<Map<String, dynamic>>> exportFriendCategories(
    String userId, {
    int maxDocuments = 100,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userFriendCategories),
    userId,
    ExportResourceType.friendCategories,
    limit: maxDocuments,
  );

  /// Top-level `social_requests` where `fromUserId == userId`
  /// (sent friend / group requests).
  Future<List<Map<String, dynamic>>> exportSocialRequestsSent(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.socialRequests)
        .where('fromUserId', isEqualTo: userId),
    userId,
    ExportResourceType.socialRequests,
    limit: maxDocuments,
  );

  /// Top-level `social_requests` where `toUserId == userId`
  /// (received friend / group requests).
  Future<List<Map<String, dynamic>>> exportSocialRequestsReceived(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.socialRequests)
        .where('toUserId', isEqualTo: userId),
    userId,
    ExportResourceType.socialRequests,
    limit: maxDocuments,
  );

  /// How many conversations the user is in, by the same query
  /// [exportConversationsAndMessages] pages. A `count()` aggregation, so it
  /// costs one read per 1000 index entries rather than one per conversation
  /// (BUT-1701).
  Future<int> countConversations(String userId) async {
    await _guardSelfExport(userId, ExportResourceType.conversations);
    final snapshot = await firestore
        .collection(FirestoreCollections.conversations)
        .where('participantIds', arrayContains: userId)
        .count()
        .get();
    return snapshot.count ?? 0;
  }

  /// `conversations` where `participantIds arrayContains userId`, each carrying
  /// the top-level `messages` written against that conversation (limited).
  ///
  /// BUT-1767: this read had three independent faults, each of which alone
  /// returned an empty message list, so the Art. 15 export has never contained
  /// a single message. The collection was the `conversations/{id}/messages`
  /// SUBCOLLECTION — a path with no `match` block in `firestore.rules`, i.e.
  /// denied rather than merely empty, which is what surfaced the whole section
  /// as `messages-export-failed`. The sort field was `timestamp`, which no
  /// message document carries (`MessageDto.toFirestore` writes `sentAt`), so
  /// even against the right collection the query would have matched nothing.
  /// Messages are top-level, keyed by a `conversationId` FIELD, exactly as
  /// [MessageQueryModule] reads them for the chat UI.
  ///
  /// The `conversationId ASC + sentAt ASC` composite is declared in
  /// `firestore.indexes.json`; the existing entry is `sentAt DESCENDING` (the
  /// chat UI's newest-first order) and does not serve this ascending read.
  Future<List<Map<String, dynamic>>> exportConversationsAndMessages(
    String userId, {
    int maxConversations = 100,
    int maxMessagesPerConversation = 500,
  }) async {
    await _guardSelfExport(userId, ExportResourceType.conversations);
    final convoSnapshot = await firestore
        .collection(FirestoreCollections.conversations)
        .where('participantIds', arrayContains: userId)
        .limit(maxConversations)
        .get();

    final results = <Map<String, dynamic>>[];
    for (final convoDoc in convoSnapshot.docs) {
      // BUT-1721: read ONE past the cap so a full page can be told apart from a
      // clipped one. `docs.length >= cap` cannot: a conversation holding exactly
      // `maxMessagesPerConversation` messages loses nothing yet reports itself
      // truncated, and BUT-1721's new aggregator lifts that flag to the whole
      // `messages` section — so the false positive now mislabels a complete
      // Art. 15 bundle. Same probe-one-extra shape as
      // [ExportPaginationHelper.fetchCapped].
      // BUT-1838: the history cut-off is a RULE, not a filter. For a group
      // conversation `firestore.rules` refuses anything sent before this user
      // joined, and a query returning one refused document fails ENTIRELY — so
      // an unfiltered read here would throw out of the loop and fail the whole
      // messages section, which is the `messages-export-failed` outcome
      // BUT-1767 had just finished fixing.
      final rawMemberSince = convoDoc.data()['memberSince'];
      final ownStamp = rawMemberSince is Map ? rawMemberSince[userId] : null;
      var messagesQuery = firestore
          .collection(FirestoreCollections.messages)
          .where('conversationId', isEqualTo: convoDoc.id);
      if (ownStamp is Timestamp) {
        messagesQuery = messagesQuery.where(
          'sentAt',
          isGreaterThanOrEqualTo: ownStamp,
        );
      }
      final QuerySnapshot<Map<String, dynamic>> messagesSnapshot;
      try {
        messagesSnapshot = await messagesQuery
            .orderBy('sentAt')
            .limit(maxMessagesPerConversation + 1)
            .get();
      } catch (e) {
        // Per CONVERSATION, not per section. Before BUT-1838 one bad
        // conversation took the whole `messages` section down with it —
        // every other conversation, every message, and the chat-groups leg.
        results.add(<String, dynamic>{
          'id': convoDoc.id,
          'data': convoDoc.data(),
          'messages': const <Map<String, dynamic>>[],
          'messages_truncated': false,
          'error_code': 'conversation-messages-read-failed',
        });
        continue;
      }

      final truncated =
          messagesSnapshot.docs.length > maxMessagesPerConversation;
      final kept = truncated
          ? messagesSnapshot.docs.sublist(0, maxMessagesPerConversation)
          : messagesSnapshot.docs;

      final messages = <Map<String, dynamic>>[];
      for (final msgDoc in kept) {
        final entry = <String, dynamic>{
          'id': msgDoc.id,
          'data': msgDoc.data(),
        };
        messages.add(entry);
      }
      results.add(<String, dynamic>{
        'id': convoDoc.id,
        'data': convoDoc.data(),
        'messages': messages,
        'messages_truncated': truncated,
      });
    }
    return results;
  }

  /// BUT-1838: the chat groups the requester belongs to.
  ///
  /// The conversation section already carries the group's NAME (as `title`) and
  /// its membership (as `participantIds`). This leg is deliberately a
  /// projection, not the document — dumping `chat_groups` would re-export three uid-keyed maps that duplicate
  /// what `conversation_info` already holds, and a second copy of a redaction
  /// decision is how the two drift apart (BUT-1772/BUT-1798).
  ///
  /// `adminIds` is kept: it is the group's structure, the requester sees who
  /// can remove people in the app, and their own client may read this whole
  /// document under `firestore.rules`. Other members' `memberAddedBy` entries
  /// are NOT kept — who invited someone else is third-party behaviour.
  ///
  /// `fixed_days` is the group's fixed days (BUT-2490), passed through the
  /// app's parser; `recurring_day_rules` is the older list while one is
  /// still stored, translated to the same shape.
  ///
  /// `memberIds array-contains` is equality-shaped, so the automatic
  /// single-field index serves it; no composite entry is needed.
  Future<List<Map<String, dynamic>>> exportChatGroups(
    String userId, {
    int maxGroups = 100,
  }) async {
    await _guardSelfExport(userId, ExportResourceType.conversations);
    final snapshot = await firestore
        .collection(FirestoreCollections.chatGroups)
        .where('memberIds', arrayContains: userId)
        .limit(maxGroups)
        .get();

    return snapshot.docs.map((doc) {
      final data = doc.data();
      final addedBy = data['memberAddedBy'];
      return <String, dynamic>{
        'group_id': doc.id,
        'name': data['name'],
        'conversation_id': data['conversationId'],
        'created_by': data['createdBy'],
        'created_at': data['createdAt'],
        'admin_ids': data['adminIds'],
        'you_were_added_by': addedBy is Map ? addedBy[userId] : null,
        'fixed_days': RecurringDayRules.toFirestoreMap(
          RecurringDayRules.fromFirestoreMap(data[RecurringDayRules.field]),
        ),
        'recurring_day_rules': RecurringDayRules.toFirestoreMap(
          RecurringDayRules.fromLegacyList(
            data[RecurringDayRules.legacyField],
          ),
        ),
      };
    }).toList();
  }

  /// One `shared_content` leg: `contentType == [contentType]` AND the caller is
  /// a recipient.
  ///
  /// Filtered on `sharedToUserIds` because that is the only membership field
  /// `firestore.rules`' `allow list` recognises — filtering on anything
  /// else is refused for every recipient, which fails the whole section rather
  /// than returning the rows.
  ///
  /// Membership was briefly written under a second spelling as well, so rows
  /// predating that fix stayed readable. Retired 2026-08-03: the project holds
  /// only test data, so the compatibility field protected nothing and two
  /// copies of one fact could only drift apart.
  Query<Map<String, dynamic>> _sharedContentReceivedQuery(
    String userId,
    String contentType,
  ) => firestore
      .collection(FirestoreCollections.sharedContent)
      .where('contentType', isEqualTo: contentType)
      .where('sharedToUserIds', arrayContains: userId);

  /// `shared_content` where contentType == recipe and the user is a recipient.
  Future<List<Map<String, dynamic>>> exportSharedRecipesReceived(
    String userId, {
    int maxDocuments = 1000,
  }) => _queryList(
    _sharedContentReceivedQuery(userId, 'recipe'),
    userId,
    ExportResourceType.sharedContent,
    limit: maxDocuments,
  );

  /// `shared_content` where contentType == menu and the user is a recipient.
  ///
  /// NOT the top-level `menus` collection, which this read used to target:
  /// `SharedMenu.toFirestore()` emits neither `sharedToUserIds` nor
  /// `sharedByAvatarUrl`, and its only two writers (`menu_storage.saveMenu`,
  /// `UnifiedMenuService.saveMenu`) pass `sharedToUserIds: []` into a factory
  /// that never serialises it. So the old query matched zero documents and
  /// `shared_menus_received` had never once carried a row — an Art. 15 gap
  /// dressed as an empty section. Menus actually shared land in
  /// `shared_content` with `contentType: 'menu'` (BUT-1775).
  Future<List<Map<String, dynamic>>> exportSharedMenusReceived(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    _sharedContentReceivedQuery(userId, 'menu'),
    userId,
    ExportResourceType.sharedContent,
    limit: maxDocuments,
  );

  /// `shared_content` where contentType == shopping_list and the user is a
  /// recipient.
  ///
  /// BUT-1798. `shopping_social_share_module` has always written this third
  /// `contentType`, readable by the recipient under `firestore.rules`,
  /// and nothing exported it. `exportSharedShoppingLists*` is NOT coverage —
  /// those read `unified_shared_shopping_lists`, a different collection with a
  /// different provenance (a list you were made a MEMBER of, rather than one a
  /// friend sent you a copy of). Both sections ship, under distinct keys, so
  /// the bundle stays intelligible under Art. 12(1).
  Future<List<Map<String, dynamic>>> exportSharedShoppingListsReceived(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    _sharedContentReceivedQuery(userId, 'shopping_list'),
    userId,
    ExportResourceType.sharedContent,
    limit: maxDocuments,
  );

  /// Outgoing blocks (`blocks` where `blockerId == userId`).
  Future<List<Map<String, dynamic>>> exportOutgoingBlocks(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.blocks)
        .where('blockerId', isEqualTo: userId),
    userId,
    ExportResourceType.blocks,
    limit: maxDocuments,
    includeIds: false,
  );

  // ── compliance_export_manager residuals ──

  /// `users/{uid}/consent` subcollection (history) ordered by timestamp desc.
  Future<List<Map<String, dynamic>>> exportConsentHistory(
    String userId, {
    int maxDocuments = 100,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userConsent)
        .orderBy('timestamp', descending: true),
    userId,
    ExportResourceType.userConsent,
    limit: maxDocuments,
  );

  /// `users/{uid}/consent/current` single-doc fetch.
  Future<Map<String, dynamic>?> exportCurrentConsent(String userId) => _readDoc(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userConsent)
        .doc('current'),
    userId,
    ExportResourceType.userConsent,
  );

  // ── preferences_export_manager residuals ──

  /// `users/{uid}/settings` — the WHOLE collection.
  ///
  /// BUT-1992: this fetched `settings/preferences` by id while
  /// `deleteUserPreferences` sweeps the whole collection (BUT-1957). Any second
  /// document under `settings` was therefore erasable but not exportable, and
  /// `firestore.rules` leaves the id unconstrained on an owner-only create, so a
  /// second document is one client write away. Widened rather than narrowing the
  /// deleter: narrowing leaves a residual the probe reports and no step can
  /// clear.
  Future<List<Map<String, dynamic>>> exportUserSettings(
    String userId, {
    int maxDocuments = 50,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userSettings),
    userId,
    ExportResourceType.userSettings,
    limit: maxDocuments,
  );

  /// `users/{uid}/settings/preferences` — that one document, by id.
  ///
  /// BUT-2003. Reading the collection above is what makes a SECOND settings
  /// document exportable, but it cannot answer "does this user have
  /// preferences": an unordered query still sorts by `__name__` ascending, so
  /// enough document ids sorting before `"preferences"` push it out of the
  /// page deterministically, and the bundle then states
  /// `preferences_exist: false` about a user who has them. An export that
  /// asserts absence is worse than one that admits it clipped.
  ///
  /// So the section reads both: this for the answer, the collection for the
  /// rest. One extra document read on a path that runs when a user asks for
  /// their data.
  Future<Map<String, dynamic>?> exportUserPreferencesDocument(String userId) =>
      _readDoc(
        firestore
            .collection(FirestoreCollections.users)
            .doc(userId)
            .collection(FirestoreCollections.userSettings)
            .doc('preferences'),
        userId,
        ExportResourceType.userSettings,
      );

  /// `users/{uid}/ingredients` — the user's own ingredient library.
  ///
  /// BUT-1992, Malin's call 2026-09-03: user-authored content, so it is exported.
  /// Grows with use, hence the higher cap.
  Future<List<Map<String, dynamic>>> exportUserIngredients(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.ingredients),
    userId,
    ExportResourceType.userIngredients,
    limit: maxDocuments,
  );

  /// `users/{uid}/onboarding` — how far the user got through onboarding.
  ///
  /// BUT-1992, Malin's call 2026-09-03: exported. Thin, but it is a behavioural
  /// record of the subject and no exemption covers low-value personal data.
  Future<List<Map<String, dynamic>>> exportOnboardingProgress(
    String userId, {
    int maxDocuments = 50,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userOnboarding),
    userId,
    ExportResourceType.userOnboarding,
    limit: maxDocuments,
  );

  /// `users/{uid}/acquisition` — install attribution (BUT-612).
  ///
  /// BUT-1992, Malin's explicit call 2026-09-03: exported UNPROJECTED, chosen
  /// over the product objection that it reads as surprising. Art. 15(1)(a)+(g)
  /// give the subject the right to know the SOURCE of their data, which the
  /// legal seat called the strongest of the ten. The row carries source, medium,
  /// campaign and a first-seen stamp — no spend, no partner identity, nothing
  /// about anyone else. Do NOT strip the campaign name without reopening
  /// ADR-0011: "it sounds bad" was weighed and rejected as a reason.
  Future<List<Map<String, dynamic>>> exportAcquisition(
    String userId, {
    int maxDocuments = 50,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userAcquisition),
    userId,
    ExportResourceType.userAcquisition,
    limit: maxDocuments,
  );

  /// `users/{uid}/overwritten_versions` — the user's own week menus and
  /// recipes that another person's save overwrote, kept 30 days behind
  /// "Återställ" (P5-U26b).
  ///
  /// The user's own content, so it is exported (Art. 15 ⊇ Art. 17: the
  /// deletion cascade erases it). Each row also names who saved over it,
  /// which the user already saw in the conflict notice.
  Future<List<Map<String, dynamic>>> exportOverwrittenVersions(
    String userId, {
    int maxDocuments = 200,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.overwrittenVersions),
    userId,
    ExportResourceType.userOverwrittenVersions,
    limit: maxDocuments,
  );

  /// `users/{uid}/trash` — the user's own deleted recipes, kept 30 days
  /// (BUT-907). Exported because the deletion cascade erases it (Art. 15 ⊇
  /// Art. 17). A copy carries no sharing list.
  Future<List<Map<String, dynamic>>> exportTrash(
    String userId, {
    int maxDocuments = 200,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userTrash),
    userId,
    ExportResourceType.userTrash,
    limit: maxDocuments,
  );

  /// `users/{uid}/meal_boxes` — the user's fridge and freezer boxes and the
  /// lunches planned from them (BUT-2486 part 5). Exported because the
  /// deletion cascade erases it (Art. 15 ⊇ Art. 17).
  Future<List<Map<String, dynamic>>> exportMealBoxes(
    String userId, {
    int maxDocuments = 200,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.mealBoxes),
    userId,
    ExportResourceType.userMealBoxes,
    limit: maxDocuments,
  );

  /// `users/{uid}/recipe_source_texts` — the page text of each recipe the
  /// user imported from a link, readable by the user only (källtext).
  /// Exported because the deletion cascade erases it (Art. 15 ⊇ Art. 17).
  /// A row can hold a long text, so it is read [pageSize] rows at a time,
  /// up to [maxDocuments].
  Future<List<Map<String, dynamic>>> exportRecipeSourceTexts(
    String userId, {
    int maxDocuments = 2000,
    int pageSize = 100,
  }) async {
    await _guardSelfExport(userId, ExportResourceType.userRecipeSourceTexts);
    final texts = firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.recipeSourceTexts)
        .orderBy(FieldPath.documentId);
    final rows = <Map<String, dynamic>>[];
    DocumentSnapshot<Map<String, dynamic>>? last;
    while (rows.length < maxDocuments) {
      final left = maxDocuments - rows.length;
      final size = left < pageSize ? left : pageSize;
      // The cursor before the limit: fake_cloud_firestore applies them in
      // call order, Firestore in either.
      final snapshot =
          await (last == null ? texts : texts.startAfterDocument(last))
              .limit(size)
              .get();
      rows.addAll(
        snapshot.docs.map((doc) => {'id': doc.id, 'data': doc.data()}),
      );
      if (snapshot.docs.length < size) break;
      last = snapshot.docs.last;
    }
    return rows;
  }

  /// `users/{uid}/public_recipes` — what other signed-in users see on the
  /// profile, one row per recipe shown there, with `syncedAt` saying since
  /// when that version has been visible. Exported because the deletion
  /// cascade erases it (Art. 15 ⊇ Art. 17).
  Future<List<Map<String, dynamic>>> exportPublicRecipes(
    String userId, {
    int maxDocuments = 200,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userPublicRecipes),
    userId,
    ExportResourceType.userPublicRecipes,
    limit: maxDocuments,
  );

  /// `users/{uid}/public_recipe_stats`: one document, {recipeId: how many
  /// people have saved it}. It names nobody.
  Future<List<Map<String, dynamic>>> exportPublicRecipeStats(
    String userId, {
    int maxDocuments = 10,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userPublicRecipeStats),
    userId,
    ExportResourceType.userPublicRecipeStats,
    limit: maxDocuments,
  );

  /// `users/{uid}/recipe_links`: one row per recipe with an open link, or one
  /// that was open. The document id is the recipe id.
  Future<List<Map<String, dynamic>>> exportRecipeLinks(
    String userId, {
    int maxDocuments = 2000,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userRecipeLinks),
    userId,
    ExportResourceType.userRecipeLinks,
    limit: maxDocuments,
  );

  /// `user_notifications` where `userId == userId`.
  Future<List<Map<String, dynamic>>> exportUserNotifications(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.userNotifications)
        .where('userId', isEqualTo: userId)
        .orderBy('createdAt', descending: true),
    userId,
    ExportResourceType.userNotifications,
    limit: maxDocuments,
  );

  /// `users/{userId}/notifications` — the in-app notification rows the
  /// win-back and activity-digest jobs write (BUT-1957). Distinct from
  /// [exportUserNotifications], which reads the top-level collection.
  Future<List<Map<String, dynamic>>> exportDeliveredNotifications(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userDeliveredNotifications)
        // The cascade erases this subcollection by ENUMERATION, so it removes
        // rows this ordered query cannot see — one missing `createdAt` and the
        // row is erasable but not exportable. Both writers set the field today;
        // a third would not inherit the obligation from anything but this.
        .orderBy('createdAt', descending: true),
    userId,
    ExportResourceType.userDeliveredNotifications,
    limit: maxDocuments,
  );

  /// `user_moderation/{userId}` — how many times the user has been reported.
  ///
  /// PROJECTED to `totalReports` and `lastReportedAt`, through an ALLOWLIST.
  /// `firebase_data_export_repository_moderation_test` pins that against a
  /// document carrying more than the two.
  ///
  /// The reporters live in the `report_history` subcollection, which
  /// `firestore.rules` grants no client any read on.
  ///
  /// Malin's explicit call, 2026-09-08, REVERSING the exemption she chose
  /// earlier the same day — see ADR-0017 for the reasoning.
  Future<Map<String, dynamic>?> exportModerationCounters(
    String userId,
  ) async {
    final raw = await _readDoc(
      firestore.collection(FirestoreCollections.userModeration).doc(userId),
      userId,
      ExportResourceType.userModeration,
    );
    if (raw == null) return null;
    return {
      for (final key in const ['totalReports', 'lastReportedAt'])
        if (raw.containsKey(key)) key: raw[key],
    };
  }

  /// `user_notification_preferences/{userId}` single-doc fetch.
  Future<Map<String, dynamic>?> exportNotificationPreferences(String userId) =>
      _readDoc(
        firestore
            .collection(FirestoreCollections.userNotificationPreferences)
            .doc(userId),
        userId,
        ExportResourceType.userNotificationPreferences,
      );

  /// `user_fcm_tokens` filtered on the `userId` FIELD — the only shape that
  /// returns a row.
  ///
  /// BUT-1990: two readers stood here and neither could ever answer. One asked
  /// for `users/{uid}/fcm_tokens`, a subcollection no writer in `lib/` or
  /// `functions/src/` has ever written and which `firestore.rules` grants no
  /// read on, so it was denied as well as empty. The other asked for
  /// `user_fcm_tokens/{userId}`, but the doc id is `{userId}_{deviceId}` (see
  /// the rules block and `FirebaseDeviceRepository`), so it missed every real
  /// document. The field filter is what `deleteAllByUser` already uses, and the
  /// read rule is written on the same field, so a list query satisfies it.
  Future<List<Map<String, dynamic>>> exportFcmTokensForUser(
    String userId, {
    int maxDocuments = 50,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.userFcmTokens)
        .where('userId', isEqualTo: userId),
    userId,
    ExportResourceType.userFcmTokens,
    limit: maxDocuments,
    includeIds: false,
  );

  /// `users/{uid}/category_preferences` subcollection.
  Future<List<Map<String, dynamic>>> exportCategoryPreferences(
    String userId, {
    int maxDocuments = 200,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.categoryPreferences),
    userId,
    ExportResourceType.categoryPreferences,
    limit: maxDocuments,
    includeIds: false,
  );

  /// `users/{uid}/list_category_orders` subcollection.
  Future<List<Map<String, dynamic>>> exportListCategoryOrders(
    String userId, {
    int maxDocuments = 200,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.listCategoryOrders),
    userId,
    ExportResourceType.listCategoryOrders,
    limit: maxDocuments,
    includeIds: false,
  );

  // ── data_export_service profile residuals ──

  /// `users/{uid}` private profile single-doc fetch. Returns null when the
  /// doc is missing (via [_readDoc]'s `doc.exists` short-circuit).
  Future<Map<String, dynamic>?> exportPrivateProfile(String userId) => _readDoc(
    firestore.collection(FirestoreCollections.users).doc(userId),
    userId,
    ExportResourceType.users,
  );

  /// `public_profiles/{uid}` single-doc fetch.
  Future<Map<String, dynamic>?> exportPublicProfile(String userId) => _readDoc(
    firestore.collection(FirestoreCollections.publicProfiles).doc(userId),
    userId,
    ExportResourceType.publicProfiles,
  );

  // ── BUT-1396: erased-but-unexported PII collections (Art. 15) ──

  /// Top-level `reports` where `reporterId == userId` — moderation reports
  /// the user filed, including their free-text reason. Mirrors the deletion
  /// cascade's `deleteUserReports` scoping so export ⊇ erased.
  Future<List<Map<String, dynamic>>> exportReportsByReporter(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.reports)
        .where('reporterId', isEqualTo: userId),
    userId,
    ExportResourceType.reports,
    limit: maxDocuments,
  );

  /// `likes` collection-group where `userId == userId` (BUT-2114), the read
  /// the `{path=**}/likes` rule admits. Each row carries its parent's
  /// collection and the caller keeps the ones it exports. The rows come back
  /// unfiltered so a capped caller counts what the query returned.
  Future<List<Map<String, dynamic>>> exportLikesByUser(
    String userId, {
    int maxDocuments = 1000,
  }) async {
    await _guardSelfExport(userId, ExportResourceType.likes);
    final snapshot = await firestore
        .collectionGroup(FirestoreCollections.likes)
        .where('userId', isEqualTo: userId)
        .limit(maxDocuments)
        .get();
    return snapshot.docs.map((doc) {
      final parent = doc.reference.parent.parent;
      return <String, dynamic>{
        'parent_id': parent?.id,
        // Null for a parent below the top level, so it never matches a
        // top-level collection name.
        'parent_collection': parent?.parent.parent == null
            ? parent?.parent.id
            : null,
        'data': doc.data(),
      };
    }).toList();
  }

  /// BUT-2082: the current title of each recipe in [recipes], keyed
  /// `'ownerId/recipeId'`. Every read is a server `get` made as the user, so
  /// the read rules decide and a title comes back only for a recipe the
  /// user can open in the app now; a cached copy never answers. A refused or
  /// missing recipe, or an id that is not a single path segment, is left out
  /// without a trace. Any other failure is left out too and sets `failed`, the
  /// one outcome the caller may report, because it is our read failing rather
  /// than a fact about the recipe's owner.
  Future<({Map<String, String> titles, bool failed})> exportRecipeTitles(
    String userId,
    Iterable<({String ownerId, String recipeId})> recipes,
  ) async {
    await _guardSelfExport(userId, ExportResourceType.recipeTitles);
    bool isSegment(String id) =>
        id.isNotEmpty &&
        !id.contains('/') &&
        id != '.' &&
        id != '..' &&
        !(id.startsWith('__') && id.endsWith('__'));
    final pending = recipes
        .where((r) => isSegment(r.ownerId) && isSegment(r.recipeId))
        .toList();
    final titles = <String, String>{};
    var failed = false;
    const concurrency = 10;
    for (var i = 0; i < pending.length; i += concurrency) {
      await Future.wait(
        pending.skip(i).take(concurrency).map((r) async {
          try {
            final copy = r.ownerId == userId
                ? null
                : await _memberCopyForTitle(r.ownerId, r.recipeId);
            final data =
                copy ?? await readRecipeForTitle(r.ownerId, r.recipeId);
            // Nested under `core`, flat on documents written before it was.
            final core = data?['core'];
            final title = core is Map ? core['title'] : data?['title'];
            if (title is String && title.isNotEmpty) {
              titles['${r.ownerId}/${r.recipeId}'] = title;
            }
          } on FirebaseException catch (e) {
            if (e.code == 'permission-denied' || e.code == 'not-found') return;
            AppLogger.warning('Recipe title lookup failed: ${e.code}');
            failed = true;
          } catch (e) {
            AppLogger.warning('Recipe title lookup failed: $e');
            failed = true;
          }
        }),
      );
    }
    return (titles: titles, failed: failed);
  }

  /// The copy a member of someone else's recipe may read (BUT-2651). Null when
  /// it is missing or refused, and then the recipe itself is asked for, since a
  /// household reader has no right to the copy.
  Future<Map<String, dynamic>?> _memberCopyForTitle(
    String ownerId,
    String recipeId,
  ) async {
    try {
      return await readMemberCopyForTitle(ownerId, recipeId);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  /// The copy read behind [exportRecipeTitles]; a seam like
  /// [readRecipeForTitle].
  @protected
  Future<Map<String, dynamic>?> readMemberCopyForTitle(
    String ownerId,
    String recipeId,
  ) async {
    final doc = await firestore
        .collection(FirestoreCollections.users)
        .doc(ownerId)
        .collection(FirestoreCollections.userMemberRecipes)
        .doc(recipeId)
        .get(const GetOptions(source: Source.server));
    return doc.data();
  }

  /// The recipe read behind [exportRecipeTitles]; a seam so a test can stage
  /// the refusals the fake Firestore cannot.
  @protected
  Future<Map<String, dynamic>?> readRecipeForTitle(
    String ownerId,
    String recipeId,
  ) async {
    final doc = await firestore
        .collection(FirestoreCollections.users)
        .doc(ownerId)
        .collection(FirestoreCollections.userRecipes)
        .doc(recipeId)
        .get(const GetOptions(source: Source.server));
    return doc.data();
  }

  /// Top-level `ingredient_suggestions` where `userId == userId` — moderated
  /// ingredient submissions. NOT the search autocomplete of the same name in
  /// `lib/widgets/common/input/ingredient_suggestion_list.dart`.
  ///
  /// What makes the LIST query permitted is that it filters on equality against
  /// the caller's own uid, on the same field the collection's read rule tests.
  /// Rules are not filters, so that property is what a future editor has to
  /// preserve — not the textual likeness of the two.
  ///
  /// Expect zero rows for now: no client code creates a suggestion, and the
  /// section exists so that the first one that appears is exportable the same
  /// day it becomes erasable.
  Future<List<Map<String, dynamic>>> exportIngredientSuggestions(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.ingredientSuggestions)
        .where('userId', isEqualTo: userId),
    userId,
    ExportResourceType.ingredientSuggestions,
    limit: maxDocuments,
  );

  /// Top-level `recipe_suggestions` the user MADE (`suggesterId == userId`):
  /// their changes to someone else's shared recipe, kept 7 days (P5-U27b).
  ///
  /// Filtered on equality against the caller's uid on one of the two fields
  /// the read rule tests, which is what makes the list query permitted.
  Future<List<Map<String, dynamic>>> exportRecipeSuggestionsMade(
    String userId, {
    int maxDocuments = 200,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.recipeSuggestions)
        .where('suggesterId', isEqualTo: userId),
    userId,
    ExportResourceType.recipeSuggestions,
    limit: maxDocuments,
  );

  /// Top-level `recipe_suggestions` made TO the user's recipes
  /// (`ownerId == userId`), which the user accepts or dismisses (P5-U27b).
  /// The other arm of the same read rule.
  Future<List<Map<String, dynamic>>> exportRecipeSuggestionsReceived(
    String userId, {
    int maxDocuments = 200,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.recipeSuggestions)
        .where('ownerId', isEqualTo: userId),
    userId,
    ExportResourceType.recipeSuggestions,
    limit: maxDocuments,
  );

  /// `users/{uid}/invited_recipes`: the recipes others have invited the user
  /// to.
  Future<List<Map<String, dynamic>>> exportInvitedRecipes(
    String userId, {
    int maxDocuments = 200,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.invitedRecipes),
    userId,
    ExportResourceType.invitedRecipes,
    limit: maxDocuments,
  );

  /// Top-level `recipe_invite_members` where `ownerId == userId`: whom the
  /// user has invited to their recipes. The filter is what the list rule
  /// tests.
  Future<List<Map<String, dynamic>>> exportRecipeInvitationsSent(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.recipeInviteMembers)
        .where('ownerId', isEqualTo: userId),
    userId,
    ExportResourceType.recipeInviteMembers,
    limit: maxDocuments,
  );

  /// Top-level `household_allergen_shares` where `userId == userId` — the
  /// user's own shared allergen lists, under every household id. The flat
  /// field is the filter the rules' owner arm can prove for a list query.
  Future<List<Map<String, dynamic>>> exportHouseholdAllergenShares(
    String userId, {
    int maxDocuments = 50,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.householdAllergenShares)
        .where('userId', isEqualTo: userId),
    userId,
    ExportResourceType.householdAllergenShares,
    limit: maxDocuments,
  );

  /// BUT-2151: live menus the user owns (`realtime_resources.ownerId`).
  Future<List<Map<String, dynamic>>> exportRealtimeResourcesOwned(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.realtimeResources)
        .where('ownerId', isEqualTo: userId),
    userId,
    ExportResourceType.realtimeResources,
    limit: maxDocuments,
  );

  /// BUT-2151: live menus the user takes part in (`participantIds`).
  Future<List<Map<String, dynamic>>> exportRealtimeResourcesAsParticipant(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.realtimeResources)
        .where('participantIds', arrayContains: userId),
    userId,
    ExportResourceType.realtimeResources,
    limit: maxDocuments,
  );

  /// BUT-2118: the user's `votes` documents by collection group, so a live
  /// menu they left is included. The rows come back unfiltered so a capped
  /// caller counts what the query returned; the caller keeps the ones whose
  /// `parent_collection` is `realtime_resources`.
  Future<List<Map<String, dynamic>>> exportLiveMenuVotesByUser(
    String userId, {
    int maxDocuments = 500,
  }) async {
    await _guardSelfExport(userId, ExportResourceType.liveMenuVotes);
    final snapshot = await firestore
        .collectionGroup(FirestoreCollections.liveMenuVotes)
        .where('userId', isEqualTo: userId)
        .limit(maxDocuments)
        .get();
    return snapshot.docs.map((doc) {
      final menu = doc.reference.parent.parent;
      return <String, dynamic>{
        'menu_id': menu?.id,
        // Null for a parent below the top level, so it never matches a
        // top-level collection name.
        'parent_collection': menu?.parent.parent == null
            ? menu?.parent.id
            : null,
        'data': doc.data(),
      };
    }).toList();
  }

  /// BUT-2413: the user's `poll_votes` rows by collection group, by the same
  /// predicate `deletePollVotes` erases them with, so what its message holds,
  /// and whether the user can still read that message, decides nothing.
  Future<List<Map<String, dynamic>>> exportPollVotesByUser(
    String userId, {
    int maxDocuments = 2000,
  }) async {
    await _guardSelfExport(userId, ExportResourceType.pollVotes);
    final snapshot = await firestore
        .collectionGroup(FirestoreCollections.pollVotes)
        .where('voterId', isEqualTo: userId)
        .limit(maxDocuments)
        .get();
    return snapshot.docs
        .map(
          (doc) => <String, dynamic>{
            'message_id': doc.reference.parent.parent?.id,
            'data': doc.data(),
          },
        )
        .toList();
  }

  // ── BUT-1732: shared shopping lists (Art. 15 ⊇ erased) ──

  /// Top-level `unified_shared_shopping_lists` where `ownerId == userId`.
  Future<List<Map<String, dynamic>>> exportSharedShoppingListsOwned(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.unifiedSharedShoppingLists)
        .where('ownerId', isEqualTo: userId),
    userId,
    ExportResourceType.sharedShoppingLists,
    limit: maxDocuments,
  );

  /// Shared lists carrying a `memberPermissions.<uid>` key — the lists the user
  /// has been given access to but does not own.
  ///
  /// `isNull: false`, NOT `isNotEqualTo: null`: the SDK builds its conditions
  /// with `if (isNotEqualTo != null) addCondition(...)` (query.dart:659), so a
  /// literal `null` argument adds NO condition at all and the probe degrades
  /// into an unfiltered read of the whole collection — refused outright by the
  /// read rule here, which would collapse this entire Art. 15 section into an
  /// error. `isNull: false` is the supported spelling of the same intent and
  /// maps to the `!= null` condition (query.dart:676-682).
  Future<List<Map<String, dynamic>>> exportSharedShoppingListsAsMember(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.unifiedSharedShoppingLists)
        .where('memberPermissions.$userId', isNull: false),
    userId,
    ExportResourceType.sharedShoppingLists,
    limit: maxDocuments,
  );

  // ── BUT-1450: notification analytics (Art. 15 ⊇ erased) ──

  /// `notification_history` where `userId == uid` — notifications the user
  /// received, carrying the human-readable title/body they saw. Most-recent
  /// first (the composite index userId+sentAt already exists).
  Future<List<Map<String, dynamic>>> exportNotificationHistory(
    String userId, {
    int maxDocuments = 2000,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.notificationHistory)
        .where('userId', isEqualTo: userId)
        .orderBy('sentAt', descending: true),
    userId,
    ExportResourceType.notificationHistory,
    limit: maxDocuments,
  );

  /// `notification_batches` where `userId == uid`.
  Future<List<Map<String, dynamic>>> exportNotificationBatches(
    String userId, {
    int maxDocuments = 500,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.notificationBatches)
        .where('userId', isEqualTo: userId),
    userId,
    ExportResourceType.notificationBatches,
    limit: maxDocuments,
  );

  /// `notification_engagement` where `userId == uid` — open/click events.
  Future<List<Map<String, dynamic>>> exportNotificationEngagement(
    String userId, {
    int maxDocuments = 1000,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.notificationEngagement)
        .where('userId', isEqualTo: userId),
    userId,
    ExportResourceType.notificationEngagement,
    limit: maxDocuments,
  );

  /// `notification_delivery` where `senderId == uid` — delivery records for
  /// notifications THIS user triggered toward others. The counterparty
  /// (`targetUserId`) is stored only as a UID and is exported as-is — NOT
  /// anonymised — per the Art. 15(4) include-the-counterparty decision (the
  /// friendly record is in notification_history, joined via notificationId).
  /// See `.claude/rules/accepted-deviations.md`.
  Future<List<Map<String, dynamic>>> exportNotificationDeliverySent(
    String userId, {
    int maxDocuments = 1000,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.notificationDelivery)
        .where('senderId', isEqualTo: userId),
    userId,
    ExportResourceType.notificationDelivery,
    limit: maxDocuments,
  );

  /// `notification_delivery` where `targetUserId == uid` — delivery records for
  /// notifications delivered TO this user. (Two-query union with the sent side;
  /// Firestore has no cross-field OR.)
  Future<List<Map<String, dynamic>>> exportNotificationDeliveryReceived(
    String userId, {
    int maxDocuments = 1000,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.notificationDelivery)
        .where('targetUserId', isEqualTo: userId),
    userId,
    ExportResourceType.notificationDelivery,
    limit: maxDocuments,
  );

  // ── Increment 5: pooled ratings ("Butlery-betyget") events (Art. 15 ⊇ erased) ──

  /// `users/{uid}/canonical_rating_events` subcollection — the user's frozen
  /// pooled-rating contributions (one doc per pool they voted in; doc-id =
  /// poolKey). The deletion cascade erases these, so Art. 15 right-of-access
  /// requires the export to include them. PSEUDONYMOUS, not anonymous
  /// (decision 12): the poolKey is a reproducible content hash tied to this uid.
  Future<List<Map<String, dynamic>>> exportCanonicalRatingEvents(
    String userId, {
    int maxDocuments = 1000,
  }) => _queryList(
    firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.canonicalRatingEvents),
    userId,
    ExportResourceType.canonicalRatingEvents,
    limit: maxDocuments,
  );
}
