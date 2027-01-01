import 'package:clock/clock.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:uuid/uuid.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/events/group_events.dart';
import 'package:butlery/services/unified/operations/friends_management_operations.dart';
import 'package:butlery/services/unified/operations/friends_invitations_operations.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';

/// Why a member could not be taken out of a group. [onlyAdult] is the server
/// refusing a removal from a household group (BUT-2764).
enum MemberRemovalFailure {
  groupMissing,
  noPermission,
  notSaved,
  onlyAdult,
  offline,
}

/// What became of a change of the household mark.
enum HouseholdChange { saved, offline, notSaved }

/// Friend categories operations handling category CRUD, friend assignment, bulk operations, permissions, and organization analytics.
class FriendsCategoriesOperations {
  final PermissionService _permissionService;
  final String? Function() _getCurrentUserId;
  final List<FriendCategory> Function() _getCategoriesList;
  final List<UserProfile> Function() _getFriendsList;
  final Map<String, Set<String>> Function()
  _getFriendCategoryRelationshipsInternal;
  final void Function(FriendCategory) _addCategoryInternal;
  final void Function(String, FriendCategory) _updateCategoryInternalCallback;
  final void Function(String) _removeCategoryInternal;
  final void Function(String, String) _addFriendToCategoryInternal;
  final Future<void> Function(FriendCategory, {FriendCategory? previous})
  _syncCategoryToFirebaseInternal;
  final Future<void> Function(
    String, {
    required bool isHousehold,
    required Set<String> clear,
  })
  _setHouseholdInternal;
  final Future<void> Function(String) _deleteCategoryFromFirebaseInternal;
  final Future<void> Function() _refresh;
  final FriendsManagementOperations Function() _getManagement;
  final FriendsInvitationsOperations Function() _getInvitations;

  FriendsCategoriesOperations({
    required PermissionService permissionService,
    required String? Function() getCurrentUserId,
    required List<FriendCategory> Function() getCategoriesList,
    required List<UserProfile> Function() getFriendsList,
    required Map<String, Set<String>> Function()
    getFriendCategoryRelationshipsInternal,
    required void Function(FriendCategory) addCategoryInternal,
    required void Function(String, FriendCategory) updateCategoryInternal,
    required void Function(String) removeCategoryInternal,
    required void Function(String, String) addFriendToCategoryInternal,
    required Future<void> Function(FriendCategory, {FriendCategory? previous})
    syncCategoryToFirebaseInternal,
    required Future<void> Function(
      String, {
      required bool isHousehold,
      required Set<String> clear,
    })
    setHouseholdInternal,
    required Future<void> Function(String) deleteCategoryFromFirebaseInternal,
    required Future<void> Function() refresh,
    required FriendsManagementOperations Function() getManagement,
    required FriendsInvitationsOperations Function() getInvitations,
  }) : _permissionService = permissionService,
       _getCurrentUserId = getCurrentUserId,
       _getCategoriesList = getCategoriesList,
       _getFriendsList = getFriendsList,
       _getFriendCategoryRelationshipsInternal =
           getFriendCategoryRelationshipsInternal,
       _addCategoryInternal = addCategoryInternal,
       _updateCategoryInternalCallback = updateCategoryInternal,
       _removeCategoryInternal = removeCategoryInternal,
       _addFriendToCategoryInternal = addFriendToCategoryInternal,
       _syncCategoryToFirebaseInternal = syncCategoryToFirebaseInternal,
       _setHouseholdInternal = setHouseholdInternal,
       _deleteCategoryFromFirebaseInternal = deleteCategoryFromFirebaseInternal,
       _refresh = refresh,
       _getManagement = getManagement,
       _getInvitations = getInvitations;

  Future<String?> createCategory({
    required String name,
    String description = '',
    bool isPrivate = false,
    String? icon,
    List<String>? initialMemberIds,
  }) async {
    if (!_permissionService.isAuthenticated) {
      AppLogger.warning('Cannot create category: User not logged in');
      return null;
    }

    final currentUserId = _getCurrentUserId();
    if (currentUserId == null) {
      AppLogger.warning('Cannot create category: User ID not available');
      return null;
    }

    if (name.trim().isEmpty) {
      AppLogger.warning('Category name cannot be empty');
      return null;
    }

    if (_categoryNameExists(name.trim())) {
      AppLogger.warning('Category name already exists: $name');
      return null;
    }

    try {
      // Create category internally
      final categoryId = const Uuid().v4();

      final category = FriendCategory(
        id: categoryId,
        name: name.trim(),
        description: description.trim(),
        ownerId: currentUserId,
        createdAt: clock.now(),
        updatedAt: clock.now(),
        emoji: icon,
        friendUserIds: [currentUserId], // Add owner as member
      );

      _addCategoryInternal(category);
      await _syncCategoryToFirebaseInternal(category);

      // ✅ FIXED: If initial members provided, send invitations instead of directly adding
      // This prevents the "0 invites sent" issue when trying to invite initial members later
      if (initialMemberIds != null && initialMemberIds.isNotEmpty) {
        try {
          final results = await _getInvitations().sendGroupInvitations(
            userIds: initialMemberIds,
            groupId: categoryId,
          );
          final sentCount = results.values.where((sent) => sent).length;
          AppLogger.success(
            '✅ Category created with $sentCount invitations sent: $name',
          );
        } catch (memberError) {
          AppLogger.warning(
            '⚠️ Category created but failed to send some invitations: $memberError',
          );
          // Continue anyway - category was created successfully
        }
      } else {
        AppLogger.success('✅ Category created: $name');
      }

      return categoryId;
    } catch (e) {
      AppLogger.error('Error creating category: $name', e);
      return null;
    }
  }

  Future<bool> updateCategory({
    required String categoryId,
    String? name,
    String? description,
    String? icon,
    bool? isPrivate,
  }) async {
    final category = getCategoryById(categoryId);
    if (category == null) {
      AppLogger.warning('Category not found: $categoryId');
      // Try refreshing state before giving up
      await _refresh();
      final refreshedCategory = getCategoryById(categoryId);
      if (refreshedCategory == null) {
        return false;
      }
      return await _performCategoryUpdate(
        refreshedCategory,
        name,
        description,
        icon,
        isPrivate,
      );
    }

    return await _performCategoryUpdate(
      category,
      name,
      description,
      icon,
      isPrivate,
    );
  }

  Future<bool> _performCategoryUpdate(
    FriendCategory category,
    String? name,
    String? description,
    String? icon,
    bool? isPrivate,
  ) async {
    final categoryId = category.id;

    if (!_canEditCategory(category)) {
      AppLogger.warning('No permission to edit category: $categoryId');
      return false;
    }

    if (name != null && name.trim().isEmpty) {
      AppLogger.warning('Category name cannot be empty');
      return false;
    }

    try {
      final updatedCategory = category.copyWith(
        name: name?.trim(),
        description: description?.trim(),
        emoji: icon,
        updatedAt: clock.now(),
      );

      // Update local state first
      _updateCategoryInternalCallback(categoryId, updatedCategory);

      // Sync to Firebase (single call - duplicate was causing false failure)
      await _syncCategoryToFirebaseInternal(
        updatedCategory,
        previous: category,
      );

      AppLogger.success('Category updated: ${updatedCategory.name}');
      return true;
    } catch (e) {
      AppLogger.error('Error updating category: $categoryId', e);
      return false;
    }
  }

  /// Throws [OfflineAccessControlChangeException] without a connection, so
  /// the dialog that asked can say so.
  Future<bool> deleteCategory(String categoryId) async {
    final category = getCategoryById(categoryId);
    if (category == null) {
      AppLogger.warning('Category not found: $categoryId');
      return false;
    }

    if (!_canDeleteCategory(category)) {
      AppLogger.warning('No permission to delete category: $categoryId');
      return false;
    }

    try {
      await _deleteCategoryFromFirebaseInternal(categoryId);

      // Remove all friend-category relationships for this category
      final friendCategoryRelationships =
          _getFriendCategoryRelationshipsInternal();
      for (final friendId in friendCategoryRelationships.keys.toList()) {
        friendCategoryRelationships[friendId]?.remove(categoryId);
        if (friendCategoryRelationships[friendId]?.isEmpty == true) {
          friendCategoryRelationships.remove(friendId);
        }
      }

      // Use the internal remove method that handles caching and notifications
      _removeCategoryInternal(categoryId);

      AppLogger.success('✅ Category deleted: ${category.name}');
      return true;
    } on OfflineAccessControlChangeException {
      rethrow;
    } catch (e) {
      AppLogger.error('Error deleting category: $categoryId', e);
      return false;
    }
  }

  Future<bool> addFriendToCategory(
    String friendId,
    String categoryId, {
    bool skipFriendshipCheck = false,
    bool skipPermissionCheck = false,
  }) async {
    AppLogger.info(
      '🔄 [ADD_TO_CATEGORY] Starting - friendId: ${friendId.maskedUserId}, categoryId: $categoryId, skipFriendshipCheck: $skipFriendshipCheck, skipPermissionCheck: $skipPermissionCheck',
    );

    final category = getCategoryById(categoryId);
    if (category == null) {
      AppLogger.warning('❌ [ADD_TO_CATEGORY] Category not found: $categoryId');
      return false;
    }

    AppLogger.info('📋 [ADD_TO_CATEGORY] Found category: ${category.name}');

    // ✅ FIXED: Skip friendship check when accepting invitations (users don't need to be friends first)
    if (!skipFriendshipCheck && !_getManagement().isFriend(friendId)) {
      AppLogger.warning(
        '❌ [ADD_TO_CATEGORY] User is not a friend: ${friendId.maskedUserId}',
      );
      return false;
    }

    if (!skipFriendshipCheck) {
      AppLogger.info('✅ [ADD_TO_CATEGORY] Friendship check passed');
    } else {
      AppLogger.info('⏭️ [ADD_TO_CATEGORY] Friendship check skipped');
    }

    if (isFriendInCategory(friendId, categoryId)) {
      AppLogger.warning(
        '⚠️ [ADD_TO_CATEGORY] Friend already in category: ${friendId.maskedUserId} -> $categoryId',
      );
      return true; // Not an error, just already done
    }

    // ✅ FIXED: Skip permission check when accepting invitations (user is joining, not editing)
    if (!skipPermissionCheck && !_canEditCategory(category)) {
      AppLogger.warning(
        '❌ [ADD_TO_CATEGORY] No permission to edit category: $categoryId',
      );
      return false;
    }

    if (!skipPermissionCheck) {
      AppLogger.info('✅ [ADD_TO_CATEGORY] Permission check passed');
    } else {
      AppLogger.info('⏭️ [ADD_TO_CATEGORY] Permission check skipped');
    }

    AppLogger.info('📝 [ADD_TO_CATEGORY] Adding friend to category locally...');
    _addFriendToCategoryInternal(friendId, categoryId);

    AppLogger.info('☁️ [ADD_TO_CATEGORY] Syncing to Firebase...');
    final categoryToSync = getCategoryById(categoryId);
    if (categoryToSync != null) {
      await _syncCategoryToFirebaseInternal(categoryToSync, previous: category);
      AppLogger.success(
        '✅ [ADD_TO_CATEGORY] Successfully added friend to category and synced',
      );
    } else {
      AppLogger.warning('⚠️ [ADD_TO_CATEGORY] Category not found for sync');
    }

    return true;
  }

  Future<bool> removeFriendFromCategory(
    String friendId,
    String categoryId,
  ) async {
    return (await removeFriendFromCategoryWithReason(friendId, categoryId)) ==
        null;
  }

  /// Null means the friend is out of the category.
  Future<MemberRemovalFailure?> removeFriendFromCategoryWithReason(
    String friendId,
    String categoryId,
  ) async {
    final category = getCategoryById(categoryId);
    if (category == null) {
      AppLogger.warning('Category not found: $categoryId');
      return MemberRemovalFailure.groupMissing;
    }

    final isInCategory = isFriendInCategory(friendId, categoryId);

    if (!isInCategory) {
      AppLogger.warning(
        'Friend not in category: ${friendId.maskedUserId} -> $categoryId',
      );
      return null; // Not an error, just already removed
    }

    final currentUserId = _permissionService.currentUserId;
    final isLeaving =
        currentUserId != null &&
        friendId == currentUserId &&
        currentUserId != category.ownerId;

    if (!isLeaving && !_canEditCategory(category)) {
      AppLogger.warning('No permission to edit category: $categoryId');
      return MemberRemovalFailure.noPermission;
    }

    try {
      final updatedCategory = category.copyWith(
        friendUserIds: category.friendUserIds
            .where((id) => id != friendId)
            .toList(),
        updatedAt: clock.now(),
      );

      // Server first: a refused or offline removal must leave the member on
      // screen.
      await _syncCategoryToFirebaseInternal(
        updatedCategory,
        previous: category,
      );
      _applyMemberRemovalLocally(friendId, categoryId, updatedCategory);

      AppLogger.success(
        '✅ Friend removed from category: ${friendId.maskedUserId} -> $categoryId',
      );

      // Emit event bus notification for UI updates
      GroupEventBus.memberRemoved();

      return null;
    } on OfflineAccessControlChangeException {
      return MemberRemovalFailure.offline;
    } catch (e) {
      AppLogger.error('Error removing friend from category', e);
      // The repository lets Firestore's own exception through unwrapped.
      final refused = e is FirebaseException && e.code == 'permission-denied';
      return refused && category.isHousehold && !isLeaving
          ? MemberRemovalFailure.onlyAdult
          : MemberRemovalFailure.notSaved;
    }
  }

  void _applyMemberRemovalLocally(
    String friendId,
    String categoryId,
    FriendCategory updatedCategory,
  ) {
    final friendCategoryRelationships =
        _getFriendCategoryRelationshipsInternal();

    friendCategoryRelationships[friendId]?.remove(categoryId);
    if (friendCategoryRelationships[friendId]?.isEmpty == true) {
      friendCategoryRelationships.remove(friendId);
    }

    _updateCategoryInternalCallback(categoryId, updatedCategory);
  }

  Future<bool> moveFriendToCategory({
    required String friendId,
    required String fromCategoryId,
    required String toCategoryId,
  }) async {
    if (fromCategoryId == toCategoryId) {
      return true; // Already in target category
    }

    // Remove from source category
    final removeSuccess = await removeFriendFromCategory(
      friendId,
      fromCategoryId,
    );
    if (!removeSuccess) return false;

    // Add to target category
    return await addFriendToCategory(friendId, toCategoryId);
  }

  Future<Map<String, bool>> addMultipleFriendsToCategory(
    List<String> friendIds,
    String categoryId,
  ) async {
    final results = <String, bool>{};

    for (final friendId in friendIds) {
      results[friendId] = await addFriendToCategory(friendId, categoryId);
    }

    return results;
  }

  Future<Map<String, bool>> removeMultipleFriendsFromCategory(
    List<String> friendIds,
    String categoryId,
  ) async {
    final results = <String, bool>{};

    for (final friendId in friendIds) {
      results[friendId] = await removeFriendFromCategory(friendId, categoryId);
    }

    return results;
  }

  Future<String?> createCategoryWithFriends({
    required String name,
    String description = '',
    required List<String> friendIds,
  }) async {
    final categoryId = await createCategory(
      name: name,
      description: description,
      initialMemberIds: friendIds,
    );

    return categoryId;
  }

  FriendCategory? getCategoryById(String categoryId) {
    return _getCategoriesList()
        .where((category) => category.id == categoryId)
        .firstOrNull;
  }

  FriendCategory? getCategoryByName(String name) {
    return _getCategoriesList()
        .where((category) => category.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
  }

  List<FriendCategory> getAllCategories() {
    return _getCategoriesList();
  }

  List<FriendCategory> getOwnedCategories() {
    return _getCategoriesList()
        .where((category) => category.ownerId == _getCurrentUserId())
        .toList();
  }

  List<FriendCategory> getMemberCategories() {
    if (!_permissionService.isAuthenticated) return [];

    return _getCategoriesList()
        .where((category) => category.memberIds.contains(_getCurrentUserId()))
        .toList();
  }

  List<UserProfile> getFriendsInCategory(String categoryId) {
    final category = getCategoryById(categoryId);
    if (category == null) return [];

    return _getFriendsList()
        .where((friend) => category.memberIds.contains(friend.uid))
        .toList();
  }

  List<FriendCategory> getCategoriesForFriend(String friendId) {
    return _getCategoriesList()
        .where((category) => category.memberIds.contains(friendId))
        .toList();
  }

  List<UserProfile> getUncategorizedFriends() {
    final categorizedFriendIds = <String>{};

    for (final category in _getCategoriesList()) {
      categorizedFriendIds.addAll(category.memberIds);
    }

    return _getFriendsList()
        .where((friend) => !categorizedFriendIds.contains(friend.uid))
        .toList();
  }

  bool isFriendInCategory(String friendId, String categoryId) {
    final category = getCategoryById(categoryId);
    return category?.memberIds.contains(friendId) ?? false;
  }

  bool _categoryNameExists(String name) {
    return _getCategoriesList().any(
      (category) => category.name.toLowerCase() == name.toLowerCase(),
    );
  }

  int getCategoryMemberCount(String categoryId) {
    final category = getCategoryById(categoryId);
    return category?.memberIds.length ?? 0;
  }

  bool isCategoryEmpty(String categoryId) {
    return getCategoryMemberCount(categoryId) == 0;
  }

  Map<String, dynamic> getCategoryStats() {
    final categories = getAllCategories();
    final totalCategories = categories.length;
    final ownedCategories = getOwnedCategories().length;
    final memberCategories = getMemberCategories().length;
    final uncategorizedCount = getUncategorizedFriends().length;

    return {
      'totalCategories': totalCategories,
      'ownedCategories': ownedCategories,
      'memberCategories': memberCategories,
      'uncategorizedFriends': uncategorizedCount,
      'averageMembersPerCategory': totalCategories > 0
          ? categories.map((c) => c.memberIds.length).reduce((a, b) => a + b) /
                totalCategories
          : 0.0,
    };
  }

  bool _canEditCategory(FriendCategory category) {
    final currentUserId = _permissionService.currentUserId;

    // Can edit if owner
    if (currentUserId == category.ownerId) {
      return true;
    }

    // Or if has admin permissions
    return _permissionService.isGroupAdmin(category.id);
  }

  bool _canDeleteCategory(FriendCategory category) {
    final currentUserId = _permissionService.currentUserId;

    // Can delete if owner
    if (currentUserId == category.ownerId) {
      return true;
    }

    // Or if has delete permissions
    return _permissionService.canDeleteGroup(category.id);
  }

  // FUTURE IMPLEMENTATION NOTE: Public/private friend categories
  // When implemented, will need a method to check view permissions:
  // - Public categories: viewable by anyone
  // - Private categories: viewable by owner and members only
  // Implementation will be added when privacy feature is developed

  Future<void> setCategoryPrivacy(
    String categoryId, {
    required bool isPublic,
  }) async {
    AppLogger.info(
      '🔒 Privacy setting requested for category: $categoryId (public: $isPublic)',
    );

    // Feature not yet implemented — return gracefully instead of crashing
    AppLogger.warning(
      '⚠️ Friend category privacy controls are not yet available',
    );
  }

  List<FriendCategory> get categoriesList => _getCategoriesList();

  Future<void> migrateOwnersAsMembers() async {
    final categories = getAllCategories();

    final currentUserId = _getCurrentUserId();
    for (final category in categories) {
      // Only the owner can seat the owner; a member's copy has nothing to write.
      if (category.ownerId != currentUserId) continue;
      if (!category.friendUserIds.contains(category.ownerId)) {
        final updatedCategory = category.copyWith(
          friendUserIds: [...category.friendUserIds, category.ownerId],
          updatedAt: clock.now(),
        );

        _updateCategoryInternalCallback(category.id, updatedCategory);
        await _syncCategoryToFirebaseInternal(
          updatedCategory,
          previous: category,
        );
      }
    }
  }

  Future<bool> assignFriendToCategory(
    String friendId,
    String categoryId,
  ) async {
    return await addFriendToCategory(friendId, categoryId);
  }

  Future<void> refresh() async {
    await _refresh();
  }

  /// Marks or unmarks the current user's group as their household. Only one
  /// of a person's groups is, so marking one unmarks the others, in one write.
  Future<HouseholdChange> toggleHousehold(
    String categoryId,
    bool isHousehold,
  ) async {
    final category = getCategoryById(categoryId);
    final userId = _permissionService.currentUserId;
    if (category == null || category.ownerId != userId) {
      return HouseholdChange.notSaved;
    }
    final others = [
      if (isHousehold)
        for (final c in _getCategoriesList())
          if (c.isHousehold && c.id != categoryId && c.ownerId == userId) c,
    ];

    // Server first: a refused change must leave the switch showing the truth.
    try {
      await _setHouseholdInternal(
        categoryId,
        isHousehold: isHousehold,
        clear: {for (final c in others) c.id},
      );
    } on OfflineAccessControlChangeException {
      return HouseholdChange.offline;
    } catch (e) {
      AppLogger.error('Failed to toggle household: $e');
      return HouseholdChange.notSaved;
    }
    for (final c in others) {
      _updateCategoryInternalCallback(c.id, c.copyWith(isHousehold: false));
    }
    _updateCategoryInternalCallback(
      categoryId,
      category.copyWith(isHousehold: isHousehold),
    );
    return HouseholdChange.saved;
  }
}
