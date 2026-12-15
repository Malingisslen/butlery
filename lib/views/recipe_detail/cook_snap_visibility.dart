import 'package:flutter/widgets.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/views/recipe_detail/comment_visibility.dart';
import 'package:butlery/views/recipe_detail/cook_snap_visibility_dialog.dart';

/// BUT-901: a cook snap inherits the visibility of its parent recipe — there is
/// no per-snap visibility field, so whoever can see the recipe can see the snap.
/// This classifies that audience so the capture flow can warn the user *before*
/// uploading (the worst case being a public recipe silently making a kitchen
/// photo public).
enum CookSnapVisibilityScope {
  /// Parent recipe is public → the snap is visible to everyone.
  public,

  /// Parent recipe is collaborative → visible to its owner + members.
  shared,

  /// Personal recipe → the snap is author-only; no warning needed.
  private,
}

/// BUT-901: resolves who will see a cook snap posted on [recipe], from
/// [currentUserId]'s perspective. [friendNames] maps uid → display name for any
/// names the caller could resolve (typically the current user's friends list).
///
/// [resolvedNames]/[total] are populated only for [CookSnapVisibilityScope.shared];
/// [total] is the TRUE audience size (including members whose name didn't
/// resolve) so the disclosure can never under-state who sees the snap — the same
/// privacy invariant BUT-914 uses for comment visibility, whose audience set this
/// reuses.
///
/// A collaborative recipe whose only member is the current user resolves to
/// [private] (no one else sees the snap → no warning).
({CookSnapVisibilityScope scope, List<String> resolvedNames, int total})
cookSnapAudience(
  Recipe recipe,
  String currentUserId,
  Map<String, String> friendNames,
) {
  if (recipe.isPublic) {
    return (
      scope: CookSnapVisibilityScope.public,
      resolvedNames: const <String>[],
      total: 0,
    );
  }
  if (!recipe.isCollaborative) {
    return (
      scope: CookSnapVisibilityScope.private,
      resolvedNames: const <String>[],
      total: 0,
    );
  }

  final ids = commentVisibilityAudience(recipe, currentUserId);
  if (ids.isEmpty) {
    // Collaborative on paper, but no other members → effectively self-only.
    return (
      scope: CookSnapVisibilityScope.private,
      resolvedNames: const <String>[],
      total: 0,
    );
  }

  final resolved = resolveCommentAudienceNames(
    ids,
    friendNames,
    ownerId: recipe.socialData?.ownerId,
    ownerName: recipe.socialData?.ownerDisplayName,
  );
  return (
    scope: CookSnapVisibilityScope.shared,
    resolvedNames: resolved.resolved,
    total: resolved.total,
  );
}

typedef CookSnapAudience = ({
  CookSnapVisibilityScope scope,
  List<String> resolvedNames,
  int total,
});

/// The audience of a cook snap on [recipe] for the signed-in user, with names
/// resolved from the friends list.
CookSnapAudience cookSnapAudienceFor(Recipe recipe) {
  final names = <String, String>{};
  try {
    for (final f in ServiceLocator.get<FriendsReader>().friendsList) {
      names[f.uid] = f.displayName;
    }
  } catch (_) {
    // Friends unavailable: the disclosure falls back to a count.
  }
  return cookSnapAudience(
    recipe,
    ServiceLocator.get<PermissionService>().currentUserId.orEmpty(),
    names,
  );
}

/// The sentence that tells who sees a snap. Null for a private audience.
String? cookSnapAudienceMessage(BuildContext context, CookSnapAudience a) {
  switch (a.scope) {
    case CookSnapVisibilityScope.private:
      return null;
    case CookSnapVisibilityScope.public:
      return context.l10n.cookSnapVisibilityPublic;
    case CookSnapVisibilityScope.shared:
      // Never under-state: the true total counts members whose name did not
      // resolve.
      final formatted = formatCommentAudience(
        a.resolvedNames,
        a.total,
        countLabel: context.l10n.recipeCommentVisiblePeople,
      );
      return context.l10n.cookSnapVisibleTo(formatted.orEmpty());
  }
}

/// Asks who may see a snap on [recipe] before it is uploaded. A private
/// audience skips the dialog (an override means nothing when only the author
/// sees it). Returns the choice with its audience, or null when cancelled.
Future<({CookSnapVisibility visibility, CookSnapAudience audience})?>
askCookSnapVisibility(BuildContext context, Recipe recipe) async {
  final audience = cookSnapAudienceFor(recipe);
  final message = cookSnapAudienceMessage(context, audience);
  if (message == null) {
    return (visibility: CookSnapVisibility.sameAsRecipe, audience: audience);
  }
  final choice = await showCookSnapVisibilityDialog(context, message: message);
  if (choice == null) return null;
  return (visibility: choice, audience: audience);
}
