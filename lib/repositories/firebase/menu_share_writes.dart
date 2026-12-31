/// The documents "Dela veckan" writes for a menu shared with friends, beside
/// [SocialMenuOperations.shareMenuWithFriends].
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_content_member.dart';
import 'package:butlery/models/shared_menu.dart';

/// The `shared_content` row in the shape [SharedMenu] reads, which is what
/// the inbox, the preview and import read, and `menuSnapshot` is the field
/// the server's credit check, takedown and erasure scrub read. The other keys
/// are those the received-menu pointers and the sharer's own share marks
/// read.
///
/// [weekEntries] keep only dishes of [menu], without a title: the recipient
/// names each dish from the share.
Map<String, dynamic> menuShareRow({
  required String sharerId,
  required String sharerName,
  required String? sharerAvatarUrl,
  required String title,
  required String? message,
  required Map<String, List<Recipe>> menu,
  required List<String> recipientIds,
  List<WeekTemplateEntry> weekEntries = const [],
  String? originalMenuId,
}) {
  final dishIds = {
    for (final dishes in menu.values)
      for (final dish in dishes) dish.id,
  };
  final shared = SharedMenu(
    id: '',
    sharedByUserId: sharerId,
    sharedByDisplayName: sharerName,
    shareMessage: message,
    menuTitle: title,
    menuSnapshot: menu,
    templateEntries: [
      for (final e in weekEntries)
        if (dishIds.contains(e.recipeId))
          WeekTemplateEntry(
            day: e.day,
            slot: e.slot,
            recipeId: e.recipeId,
            recipeTitle: '',
          ),
    ].take(WeekTemplateEntry.maxEntries).toList(),
  );
  return {
    ...shared.toFirestore(),
    'contentType': 'menu',
    'title': title,
    'description': message,
    'totalRecipes': shared.totalRecipeCount,
    'sharedByAvatarUrl': sharerAvatarUrl,
    'sharedAt': FieldValue.serverTimestamp(),
    'sharedToUserIds': recipientIds,
    'isActive': true,
    'menuType': 'personal_shared',
    'originalMenuId': ?originalMenuId,
  };
}

/// Puts the share in each recipient's inbox, which lists shares by member
/// row. It runs after the share is written because the rule letting the
/// sharer write a member row reads the share as it was before the request.
/// When it fails the share is withdrawn, so no share is left that reaches
/// nobody, and false is returned.
Future<bool> addMenuShareMembersOrWithdraw(
  FirebaseFirestore firestore,
  DocumentReference<Map<String, dynamic>> share, {
  required String sharerId,
  required List<String> recipientIds,
}) async {
  try {
    final batch = firestore.batch();
    final addedAt = clock.now().toUtc();
    for (final id in recipientIds) {
      batch.set(
        share.collection(FirestoreCollections.members).doc(id),
        SharedContentMember(
          userId: id,
          displayName: '',
          addedAt: addedAt,
          addedBy: sharerId,
        ).toFirestore(),
      );
    }
    await batch.commit();
    return true;
  } catch (e) {
    AppLogger.error('Menu share members failed; withdrawing the share', e);
    try {
      await share.delete();
    } catch (e) {
      AppLogger.error('Withdrawing the menu share failed', e);
    }
    return false;
  }
}

/// The dishes of a share: `menuSnapshot`, or `menu` on a share written before
/// the row took the [SharedMenu] shape.
Map<String, List<Recipe>> menuShareDishes(
  String id,
  Map<String, dynamic> data,
) {
  if (data['menuSnapshot'] is Map) {
    return SharedMenu.fromMap(id, data).menuSnapshot;
  }
  final legacy = data['menu'];
  if (legacy is! Map) return {};
  return {
    for (final entry in legacy.entries)
      if (entry.key is String && entry.value is List)
        entry.key as String: [
          for (final raw in entry.value as List)
            if (raw is Map<String, dynamic>)
              Recipe(
                core: RecipeCore.fromJson(
                  raw['core'] as Map<String, dynamic>? ?? raw,
                ),
                type: RecipeType.personal,
                rev: Recipe.menuDishRev,
              ),
        ],
  };
}
