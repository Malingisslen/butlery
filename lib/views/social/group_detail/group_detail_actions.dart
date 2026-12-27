// lib/views/social/group_detail/group_detail_actions.dart

import 'package:flutter/material.dart';
import 'package:butlery/core/di/child_profile_warning_from_locator.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/widgets/social/report_content_dialog.dart';
import 'package:butlery/core/events/group_events.dart';
import 'package:butlery/core/extensions/localization_extension.dart';

/// GroupDetailActions - Group action methods
/// Handles group-related actions like adding/removing members, editing, deleting.
class GroupDetailActions {
  static bool _checkingRemoval = false;

  /// Null while an earlier tap is still being checked, so a second one stacks
  /// no dialog.
  static Future<bool?> _warnsBeforeRemoval(FriendCategory group) async {
    if (_checkingRemoval) return null;
    _checkingRemoval = true;
    return childProfileWarningFromLocator()
        .forMinorActingOn(group)
        .whenComplete(() => _checkingRemoval = false);
  }

  /// Report a member's profile / behavior within a group context.
  ///
  /// BUT-511 (Apple 1.2 / Play UGC): every member surface needs a report
  /// entry-point. Member-level reports use `contentType: 'profile'` since the
  /// target is the user themselves (not the group). The reviewer/admin
  /// workflow surfaces these alongside other profile reports.
  static Future<void> reportMember(
    BuildContext context,
    UserProfile member,
  ) async {
    await ReportContentDialog.show(
      context: context,
      contentType: ContentType.profile,
      contentId: member.uid,
      contentOwnerId: member.uid,
    );
  }

  /// BUT-997: bulk-remove multiple members from a group in one confirmation
  /// step. Loops the existing per-member service call client-side — no
  /// batched endpoint is needed because `removeFriendFromCategory` is
  /// idempotent and its Cloud Function side-effects (audit log entry,
  /// notification) are intentionally fire-per-removal.
  ///
  /// Partial failures don't abort the loop — each member's outcome is
  /// independent so one failure doesn't strand the rest. Returns what
  /// happened per member (by uid), or null when the user cancelled.
  ///
  /// P5-U33: a partial result is a third
  /// outcome, not a success and not an error, so this reports only the two
  /// whole outcomes: all removed (a success snackbar) and none removed (a
  /// failure that says the selection is kept). A partial result is shown by
  /// the list as a [PartialOutcome] next to the rows that are still selected.
  static Future<MemberRemovalOutcome?> removeMultipleMembers(
    BuildContext context,
    List<UserProfile> members,
    FriendCategory group,
  ) async {
    if (members.isEmpty) return null;

    final warnsChildProfiles = await _warnsBeforeRemoval(group);
    if (warnsChildProfiles == null || !context.mounted) return null;

    final shouldRemove = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: context.l10n.groupRemoveMember,
      message: [
        context.l10n.groupRemoveMultipleConfirm(members.length, group.name),
        // Several can be picked, so the sentence names nobody.
        if (warnsChildProfiles) context.l10n.childProfilesDeletedIfNoAdultLeft,
      ].join('\n\n'),
      confirmText: context.l10n.groupRemoveFromGroup,
      isDangerous: true,
    );
    if (shouldRemove != true) return null;

    final categoriesService = ServiceLocator.get<FriendsActions>();
    final removed = <String>[];
    final failed = <UserProfile>[];
    final reasons = <String, MemberRemovalFailure>{};
    for (final member in members) {
      try {
        final reason = await categoriesService.categories
            .removeFriendFromCategoryWithReason(member.uid, group.id);
        if (reason == null) {
          removed.add(member.uid);
        } else {
          failed.add(member);
          reasons[member.uid] = reason;
        }
      } catch (_) {
        failed.add(member);
        reasons[member.uid] = MemberRemovalFailure.notSaved;
      }
    }
    final outcome = MemberRemovalOutcome(
      removedIds: removed,
      failed: failed,
      reasons: reasons,
    );

    if (context.mounted) {
      if (outcome.isComplete) {
        SnackBarUtils.showSuccess(
          context,
          context.l10n.groupMembersRemoved(removed.length),
        );
      } else if (removed.isEmpty) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.groupMembersRemoveNone,
          preserved: context.l10n.selectionFailedKept,
        );
      }
    }

    if (removed.isNotEmpty) GroupEventBus.memberRemoved();
    return outcome;
  }

  /// Remove member from group
  static Future<bool> removeMember(
    BuildContext context,
    UserProfile member,
    FriendCategory group,
  ) async {
    final warnsChildProfiles = await _warnsBeforeRemoval(group);
    if (warnsChildProfiles == null || !context.mounted) return false;

    final shouldRemove = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: context.l10n.groupRemoveMember,
      message: [
        context.l10n.groupRemoveMemberConfirm(member.displayName, group.name),
        if (warnsChildProfiles)
          context.l10n.memberChildProfilesDeletedIfLastAdult(
            member.displayName,
          ),
      ].join('\n\n'),
      confirmText: context.l10n.groupRemoveFromGroup,
      isDangerous: true,
    );

    if (shouldRemove == true) {
      try {
        final categoriesService = ServiceLocator.get<FriendsActions>();
        final success = await categoriesService.categories
            .removeFriendFromCategory(
              member.uid,
              group.id,
            );

        if (success && context.mounted) {
          SnackBarUtils.showSuccess(
            context,
            context.l10n.groupMemberRemoved(member.displayName),
          );
          GroupEventBus.memberRemoved();
          return true;
        }
      } catch (e) {
        if (context.mounted) {
          AppLogger.error('Failed to remove group member', e);
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.groupRemoveMemberFailed,
          );
        }
      }
    }

    return false;
  }

  /// Leave group
  static Future<bool> leaveGroup(
    BuildContext context,
    FriendCategory group,
  ) async {
    final shouldLeave = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: context.l10n.groupLeaveGroup,
      message: context.l10n.groupLeaveGroupConfirm(group.name),
      confirmText: context.l10n.groupLeave,
      isDangerous: true,
    );

    if (shouldLeave == true) {
      try {
        final categoriesService = ServiceLocator.get<FriendsActions>();
        final permissionService = ServiceLocator.get<PermissionService>();
        final currentUserId = permissionService.currentUserId;

        if (currentUserId != null) {
          final success = await categoriesService.categories
              .removeFriendFromCategory(
                currentUserId,
                group.id,
              );

          if (success && context.mounted) {
            SnackBarUtils.showSuccess(context, context.l10n.groupLeftGroup);
            GroupEventBus.memberRemoved();
            // Pop back to groups tab
            Navigator.pop(context, {'navigateToGroups': true});
            return true;
          } else {}
        } else {}
      } catch (e) {
        if (context.mounted) {
          AppLogger.error('Failed to leave group', e);
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.groupLeaveFailed,
          );
        }
      }
    }

    return false;
  }
}

/// What a bulk member removal did, per member (P5-U33). Identity is the uid,
/// never the row or the name.
@immutable
class MemberRemovalOutcome {
  const MemberRemovalOutcome({
    required this.removedIds,
    required this.failed,
    this.reasons = const {},
  });

  /// The uids that are no longer in the group.
  final List<String> removedIds;

  /// The members still in the group.
  final List<UserProfile> failed;

  /// Why each member in [failed] is still in the group, keyed by uid.
  final Map<String, MemberRemovalFailure> reasons;

  /// Everyone went.
  bool get isComplete => failed.isEmpty;

  /// Some went and some did not: the third outcome.
  bool get isPartial => removedIds.isNotEmpty && failed.isNotEmpty;
}
