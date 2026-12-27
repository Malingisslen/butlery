// lib/widgets/social/groups/group_dialogs.dart

import 'package:flutter/material.dart';
import 'package:butlery/core/di/child_profile_warning_from_locator.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/invitations/invitation_target.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/social/groups/create_group_dialog.dart';
import 'package:butlery/widgets/social/groups/edit_group_dialog.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/social/groups/remove_member_dialog.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';

/// Group dialog show methods
/// This module provides methods for showing various group-related dialogs
/// including create, edit, delete, and member management dialogs.
class GroupDialogs {
  /// Show create group dialog
  static Future<FriendCategory?> showCreateGroupDialog(
    BuildContext context, {
    List<UserProfile>? preSelectedMembers,
  }) async {
    return await showButleryDialog<FriendCategory?>(
      context: context,
      barrierDismissible: false,
      builder: (context) => CreateGroupDialog(
        preSelectedMembers: preSelectedMembers,
      ),
    );
  }

  /// Show edit group dialog
  static Future<FriendCategory?> showEditGroupDialog(
    BuildContext context, {
    required FriendCategory group,
  }) async {
    return await showButleryDialog<FriendCategory?>(
      context: context,
      barrierDismissible: false,
      builder: (context) => EditGroupDialog(group: group),
    );
  }

  static bool _checkingDelete = false;

  /// Deletes the group from inside the shared destructive dialog, so a
  /// failure stays in the dialog with Försök igen.
  static Future<bool> showDeleteGroupDialog(
    BuildContext context, {
    required FriendCategory group,
  }) async {
    final l10n = context.l10n;
    // A second tap during the read would stack a second dialog.
    if (_checkingDelete) return false;
    _checkingDelete = true;
    final warnsChildProfiles = await childProfileWarningFromLocator()
        .forMinorActingOn(group)
        .whenComplete(() => _checkingDelete = false);
    if (!context.mounted) return false;
    final result = await DestructiveConfirmationDialog.show(
      context,
      title: l10n.groupDeleteConfirmTitle,
      itemName: group.name,
      warning: [
        l10n.groupDeleteWarning,
        if (warnsChildProfiles) l10n.childProfilesDeletedIfNoAdultLeft,
      ].join('\n\n'),
      irreversible: true,
      primaryActionText: l10n.groupDeleteTheGroup,
      onConfirm: () async {
        final friendsService = ServiceLocator.get<FriendsActions>();
        final success = await friendsService.categories.deleteCategory(
          group.id,
        );
        if (!success) throw Exception('Failed to delete group');
      },
    );
    return result ?? false;
  }

  /// Show remove member dialog
  static Future<bool> showRemoveMemberDialog(
    BuildContext context, {
    required FriendCategory group,
    required UserProfile member,
  }) async {
    final result = await showButleryDialog<bool>(
      context: context,
      builder: (context) => RemoveMemberDialog(
        group: group,
        member: member,
      ),
    );

    return result ?? false;
  }

  /// Show target selection dialog
  static Future<List<InvitationTarget>?> showTargetSelectionDialog(
    BuildContext context, {
    required List<InvitationTarget> availableTargets,
    List<InvitationTarget> initialSelection = const [],
    String? title,
    bool allowMultiple = true,
  }) {
    return _showTargetSelectionDialog(
      context,
      availableTargets: availableTargets,
      initialSelection: initialSelection,
      title: title ?? context.l10n.groupSelectShareTarget,
      allowMultiple: allowMultiple,
    );
  }
}

/// Target selection dialog with selectable list of [InvitationTarget]s.
Future<List<InvitationTarget>?> _showTargetSelectionDialog(
  BuildContext context, {
  required List<InvitationTarget> availableTargets,
  List<InvitationTarget> initialSelection = const [],
  required String title,
  bool allowMultiple = true,
}) async {
  final selected = Set<String>.from(
    initialSelection.map((t) => t.targetId),
  );

  return showButleryDialog<List<InvitationTarget>>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (context, setDialogState) => ButleryDialog(
        title: title,
        scrollable: false,
        content: SizedBox(
          width: double.maxFinite,
          height: MediaQuery.of(context).size.height * 0.5,
          child: availableTargets.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppDimensions.space16),
                    child: Text(
                      context.l10n.socialNoFriendsYet,
                      style: AppTextStyles.bodyMedium,
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: availableTargets.length,
                  itemBuilder: (context, index) {
                    final target = availableTargets[index];
                    final isSelected = selected.contains(target.targetId);
                    return ButleryCheckboxTile(
                      value: isSelected,
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked) {
                            if (!allowMultiple) selected.clear();
                            selected.add(target.targetId);
                          } else {
                            selected.remove(target.targetId);
                          }
                        });
                      },
                      title: Text(
                        target.displayName,
                        style: AppTextStyles.titleSmall,
                      ),
                      secondary: target.type == InvitationTargetType.group
                          ? const ButleryIcon(ButleryIcons.users)
                          : const ButleryIcon(ButleryIcons.user),
                    );
                  },
                ),
        ),
        actions: [
          const DialogCancelButton(),
          ButleryDialogPrimary(
            label: context.l10n.commonDone,
            onPressed: () {
              final result = availableTargets
                  .where((t) => selected.contains(t.targetId))
                  .toList();
              Navigator.pop(context, result);
            },
          ),
        ],
      ),
    ),
  );
}
