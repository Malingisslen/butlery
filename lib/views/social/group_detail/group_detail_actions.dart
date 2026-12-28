// lib/views/social/group_detail/group_detail_actions.dart

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/widgets/social/report_content_dialog.dart';
import 'package:butlery/core/events/group_events.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/views/social/group_detail/group_member_card.dart';

/// GroupDetailActions - Group action methods
/// Handles group-related actions like adding/removing members, editing, deleting.
class GroupDetailActions {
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

    final shouldRemove = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: context.l10n.groupRemoveMember,
      message: context.l10n.groupRemoveMultipleConfirm(
        members.length,
        group.name,
      ),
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
        // One name stands for them all when several were refused.
        final told = failed
            .where((m) => _saysWhy.contains(reasons[m.uid]))
            .firstOrNull;
        SnackBarUtils.showFailure(
          context,
          what: told == null
              ? context.l10n.groupMembersRemoveNone
              : GroupMemberCard.removalFailureText(
                  context,
                  reasons[told.uid] ?? MemberRemovalFailure.notSaved,
                  name: told.displayName,
                ),
          preserved: context.l10n.selectionFailedKept,
        );
      }
    }

    if (removed.isNotEmpty) GroupEventBus.memberRemoved();
    return outcome;
  }

  /// The failures whose own text stands alone in a snackbar.
  static const _saysWhy = {
    MemberRemovalFailure.onlyAdult,
    MemberRemovalFailure.offline,
  };

  /// Remove member from group
  static Future<bool> removeMember(
    BuildContext context,
    UserProfile member,
    FriendCategory group,
  ) async {
    final shouldRemove = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: context.l10n.groupRemoveMember,
      message: context.l10n.groupRemoveMemberConfirm(
        member.displayName,
        group.name,
      ),
      confirmText: context.l10n.groupRemoveFromGroup,
      isDangerous: true,
    );

    if (shouldRemove == true) {
      try {
        final categoriesService = ServiceLocator.get<FriendsActions>();
        final reason = await categoriesService.categories
            .removeFriendFromCategoryWithReason(member.uid, group.id);

        if (!context.mounted) return reason == null;
        if (reason == null) {
          SnackBarUtils.showSuccess(
            context,
            context.l10n.groupMemberRemoved(member.displayName),
          );
          GroupEventBus.memberRemoved();
          return true;
        }
        SnackBarUtils.showFailure(
          context,
          what: _saysWhy.contains(reason)
              ? GroupMemberCard.removalFailureText(
                  context,
                  reason,
                  name: member.displayName,
                )
              : context.l10n.groupRemoveMemberFailed,
        );
      } catch (e) {
        AppLogger.error('Failed to remove group member', e);
        if (context.mounted) {
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.groupRemoveMemberFailed,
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
