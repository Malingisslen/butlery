/// BUT-2682: who a recipe is shared with, changed on the server's own list.
///
/// The screens build the new list from the copy in memory, which may be from
/// before a block or an erasure took someone off. Only what the user changed
/// is applied, in a transaction on what the server holds, so nobody comes
/// back. It needs a connection: a change waiting in a queue could give access
/// to someone blocked meanwhile.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';

class RecipeMemberOperations {
  RecipeMemberOperations({
    required this.firestore,
    required this.checkOwner,
    required this.checkCap,
  });

  final FirebaseFirestore firestore;

  /// Throws unless the signed-in user owns [existing], the server's copy.
  final Future<void> Function(Recipe existing) checkOwner;

  /// Throws when the recipe would be shared with too many (BUT-955).
  final void Function(String recipeId, RecipeSocialData? socialData) checkCap;

  /// Applies what differs between [from] and [to] to the recipe at [ref], and
  /// returns the recipe as the server then has it. A null [from] is a recipe
  /// not shared before. The content is not written, so the revision stands.
  Future<Recipe> change(
    DocumentReference<Map<String, dynamic>> ref, {
    required RecipeSocialData? from,
    required RecipeSocialData to,
  }) => runTransactionWithNativeErrors<Recipe>(firestore, (tx) async {
    final snap = await tx.get(ref);
    final data = snap.data();
    if (!snap.exists || data == null) {
      throw ResourceNotFoundException(
        'Recipe not found',
        resourceType: 'recipe',
        resourceId: ref.id,
      );
    }
    final server = Recipe.fromMap(snap.id, data);
    await checkOwner(server);
    if (!server.isCollaborative && from != null) {
      throw StateError('Recipe ${ref.id} is no longer shared');
    }

    final next = server.isCollaborative
        ? applyTo(
            server.socialData ?? const RecipeSocialData(),
            from: from ?? const RecipeSocialData(),
            to: to,
          )
        : to;
    checkCap(ref.id, next);
    tx.update(ref, {
      'type': RecipeType.collaborative.index,
      'socialData': next.toJson(),
    });
    return Recipe(
      core: server.core,
      type: RecipeType.collaborative,
      socialData: next,
      realtimeData: server.realtimeData,
      rev: server.rev,
    );
  });

  /// [server] with the members, their grants and the groups that differ
  /// between [from] and [to]. Someone in both who is gone from [server] was
  /// taken off by someone else and stays off.
  static RecipeSocialData applyTo(
    RecipeSocialData server, {
    required RecipeSocialData from,
    required RecipeSocialData to,
  }) {
    final before = from.memberPermissions ?? const {};
    final after = to.memberPermissions ?? const {};
    final permissions = {
      ...?server.memberPermissions,
    }..removeWhere((id, _) => before.containsKey(id) && !after.containsKey(id));
    for (final MapEntry(key: id, value: permission) in after.entries) {
      if (before[id] == permission) continue;
      final current = permissions[id];
      if (before.containsKey(id)) {
        if (current != null) permissions[id] = permission;
      } else if (current == null || !current.canEdit || permission.canEdit) {
        // Added here and meanwhile elsewhere: the wider permission stands.
        permissions[id] = permission;
      }
    }

    final grants = {
      ...?server.grants,
    }..removeWhere((id, _) => before.containsKey(id) && !after.containsKey(id));
    // A group taken off goes for everyone the server has through it, also those
    // [from] is too old to know of.
    final groupsOff = {
      ...?from.categoryIds,
    }.difference({...?to.categoryIds}).map(RecipeSocialData.groupGrant).toSet();
    for (final id in {
      ...?server.grants?.keys,
      ...?from.grants?.keys,
      ...?to.grants?.keys,
    }) {
      if (!permissions.containsKey(id)) continue;
      final held = server.grants?[id];
      final tokens = _merged(
        held,
        from: from.grants?[id],
        to: to.grants?[id],
      ).where((token) => !groupsOff.contains(token)).toList();
      if (tokens.isNotEmpty) {
        grants[id] = tokens;
      } else if (held != null && held.isNotEmpty && id != server.ownerId) {
        // The last reason the server had for them is the one taken away.
        grants.remove(id);
        permissions.remove(id);
      }
    }
    final groups = _merged(
      server.categoryIds,
      from: from.categoryIds,
      to: to.categoryIds,
    );
    return server.copyWith(
      memberPermissions: permissions.isEmpty && server.memberPermissions == null
          ? null
          : permissions,
      grants: grants.isEmpty && server.grants == null ? null : grants,
      categoryIds: groups.isEmpty && server.categoryIds == null ? null : groups,
    );
  }

  /// [server] with what [to] added to [from] added and what it took off gone.
  static List<String> _merged(
    List<String>? server, {
    required List<String>? from,
    required List<String>? to,
  }) {
    final before = {...?from};
    final after = {...?to};
    return {
      ...?server,
      ...after.difference(before),
    }.difference(before.difference(after)).toList();
  }
}
