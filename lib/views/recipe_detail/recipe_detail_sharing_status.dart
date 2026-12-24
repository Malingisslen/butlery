// lib/views/recipe_detail/recipe_detail_sharing_status.dart

import 'package:flutter/material.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_fold_section.dart';
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_shared_with_section.dart';

/// Shows sharing status for a recipe the user owns.
/// Displays shared members/groups with per-item revoke buttons.
class RecipeDetailSharingStatus extends StatefulWidget {
  final Recipe recipe;
  final VoidCallback onSharingChanged;

  const RecipeDetailSharingStatus({
    super.key,
    required this.recipe,
    required this.onSharingChanged,
  });

  @override
  State<RecipeDetailSharingStatus> createState() =>
      _RecipeDetailSharingStatusState();
}

class _RecipeDetailSharingStatusState extends State<RecipeDetailSharingStatus> {
  late final String? _currentUserId;
  late final FriendsReader _friendsService;

  @override
  void initState() {
    super.initState();
    _currentUserId = ServiceLocator.get<PermissionService>().currentUserId;
    _friendsService = ServiceLocator.get<FriendsReader>();
  }

  Recipe get recipe => widget.recipe;
  VoidCallback get onSharingChanged => widget.onSharingChanged;

  @override
  Widget build(BuildContext context) {
    final currentUserId = _currentUserId;

    // Only show for owner with sharing data
    if (recipe.createdBy != currentUserId) return const SizedBox.shrink();
    // BUT-2660: with recipe invitations on, the section also holds them, so it
    // is there for a recipe that was never shared the older way.
    final invitationsOn = recipeInvitationsOn();
    if (!invitationsOn && !recipe.isCollaborative && !recipe.isShared) {
      return const SizedBox.shrink();
    }

    final memberPermissions = recipe.socialData?.memberPermissions ?? {};
    final categoryIds = recipe.socialData?.categoryIds ?? [];

    // Filter out owner from member list
    final sharedMemberIds = memberPermissions.keys
        .where((id) => id != currentUserId)
        .toList();

    if (sharedMemberIds.isEmpty && categoryIds.isEmpty) {
      return invitationsOn
          ? RecipeSharedWithSection(recipeId: recipe.id)
          : const SizedBox.shrink();
    }

    final cs = Theme.of(context).colorScheme;

    final sharees = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: ButleryTextButton(
            onPressed: () => _confirmStopAll(context),
            icon: ButleryIcons.x,
            // BUT-2660: beside invitations, "all" would read as them too.
            label: invitationsOn
                ? context.l10n.recipeSharingStopOlder
                : context.l10n.recipeSharingStopAll,
            tone: ButleryTextButtonTone.danger,
          ),
        ),
        const SizedBox(height: AppDimensions.space8),

        // Shared friends
        if (sharedMemberIds.isNotEmpty) ...[
          Text(
            context.l10n.recipeSharingFriends,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: AppDimensions.space4),
          ...sharedMemberIds.map((userId) {
            final friend = _friendsService.friends
                .where((f) => f.uid == userId)
                .firstOrNull;
            final displayName =
                friend?.displayName ??
                (invitationsOn
                    ? context.l10n.recipeInviteUnknownPerson
                    : userId);
            return _ShareeRow(
              name: displayName,
              icon: ButleryIcons.user,
              onRevoke: () => _confirmRevokeMember(
                context,
                userId,
                displayName,
                isGroup: false,
              ),
            );
          }),
        ],

        // Shared groups
        if (categoryIds.isNotEmpty) ...[
          if (sharedMemberIds.isNotEmpty)
            const SizedBox(height: AppDimensions.space8),
          Text(
            context.l10n.recipeSharingGroups,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: AppDimensions.space4),
          ...categoryIds.map((groupId) {
            final group = _friendsService.categoriesList
                .where((c) => c.id == groupId)
                .firstOrNull;
            final displayName =
                group?.name ??
                (invitationsOn
                    ? context.l10n.recipeInviteUnknownGroup
                    : groupId);
            return _ShareeRow(
              name: displayName,
              icon: ButleryIcons.users,
              onRevoke: () => _confirmRevokeMember(
                context,
                groupId,
                displayName,
                isGroup: true,
              ),
            );
          }),
        ],
      ],
    );

    if (invitationsOn) {
      return RecipeSharedWithSection(
        recipeId: recipe.id,
        others: sharees,
        othersCount: sharedMemberIds.length + categoryIds.length,
      );
    }

    return Padding(
      padding: AppDimensions.responsiveContentPadding(context),
      child: RecipeFoldSection(
        title: context.l10n.recipeSharedWithTitle,
        summary: context.l10n.recipeSharedWithSummary(
          sharedMemberIds.length + categoryIds.length,
        ),
        child: sharees,
      ),
    );
  }

  Future<void> _confirmStopAll(BuildContext context) async {
    final older = recipeInvitationsOn();
    final label = older
        ? context.l10n.recipeSharingStopOlder
        : context.l10n.recipeSharingStopAll;
    final confirmed = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: label,
      message: older
          ? context.l10n.recipeSharingStopOlderConfirm
          : context.l10n.recipeSharingStopAllConfirm,
      confirmText: label,
      isDangerous: true,
    );
    if (confirmed != true || !context.mounted) return;

    try {
      final recipeService = ServiceLocator.get<UnifiedRecipeService>();
      final success = await recipeService.unshareRecipe(recipe.id);

      if (!context.mounted) return;
      if (success) {
        SnackBarUtils.showSuccess(
          context,
          older
              ? context.l10n.recipeSharingStopOlderSuccess
              : context.l10n.recipeSharingStopAllSuccess,
        );
        onSharingChanged();
      } else {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.commonUnknownError,
        );
      }
    } catch (_) {
      if (!context.mounted) return;
      SnackBarUtils.showFailure(context, what: context.l10n.commonUnknownError);
    }
  }

  /// Revokes one sharee's access. [isGroup] picks the API that can actually
  /// find it: friends live in `socialData.memberPermissions`, groups in
  /// `socialData.categoryIds` (BUT-1785 — sending a group id to the user-keyed
  /// `removeMember` failed every time).
  ///
  /// BUT-1797: both branches now genuinely revoke. The group branch cuts every
  /// member whose only reason to be here was that group, and deliberately keeps
  /// anyone who also holds a direct share — two decisions were made about that
  /// person and only one is being undone (Malin, 2026-08-03). The copy says
  /// exactly that; see [RecipeMemberManager.removeGroup].
  Future<void> _confirmRevokeMember(
    BuildContext context,
    String memberId,
    String displayName, {
    required bool isGroup,
  }) async {
    final confirmed = await CommonDialogActions.showActionConfirmation(
      context: context,
      // The TITLE and the confirm button are what the user reads at the moment
      // of deciding; a transient snackbar afterwards does not undo a promise
      // made there. The group title used to read "Ta bort gruppen" — byte
      // identical to the button that DELETES a friend group — so it promised
      // the wrong action entirely; it now names the access, which is what is
      // actually being taken back.
      title: isGroup
          ? context.l10n.recipeSharingRemoveGroup
          : context.l10n.recipeSharingRevoke,
      // A GROUP row still gets its own copy, for a different reason than before
      // (BUT-1785 -> BUT-1797): it no longer has to avoid promising a
      // revocation, but it does have to be honest that someone you ALSO shared
      // with individually keeps their access. Revoking a group undoes the group
      // decision, not every decision you ever made about those people.
      message: isGroup
          ? context.l10n.recipeSharingRevokeGroupConfirm(displayName)
          : context.l10n.recipeSharingRevokeConfirm(displayName),
      confirmText: isGroup
          ? context.l10n.recipeSharingRemoveGroup
          : context.l10n.recipeSharingRevoke,
      isDangerous: true,
    );
    if (confirmed != true || !context.mounted) return;

    try {
      final recipeService = ServiceLocator.get<UnifiedRecipeService>();
      final success = isGroup
          ? await recipeService.social.removeGroup(
              recipeId: recipe.id,
              groupId: memberId,
            )
          : await recipeService.social.removeMember(
              recipeId: recipe.id,
              userId: memberId,
            );

      if (!context.mounted) return;
      if (success) {
        SnackBarUtils.showSuccess(
          context,
          isGroup
              ? context.l10n.recipeSharingRevokeGroupSuccess(displayName)
              : context.l10n.recipeSharingRevokeSuccess(displayName),
        );
        onSharingChanged();
      } else {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.commonUnknownError,
        );
      }
    } catch (_) {
      if (!context.mounted) return;
      SnackBarUtils.showFailure(context, what: context.l10n.commonUnknownError);
    }
  }
}

class _ShareeRow extends StatelessWidget {
  final String name;
  final IconData icon;
  final VoidCallback onRevoke;

  const _ShareeRow({
    required this.name,
    required this.icon,
    required this.onRevoke,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space4),
      child: Row(
        children: [
          ButleryIcon(
            icon,
            size: AppDimensions.iconSizeS,
            color: cs.onSurfaceVariant,
          ),
          const SizedBox(width: AppDimensions.space8),
          Expanded(
            child: Text(name, style: Theme.of(context).textTheme.bodyMedium),
          ),
          ButleryCloseButton(
            onPressed: onRevoke,
            semanticLabel: context.l10n.recipeSharingRevoke,
            color: Theme.of(context).colorScheme.error,
          ),
        ],
      ),
    );
  }
}
