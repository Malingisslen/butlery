/// Firebase implementation for friend category management.
/// Uses user-scoped subcollections (`users/{userId}/friend_categories`) for data isolation.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/social/group_hand_over_outcome.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/constants/firestore_collections.dart';

class FriendCategoryRepository extends BaseFirebaseRepository<FriendCategory> {
  FriendCategoryRepository({
    super.firestore,
    AuthRepository? authRepository,
    super.auditRepository,
    super.timestampProvider,
    FirebaseFunctions? functions,
  }) : _injectedFunctions = functions,
       super(
         authRepository: authRepository ?? FirebaseAuthRepository(),
       );

  /// Resolved lazily so constructing the repository never calls
  /// `FirebaseFunctions.instanceFor`, which throws in unit tests that do not
  /// initialise Firebase.
  final FirebaseFunctions? _injectedFunctions;
  FirebaseFunctions? _functionsCache;
  FirebaseFunctions get _functions => _functionsCache ??=
      (_injectedFunctions ??
      FirebaseFunctions.instanceFor(region: 'europe-west1'));

  CollectionReference<Map<String, dynamic>> _categoriesRef(String userId) =>
      firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreCollections.userFriendCategories);
  @override
  String get collectionName => FirestoreCollections.userFriendCategories;

  @override
  FriendCategory fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      FriendCategory.fromMap(doc.id, doc.data() ?? {});

  @override
  Map<String, dynamic> toFirestore(FriendCategory entity) =>
      entity.toFirestore();

  @override
  String getId(FriendCategory entity) => entity.id;
  @override
  Future<bool> validateCreatePermission(
    String userId,
    FriendCategory entity,
  ) async {
    return userId == entity.ownerId;
  }

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    FriendCategory? entity,
  ) async {
    if (entity == null) return false;
    return entity.ownerId == userId || entity.friendUserIds.contains(userId);
  }

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    FriendCategory entity,
  ) async {
    return entity.ownerId == userId;
  }

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async {
    // Only the owner can delete — fetch to check ownership
    try {
      final doc = await _categoriesRef(userId).doc(resourceId).get();
      if (!doc.exists) return false;
      final category = FriendCategory.fromMap(doc.id, doc.data() ?? {});
      return userId == category.ownerId;
    } catch (e) {
      return false;
    }
  }

  /// Save a friend category for a user (owner-only full write).
  Future<void> saveCategory(String userId, FriendCategory category) async {
    final currentUser = requireCurrentUserId();

    // Only the owner can do a full document write
    if (currentUser != userId) {
      throw PermissionDeniedException(
        'Only the owner can fully save a category. '
        'Use addSelfToCategory() for member self-addition.',
      );
    }

    // Validate required fields
    validateRequiredFields(
      data: category.toFirestore(),
      requiredFields: ['name', 'friendUserIds'],
      resourceType: 'friend category',
    );

    try {
      await _categoriesRef(userId).doc(category.id).set(category.toFirestore());
    } catch (e) {
      AppLogger.error('Failed to save category ${category.id}', e);
      rethrow;
    }

    logPermissionCheck(
      userId: currentUser,
      resource: 'friend_category',
      operation: 'create',
      granted: true,
      details: 'Category: ${category.id}, Owner: $userId',
    );
  }

  /// Add the current user to a category's member list (for invitation acceptance).
  /// Only modifies the friendUserIds field — cannot rename, change owner, or remove members.
  Future<void> addSelfToCategory(String ownerId, String categoryId) async {
    final currentUser = requireCurrentUserId();

    try {
      await _categoriesRef(ownerId).doc(categoryId).update({
        'friendUserIds': FieldValue.arrayUnion([currentUser]),
        'updatedAt': timestampProvider.serverTimestamp(),
      });
    } catch (e) {
      AppLogger.error('Failed to add self to category $categoryId', e);
      rethrow;
    }

    logPermissionCheck(
      userId: currentUser,
      resource: 'friend_category',
      operation: 'add_self_as_member',
      granted: true,
      details: 'Category: $categoryId, Owner: $ownerId',
    );
  }

  /// Remove the current user from a category's member list (leaving a group).
  /// Only touches the caller's own uid, which is all the rules let a member change.
  Future<void> removeSelfFromCategory(String ownerId, String categoryId) async {
    final currentUser = requireCurrentUserId();
    final ref = _categoriesRef(ownerId).doc(categoryId);

    await _requireConnection(ref, operation: 'remove_self_as_member');

    try {
      await ref.update({
        'friendUserIds': FieldValue.arrayRemove([currentUser]),
        'updatedAt': timestampProvider.serverTimestamp(),
      });
    } catch (e) {
      AppLogger.error('Failed to remove self from category $categoryId', e);
      rethrow;
    }

    logPermissionCheck(
      userId: currentUser,
      resource: 'friend_category',
      operation: 'remove_self_as_member',
      granted: true,
      details: 'Category: $categoryId, Owner: $ownerId',
    );
  }

  /// The group as the server has it. Offline, the write that follows would
  /// wait for the server indefinitely with nothing said, so it is refused
  /// here instead, as shopping lists do (BUT-2090, BUT-2778).
  Future<DocumentSnapshot<Map<String, dynamic>>> _requireConnection(
    DocumentReference<Map<String, dynamic>> ref, {
    required String operation,
  }) async {
    try {
      final snap = await ref.get();
      if (!snap.metadata.isFromCache) return snap;
    } on FirebaseException catch (e) {
      // What an offline read of a group this device never held throws.
      if (e.code != 'unavailable') rethrow;
    }
    final currentUser = requireCurrentUserId();
    logPermissionCheck(
      auditRepository: auditRepository,
      userId: currentUser,
      resource: 'friend_category',
      operation: operation,
      granted: false,
      details: 'Category: ${ref.id}, offline',
    );
    throw OfflineAccessControlChangeException(
      'Changing group ${ref.id} needs a connection',
      resource: 'friend_category:${ref.id}',
      userId: currentUser,
    );
  }

  /// Marks or unmarks [categoryId] as the owner's household and unmarks every
  /// group in [clear], all in one write or none of it (BUT-2777).
  Future<void> setHousehold(
    String ownerId,
    String categoryId, {
    required bool isHousehold,
    Set<String> clear = const {},
  }) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: ownerId,
      operation: 'change household group',
    );

    final groups = _categoriesRef(ownerId);
    final batch = firestore.batch();
    void mark(DocumentReference<Map<String, dynamic>> ref, bool value) =>
        batch.update(ref, {
          'isHousehold': value,
          'updatedAt': timestampProvider.serverTimestamp(),
        });

    await _requireConnection(
      groups.doc(categoryId),
      operation: 'set_household',
    );
    for (final id in clear.difference({categoryId})) {
      final old = await _requireConnection(
        groups.doc(id),
        operation: 'set_household',
      );
      // One deleted on another device would fail the whole batch.
      if (old.exists) mark(old.reference, false);
    }
    mark(groups.doc(categoryId), isHousehold);
    await batch.commit();

    logPermissionCheck(
      userId: currentUser,
      resource: 'friend_category',
      operation: 'set_household',
      granted: true,
      details: 'Category: $categoryId, cleared: ${clear.length}',
    );
  }

  /// Update a friend category.
  Future<void> updateCategory(
    String userId,
    String categoryId,
    Map<String, dynamic> data,
  ) async {
    // Validate user owns the category they're updating
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update friend category',
    );

    await _categoriesRef(userId).doc(categoryId).update(data);

    logPermissionCheck(
      userId: currentUser,
      resource: 'friend_category',
      operation: 'update',
      granted: true,
      details: 'Category: $categoryId',
    );
  }

  /// Delete a friend category.
  Future<void> deleteCategory(String userId, String categoryId) async {
    // Validate user owns the category they're deleting
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'delete friend category',
    );

    final ref = _categoriesRef(userId).doc(categoryId);
    await _requireConnection(ref, operation: 'delete');
    await ref.delete();

    logPermissionCheck(
      userId: currentUser,
      resource: 'friend_category',
      operation: 'delete',
      granted: true,
      details: 'Category: $categoryId',
    );
  }

  /// Fetch all categories for a user.
  Future<List<FriendCategory>> fetchCategories(String userId) async {
    final snap = await _categoriesRef(userId).get();
    return snap.docs
        .map((doc) => FriendCategory.fromMap(doc.id, doc.data()))
        .toList();
  }

  /// BUG-018 FIX: Fetch all categories where user is a member (across all users).
  /// Uses collectionGroup query to find categories in any user's collection
  /// where friendUserIds contains the specified userId.
  /// Note: The Firestore field is 'friendUserIds', not 'memberIds'.
  Future<List<FriendCategory>> fetchMemberCategories(String userId) async {
    final snap = await firestore
        .collectionGroup(FirestoreCollections.userFriendCategories)
        .where('friendUserIds', arrayContains: userId)
        .get();
    return snap.docs
        .map((doc) => FriendCategory.fromMap(doc.id, doc.data()))
        .toList();
  }

  /// Update category members.
  Future<void> updateCategoryMembers(
    String userId,
    String categoryId,
    List<String> memberIds,
  ) async {
    // Validate user owns the category they're updating
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update friend category members',
    );

    await _categoriesRef(userId).doc(categoryId).update({
      'friendUserIds': memberIds,
      'updatedAt': timestampProvider.serverTimestamp(),
    });

    logPermissionCheck(
      userId: currentUser,
      resource: 'friend_category',
      operation: 'update_members',
      granted: true,
      details: 'Category: $categoryId, Members: ${memberIds.length}',
    );
  }

  /// Get a specific category.
  Future<FriendCategory?> getCategory(String userId, String categoryId) async {
    final doc = await _categoriesRef(userId).doc(categoryId).get();
    if (!doc.exists) return null;
    return FriendCategory.fromMap(doc.id, doc.data() ?? {});
  }

  /// Add a friend to a category.
  Future<void> addFriendToCategory(
    String userId,
    String categoryId,
    String friendId,
  ) => _changeMembers(userId, categoryId, added: [friendId]);

  /// Remove a friend from a category.
  Future<void> removeFriendFromCategory(
    String userId,
    String categoryId,
    String friendId,
  ) => _changeMembers(userId, categoryId, removed: [friendId]);

  /// The owner's write of an existing group: the fields that changed between
  /// [previous] and [updated], and the members added or removed as array
  /// operations. Never the whole roster, so a member who left, or one the
  /// server seated, after [previous] was read keeps that change (BUT-2326).
  /// An update, not a set, so a group deleted meanwhile is not recreated.
  Future<void> updateOwnedCategory(
    String ownerId,
    FriendCategory previous,
    FriendCategory updated,
  ) async {
    final currentUser = requireCurrentUserId();
    if (currentUser != ownerId || previous.id != updated.id) {
      logPermissionCheck(
        auditRepository: auditRepository,
        userId: currentUser,
        resource: 'friend_category',
        operation: 'update',
        granted: false,
        details: 'Category: ${updated.id}',
      );
      throw PermissionDeniedException('Only the owner can update a category');
    }

    final before = previous.toFirestore();
    final after = updated.toFirestore();
    final fields = <String, dynamic>{
      for (final key in _ownerEditableFields)
        if (before[key] != after[key]) key: after[key],
    };
    final added = updated.friendUserIds
        .where((id) => !previous.friendUserIds.contains(id))
        .toList();
    final removed = previous.friendUserIds
        .where((id) => !updated.friendUserIds.contains(id))
        .toList();
    if (fields.isEmpty && added.isEmpty && removed.isEmpty) return;

    await _changeMembers(
      ownerId,
      updated.id,
      added: added,
      removed: removed,
      fields: fields,
    );
  }

  static const _ownerEditableFields = [
    'name',
    'description',
    'emoji',
    'sortOrder',
    'isDefault',
    'isHousehold',
  ];

  // Firestore cannot arrayUnion and arrayRemove one field in one update, so a
  // change that does both is two updates in one batch.
  Future<void> _changeMembers(
    String userId,
    String categoryId, {
    List<String> added = const [],
    List<String> removed = const [],
    Map<String, dynamic> fields = const {},
  }) async {
    final currentUser = requireCurrentUserId();
    await validateSelfOperation(
      currentUserId: currentUser,
      targetUserId: userId,
      operation: 'update friend category members',
    );

    final ref = _categoriesRef(userId).doc(categoryId);
    if (removed.isNotEmpty) {
      await _requireConnection(ref, operation: 'update_members');
    }
    final first = <String, dynamic>{
      ...fields,
      'updatedAt': timestampProvider.serverTimestamp(),
      if (added.isNotEmpty) 'friendUserIds': FieldValue.arrayUnion(added),
      if (added.isEmpty && removed.isNotEmpty)
        'friendUserIds': FieldValue.arrayRemove(removed),
    };
    if (added.isNotEmpty && removed.isNotEmpty) {
      final batch = firestore.batch()
        ..update(ref, first)
        ..update(ref, {'friendUserIds': FieldValue.arrayRemove(removed)});
      await batch.commit();
    } else {
      await ref.update(first);
    }

    logPermissionCheck(
      userId: currentUser,
      resource: 'friend_category',
      operation: 'update_members',
      granted: true,
      details:
          'Category: $categoryId, added: ${added.length}, '
          'removed: ${removed.length}',
    );
  }

  /// Hands the current user's group to [newOwnerId], a member, and takes the
  /// current user out of it. The server moves the group to the new owner's
  /// account, because the account a group is stored under is its owner.
  Future<GroupHandOverOutcome> handOverGroup(
    String categoryId,
    String newOwnerId,
  ) async {
    final currentUser = requireCurrentUserId();
    // The server decides ownership by where the group is stored, the app by
    // its `ownerId` field; a group moved by the old field-only transfer
    // passes the second and fails the first.
    final stored = await _storedUnder(currentUser, categoryId);
    if (stored != true) {
      if (stored == false) {
        _logHandOver(
          currentUser,
          categoryId,
          granted: false,
          code: 'not-stored-under-caller',
        );
      }
      return GroupHandOverOutcome.failed;
    }
    try {
      await _functions.httpsCallable('handOverGroup').call<Object?>(
        <String, dynamic>{'groupId': categoryId, 'newOwnerId': newOwnerId},
      );
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'failed-precondition') {
        _logHandOver(currentUser, categoryId, granted: false, code: e.code);
        return e.message == 'new-owner-not-in-household'
            ? GroupHandOverOutcome.newOwnerNotInHousehold
            : GroupHandOverOutcome.unavailable;
      }
      // The answer can be lost after the server committed.
      if (await _storedUnder(currentUser, categoryId) == false) {
        _logHandOver(currentUser, categoryId, granted: true);
        return GroupHandOverOutcome.done;
      }
      AppLogger.warning('Group handover not done: ${e.code}');
      if (e.code == 'permission-denied' || e.code == 'invalid-argument') {
        _logHandOver(currentUser, categoryId, granted: false, code: e.code);
      }
      return GroupHandOverOutcome.failed;
    }

    _logHandOver(currentUser, categoryId, granted: true);
    return GroupHandOverOutcome.done;
  }

  /// Null when the server could not be asked: offline, a cached answer could
  /// call a group gone that is not.
  Future<bool?> _storedUnder(String userId, String categoryId) async {
    try {
      final doc = await _categoriesRef(
        userId,
      ).doc(categoryId).get(const GetOptions(source: Source.server));
      return doc.exists;
    } catch (_) {
      return null;
    }
  }

  void _logHandOver(
    String userId,
    String categoryId, {
    required bool granted,
    String? code,
  }) {
    logPermissionCheck(
      auditRepository: granted ? null : auditRepository,
      userId: userId,
      resource: 'friend_category',
      operation: 'hand_over_group',
      granted: granted,
      details: code == null
          ? 'Category: $categoryId'
          : 'Category: $categoryId, code: $code',
    );
  }

  /// Get categories that contain a specific friend.
  Future<List<FriendCategory>> getCategoriesContainingFriend(
    String userId,
    String friendId,
  ) async {
    final categories = await fetchCategories(userId);
    return categories
        .where((category) => category.friendUserIds.contains(friendId))
        .toList();
  }

  /// Stream categories for real-time updates (owned by user).
  ///
  /// BUT-478: `.limit(100)` is defence-in-depth. Typical users have <20
  /// categories and there's no realistic upper bound enforced by the UI;
  /// without the limit a future regression or adversarial write could blow
  /// up snapshot payload size on every change. 100 is well clear of the
  /// real ceiling while keeping the listener bounded.
  Stream<List<FriendCategory>> categoriesStream(String userId) {
    return _categoriesRef(userId)
        .limit(100)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => FriendCategory.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  /// BUG-018 FIX: Stream categories where user is a member (across all users).
  /// Uses collectionGroup query to find categories in any user's collection
  /// where friendUserIds contains the specified userId.
  /// Note: The Firestore field is 'friendUserIds', not 'memberIds' (which is just a Dart alias).
  Stream<List<FriendCategory>> memberCategoriesStream(String userId) {
    return firestore
        .collectionGroup(FirestoreCollections.userFriendCategories)
        .where('friendUserIds', arrayContains: userId)
        .limit(200)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => FriendCategory.fromMap(doc.id, doc.data()))
              .toList(),
        );
  }

  /// Get category statistics for a user.
  Future<Map<String, dynamic>> getCategoryStatistics(String userId) async {
    final categories = await fetchCategories(userId);
    final totalMembers = categories.fold<int>(
      0,
      (total, cat) => total + cat.friendUserIds.length,
    );
    final averageSize = categories.isNotEmpty
        ? (totalMembers / categories.length).round()
        : 0;
    final largestCategory = categories.isNotEmpty
        ? categories.reduce(
            (a, b) => a.friendUserIds.length > b.friendUserIds.length ? a : b,
          )
        : null;

    return {
      'totalCategories': categories.length,
      'totalMembers': totalMembers,
      'averageSize': averageSize,
      'largestCategorySize': largestCategory?.friendUserIds.length ?? 0,
      'largestCategoryName': largestCategory?.name,
      'hasCategories': categories.isNotEmpty,
    };
  }

  /// Search categories by name.
  Future<List<FriendCategory>> searchCategories(
    String userId,
    String query,
  ) async {
    final categories = await fetchCategories(userId);
    final lowercaseQuery = query.toLowerCase();

    return categories.where((category) {
      return category.name.toLowerCase().contains(lowercaseQuery) ||
          (category.description?.toLowerCase().contains(lowercaseQuery) ??
              false);
    }).toList();
  }

  /// Get empty categories (categories with no members).
  Future<List<FriendCategory>> getEmptyCategories(String userId) async {
    final categories = await fetchCategories(userId);
    return categories
        .where((category) => category.friendUserIds.isEmpty)
        .toList();
  }

  /// Get largest categories (sorted by member count).
  Future<List<FriendCategory>> getLargestCategories(
    String userId, {
    int limit = 5,
  }) async {
    final categories = await fetchCategories(userId);
    categories.sort(
      (a, b) => b.friendUserIds.length.compareTo(a.friendUserIds.length),
    );
    return categories.take(limit).toList();
  }

  /// Check if a category name already exists for a user.
  Future<bool> categoryNameExists(
    String userId,
    String name, {
    String? excludeCategoryId,
  }) async {
    final categories = await fetchCategories(userId);
    return categories.any(
      (category) =>
          category.name.toLowerCase() == name.toLowerCase() &&
          category.id != excludeCategoryId,
    );
  }
}
