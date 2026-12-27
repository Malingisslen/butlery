import 'package:butlery/core/di/child_profile_warning_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:flutter/material.dart';

/// The question before the household switch unmarks a group (BUT-2764).
abstract final class HouseholdSwitchFlow {
  /// Whether [group]'s switch may move to [value]. Asks only when a group
  /// that stops being the household may take the children's diner profiles
  /// with it: [group] itself when switched off, and the person's other
  /// household groups when switched on, since only one can be the household.
  static Future<bool> mayChange(
    BuildContext context, {
    required FriendCategory group,
    required bool value,
  }) async {
    final warning = childProfileWarningFromLocator();
    var warns = false;
    for (final unmarked in value ? _otherOwnHouseholds(group) : [group]) {
      if (await warning.forMinorActingOn(unmarked)) {
        warns = true;
        break;
      }
    }
    if (!context.mounted) return false;
    if (!warns) return true;

    final l10n = context.l10n;
    final yes = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: l10n.householdUnmarkTitle,
      message:
          '${l10n.householdUnmarkMessage}\n\n'
          '${l10n.childProfilesDeletedIfNoAdultLeft}',
      confirmText: l10n.householdUnmarkConfirm,
      isDangerous: true,
    );
    return yes == true && context.mounted;
  }

  static List<FriendCategory> _otherOwnHouseholds(FriendCategory group) {
    final userId = ServiceLocator.tryGet<PermissionService>()?.currentUserId;
    final groups = ServiceLocator.tryGet<FriendsActions>();
    if (userId == null || groups == null) return const [];
    return [
      for (final c in groups.categories.categoriesList)
        if (c.isHousehold && c.id != group.id && c.ownerId == userId) c,
    ];
  }
}
