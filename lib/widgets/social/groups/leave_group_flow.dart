// lib/widgets/social/groups/leave_group_flow.dart

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/social/group_hand_over_outcome.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/viewmodels/social_group_detail_viewmodel.dart';
import 'package:butlery/widgets/social/groups/empty_group_delete_dialog.dart';
import 'package:butlery/widgets/social/groups/ownership_transfer_dialog.dart';

/// The questions a person answers to leave a group, asked from the group's
/// own page and from "Lämna hushållet" in Mitt hushåll, where the household
/// is left by leaving its group.
abstract final class LeaveGroupFlow {
  /// Asks and leaves. [onLeft] gets the words that say it is done and takes
  /// the person on from there; a refusal is shown here. [asHousehold] words
  /// the question for the household instead of the group.
  static Future<void> run(
    BuildContext context, {
    required SocialGroupDetailViewModel viewModel,
    required FriendCategory group,
    required Future<void> Function() onDeleteEmptyGroup,
    required void Function(String message) onLeft,
    bool asHousehold = false,
  }) async {
    if (!context.mounted || viewModel.isResolvingLeave) return;

    // A refusal is re-read once inside the call before it comes back as one.
    final decision = await viewModel.resolveLeaveGroupRequirements();
    if (!context.mounted) return;

    // A subset cannot be told apart from a whole group, so neither owner
    // branch may run on one (BUT-2027).
    if (decision.rosterIncomplete) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.groupRosterIncomplete,
      );
      return;
    }

    if (decision.groupIsEmpty) {
      final delete = await EmptyGroupDeleteDialog.show(
        context: context,
        group: group,
      );
      if (delete == true) await onDeleteEmptyGroup();
      return;
    }

    // An owner leaves by handing the group to a member, which the server does
    // in one step together with the leave.
    if (decision.requiresOwnershipTransfer) {
      final newOwner = await OwnershipTransferDialog.show(
        context: context,
        group: group,
        availableMembers: decision.availableNewOwners,
      );
      if (newOwner == null || !context.mounted) return;
      if (!await _confirm(context, viewModel, group, asHousehold)) return;

      final outcome = await viewModel.handOverGroup(newOwner);
      if (!context.mounted) return;
      final l10n = context.l10n;
      switch (outcome) {
        case GroupHandOverOutcome.done:
          onLeft(
            asHousehold
                ? l10n.householdYouLeft
                : l10n.groupOwnershipTransferredAndLeft,
          );
        case GroupHandOverOutcome.newOwnerNotInHousehold:
          SnackBarUtils.showFailure(
            context,
            what: l10n.groupHandOverNotInHousehold(newOwner.displayName),
          );
        case GroupHandOverOutcome.unavailable:
          SnackBarUtils.showFailure(
            context,
            what: l10n.groupHandOverUnavailable,
          );
        case GroupHandOverOutcome.failed:
          SnackBarUtils.showFailure(
            context,
            what: l10n.groupCouldNotTransferOwnership,
          );
      }
      return;
    }

    if (!await _confirm(context, viewModel, group, asHousehold)) return;

    var success = false;
    try {
      success = await viewModel.leaveGroup();
    } catch (e) {
      AppLogger.error('Leaving the group failed', e);
    }
    if (!context.mounted) return;
    final l10n = context.l10n;
    if (!success) {
      SnackBarUtils.showFailure(
        context,
        what: asHousehold ? l10n.householdLeaveFailed : l10n.groupLeaveFailed,
      );
      return;
    }
    onLeft(asHousehold ? l10n.householdYouLeft : l10n.groupYouLeftGroup);
  }

  /// True when the person said yes and [context] still stands.
  static Future<bool> _confirm(
    BuildContext context,
    SocialGroupDetailViewModel viewModel,
    FriendCategory group,
    bool asHousehold,
  ) async {
    final extra = _weekCopyNote(context, viewModel);
    final yes = asHousehold
        ? await CommonDialogActions.showLeaveHouseholdConfirmation(
            context: context,
            groupName: group.name,
            extra: extra,
          )
        : await CommonDialogActions.showLeaveGroupConfirmation(
            context: context,
            groupName: group.name,
            extra: extra,
          );
    return yes == true && context.mounted;
  }

  /// Leaving a household group hands the household week over as the leaver's
  /// own weeks (`onHouseholdWritten`), so the confirmation says what stays.
  static String? _weekCopyNote(
    BuildContext context,
    SocialGroupDetailViewModel viewModel,
  ) {
    final flags = ServiceLocator.tryGet<FeatureFlagService>();
    if (!viewModel.isHousehold ||
        flags == null ||
        !flags.isEnabled(FeatureFlags.enableHouseholdWeek)) {
      return null;
    }
    return context.l10n.householdLeaveWeekCopyNote;
  }
}
