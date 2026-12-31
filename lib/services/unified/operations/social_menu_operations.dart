import 'package:butlery/repositories/firebase/modules/menu_sharing_module.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/unified/operations/menu_share_writes.dart';
import 'package:butlery/services/permission_service.dart';

import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';

import 'package:butlery/models/user_profile.dart';

/// Social menu operations for friend-based and group sharing with import/export and activity tracking.
/// Follows SRP - handles only social menu interactions (not basic CRUD or recipe operations).
/// ```dart
/// await ops.shareMenuWithFriends(menu: m, friendUserIds: [id1], message: 'Veckans meny');
/// await ops.shareMenuWithGroup(menu: m, categoryId: groupId);
/// await ops.importSharedMenu(sharedMenuId);
/// ```
class SocialMenuOperations {
  final MenuSharingModule _shares;
  final UnifiedFriendsService _friendsService;
  final PermissionService _permissionService;
  final UserService _userService;
  final ShareRecipientFilter _filterShareRecipients;

  SocialMenuOperations({
    required FirebaseFirestore firestore,
    required UnifiedFriendsService friendsService,
    required PermissionService permissionService,
    required UserService userService,
    required ShareRecipientFilter filterShareRecipients,
  }) : _shares = MenuSharingModule(firestore),
       _filterShareRecipients = filterShareRecipients,
       _friendsService = friendsService,
       _permissionService = permissionService,
       _userService = userService;

  /// Share menu with selected friends
  Future<bool> shareMenuWithFriends({
    required Map<String, List<Recipe>> menu,
    required List<String> friendUserIds,
    String? message,
    String? customTitle,
    String? originalMenuId,
    List<WeekTemplateEntry> weekEntries = const [],
  }) async {
    try {
      if (menu.isEmpty) {
        AppLogger.error('Cannot share empty menu');
        return false;
      }

      if (friendUserIds.isEmpty) {
        AppLogger.error('No friends selected for sharing');
        return false;
      }
      // BUT-2169: nothing new is shared across a block, in either direction.
      friendUserIds = await _filterShareRecipients(friendUserIds);
      if (friendUserIds.isEmpty) return false;

      if (!_permissionService.isAuthenticated) {
        AppLogger.error('User must be authenticated to share menu');
        return false;
      }

      final currentUser = _permissionService.currentUser;
      if (currentUser == null) return false;

      // BUT-1775, applying BUT-1705/BUT-1736: `profileDisplayName`, NOT
      // `PermissionService.currentUser`, which is synthesized straight from
      // `FirebaseAuth.currentUser` and therefore carries the legal name on the
      // user's Google/Apple account — never a name they chose to expose. This
      // value is PERSISTED as `sharedByDisplayName` on documents every
      // recipient reads and lands verbatim in their GDPR export, and it is the
      // PROFILE name that `on-profile-updated.ts` renames and that account
      // deletion scrubs, so an Auth-sourced stamp would be both unconsented and
      // un-erasable.
      final sharedByDisplayName = _userService.profileDisplayName.orEmpty();

      // Validate that all friend IDs are actual friends
      final userFriends = _friendsService.friends.map((f) => f.uid).toSet();
      final invalidFriendIds = friendUserIds
          .where((id) => !userFriends.contains(id))
          .toList();

      if (invalidFriendIds.isNotEmpty) {
        AppLogger.error('Invalid friend IDs: ${invalidFriendIds.join(', ')}');
        return false;
      }

      // Same source as `sharedByDisplayName` above, for the same reason. This
      // one is easy to miss because it reads as CONTENT rather than
      // attribution — but the default title is persisted on the shared document,
      // rendered to every recipient, and exported verbatim, and
      // `on-profile-updated.ts` does not rename a title. An Auth-sourced legal
      // name here would be the one copy the rename propagator and the deletion
      // cascade can never reach.
      final knownName = knownStoredName(sharedByDisplayName);
      final menuTitle =
          customTitle ??
          (knownName == null
              ? AppLocale.current.menuCardSharedMenu
              : AppLocale.current.menuDefaultTitle(knownName));

      // `sharedToUserIds` is the spelling `firestore.rules` and the GDPR
      // export both speak. Without
      // it a shared menu is unreadable AND unexportable to the very people it
      // was shared with.
      final menuData = menuShareRow(
        sharerId: currentUser.uid,
        sharerName: sharedByDisplayName,
        sharerAvatarUrl: _userService.profileAvatarUrl,
        title: menuTitle,
        message: message?.trim(),
        menu: menu,
        recipientIds: friendUserIds,
        weekEntries: weekEntries,
        originalMenuId: originalMenuId,
      );

      if (!await _shares.share(
        userId: currentUser.uid,
        sharedByDisplayName: sharedByDisplayName,
        menuTitle: menuTitle,
        menuData: menuData,
        friendUserIds: friendUserIds,
      )) {
        return false;
      }

      AppLogger.success(
        '✅ Menu shared successfully with ${friendUserIds.length} friends',
      );
      return true;
    } catch (e) {
      AppLogger.error('Failed to share menu with friends', e);
      return false;
    }
  }

  /// Saved menu id -> who it was shared with; one query for all menus.
  Future<Map<String, Set<String>>> getOwnMenuShares() async {
    final uid = _permissionService.currentUserId;
    if (uid == null) return {};
    return _shares.recipients(uid);
  }

  Future<List<UserProfile>> getShareRecipientProfiles(List<String> ids) async =>
      (await _userService.getUserProfiles(ids)).profiles;

  /// Share menu with friend category/group
  Future<bool> shareMenuWithGroup({
    required Map<String, List<Recipe>> menu,
    required String categoryId,
    String? message,
    String? customTitle,
  }) async {
    try {
      // Get friends in the specified category
      final friendsInCategory = _friendsService.categories.getFriendsInCategory(
        categoryId,
      );

      if (friendsInCategory.isEmpty) {
        AppLogger.error('No friends found in category');
        return false;
      }

      final friendIds = friendsInCategory.map((f) => f.uid).toList();

      // Use existing shareMenuWithFriends method
      final categoryName =
          _friendsService.categories.getCategoryById(categoryId)?.name ??
          AppLocale.current.menuShareGroupFallback;
      final enhancedTitle =
          customTitle ?? AppLocale.current.menuShareGroupTitle(categoryName);

      return await shareMenuWithFriends(
        menu: menu,
        friendUserIds: friendIds,
        message: message,
        customTitle: enhancedTitle,
      );
    } catch (e) {
      AppLogger.error('Failed to share menu with group', e);
      return false;
    }
  }

  /// Get menus shared by current user
  Future<List<Map<String, dynamic>>> getMenusSharedByMe() async {
    try {
      if (!_permissionService.isAuthenticated) return [];

      final currentUserId = _permissionService.currentUserId;
      if (currentUserId == null) return [];

      final rows = await _shares.own(currentUserId);

      return rows.map((doc) {
        final data = doc.data();
        return {
          'id': doc.id,
          'title': data['title'] ?? '?',
          'sharedAt': data['sharedAt'],
          'totalRecipes': data['totalRecipes'] ?? 0,
          'sharedWithCount': (data['sharedToUserIds'] as List?)?.length ?? 0,
          'description': data['description'],
        };
      }).toList();
    } catch (e) {
      AppLogger.error('Failed to get shared menus', e);
      return [];
    }
  }

  /// Get menus shared with current user
  Future<List<Map<String, dynamic>>> getMenusSharedWithMe() async {
    try {
      if (!_permissionService.isAuthenticated) return [];

      final currentUserId = _permissionService.currentUserId;
      if (currentUserId == null) return [];

      final pointerDocs = await _shares.received(currentUserId);
      if (pointerDocs.isEmpty) return [];

      final pointerDataById = <String, Map<String, dynamic>>{};
      final sharedMenuIds = <String>[];
      for (final doc in pointerDocs) {
        final data = doc.data();
        final sharedMenuId = data['sharedMenuId'] as String?;
        if (sharedMenuId != null) {
          pointerDataById[sharedMenuId] = data;
          sharedMenuIds.add(sharedMenuId);
        }
      }

      if (sharedMenuIds.isEmpty) return [];

      final menuDocsById = await _shares.readable(sharedMenuIds);

      final sharedMenus = <Map<String, dynamic>>[];
      for (final sharedMenuId in sharedMenuIds) {
        final menuData = menuDocsById[sharedMenuId];
        if (menuData != null && menuData['isActive'] == true) {
          final pointerData = pointerDataById[sharedMenuId]!;
          sharedMenus.add({
            'id': sharedMenuId,
            'title': menuData['title'] ?? '?',
            'sharedByDisplayName': menuData['sharedByDisplayName'] ?? '?',
            'sharedByAvatarUrl': menuData['sharedByAvatarUrl'],
            'sharedAt': pointerData['sharedAt'],
            'totalRecipes': menuData['totalRecipes'] ?? 0,
            'description': menuData['description'],
            'isViewed': pointerData['isViewed'] ?? false,
            'isImported': pointerData['isImported'] ?? false,
          });
        }
      }

      return sharedMenus;
    } catch (e) {
      AppLogger.error('Failed to get menus shared with me', e);
      return [];
    }
  }

  /// Import shared menu to local saved menus
  Future<bool> importSharedMenu(String sharedMenuId) async {
    try {
      if (!_permissionService.isAuthenticated) {
        return false;
      }

      final currentUserId = _permissionService.currentUserId;
      if (currentUserId == null) return false;

      // Get shared menu data
      final menuDoc = await _shares.read(sharedMenuId);

      if (!menuDoc.exists) {
        AppLogger.error('Shared menu not found');
        return false;
      }

      final menuData = menuDoc.data()!;

      // Verify user has access to this menu
      final sharedToUserIds = List<String>.from(
        menuData['sharedToUserIds'] ?? [],
      );
      if (!sharedToUserIds.contains(currentUserId)) {
        AppLogger.error('User does not have access to this menu');
        return false;
      }

      // Mark as imported in user's received menus
      await _shares.imported(currentUserId, sharedMenuId);

      AppLogger.success('✅ Menu imported successfully');
      return true;
    } catch (e) {
      AppLogger.error('Failed to import shared menu', e);
      return false;
    }
  }

  /// Mark shared menu as viewed
  Future<void> markMenuAsViewed(String sharedMenuId) async {
    try {
      if (!_permissionService.isAuthenticated) return;

      final currentUserId = _permissionService.currentUserId;
      if (currentUserId == null) return;

      await _shares.viewed(currentUserId, sharedMenuId);

      AppLogger.debug('Menu marked as viewed: $sharedMenuId');
    } catch (e) {
      AppLogger.error('Failed to mark menu as viewed', e);
    }
  }

  /// Get shared menu data for display/import
  Future<Map<String, dynamic>?> getSharedMenuData(String sharedMenuId) async {
    try {
      if (!_permissionService.isAuthenticated) return null;

      final currentUserId = _permissionService.currentUserId;
      if (currentUserId == null) return null;

      // Get shared menu data
      final menuDoc = await _shares.read(sharedMenuId);

      if (!menuDoc.exists || menuDoc.data()!['isActive'] != true) {
        AppLogger.error('Shared menu not found or inactive');
        return null;
      }

      final menuData = menuDoc.data()!;

      // Verify user has access to this menu
      final sharedToUserIds = List<String>.from(
        menuData['sharedToUserIds'] ?? [],
      );
      if (!sharedToUserIds.contains(currentUserId)) {
        AppLogger.error('User does not have access to this menu');
        return null;
      }

      final menu = menuShareDishes(sharedMenuId, menuData);

      return {
        'id': sharedMenuId,
        'title': menuData['title'] ?? '?',
        'description': menuData['description'],
        'menu': menu,
        'totalRecipes': menuData['totalRecipes'] ?? 0,
        'sharedByUserId': menuData['sharedByUserId'],
        'sharedByDisplayName': menuData['sharedByDisplayName'] ?? '?',
        'sharedByAvatarUrl': menuData['sharedByAvatarUrl'],
        'sharedAt': menuData['sharedAt'],
      };
    } catch (e) {
      AppLogger.error('Failed to get shared menu data', e);
      return null;
    }
  }

  /// Delete shared menu (only by owner)
  Future<bool> deleteSharedMenu(String sharedMenuId) async {
    try {
      if (!_permissionService.isAuthenticated) {
        return false;
      }

      final currentUserId = _permissionService.currentUserId;
      if (currentUserId == null) return false;

      // Get shared menu to verify ownership
      final menuDoc = await _shares.read(sharedMenuId);

      if (!menuDoc.exists) {
        AppLogger.error('Shared menu not found');
        return false;
      }

      final menuData = menuDoc.data()!;
      if (menuData['sharedByUserId'] != currentUserId) {
        AppLogger.error('Only menu owner can delete shared menu');
        return false;
      }

      // Soft delete (mark as inactive)
      await _shares.withdraw(sharedMenuId);

      AppLogger.success('✅ Shared menu deleted successfully');
      return true;
    } catch (e) {
      AppLogger.error('Failed to delete shared menu', e);
      return false;
    }
  }

  /// Get sharing statistics for analytics
  Future<Map<String, dynamic>> getSharingStats() async {
    try {
      if (!_permissionService.isAuthenticated) return {};

      final currentUserId = _permissionService.currentUserId;
      if (currentUserId == null) return {};

      // Get menus shared by user
      final own = await _shares.own(currentUserId, ordered: false);
      final received = await _shares.received(currentUserId, ordered: false);

      final totalSharedByMe = own.length;
      final totalSharedWithMe = received.length;

      // Calculate total friends shared with
      final totalFriendsSharedWith = own
          .expand(
            (doc) => List<String>.from(doc.data()['sharedToUserIds'] ?? []),
          )
          .toSet()
          .length;

      return {
        'menusSharedByMe': totalSharedByMe,
        'menusSharedWithMe': totalSharedWithMe,
        'uniqueFriendsSharedWith': totalFriendsSharedWith,
        'totalSharingActivity': totalSharedByMe + totalSharedWithMe,
      };
    } catch (e) {
      AppLogger.error('Failed to get sharing stats', e);
      return {};
    }
  }
}
