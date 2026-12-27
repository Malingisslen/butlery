import 'package:butlery/core/dialogs/dialog_factory.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:flutter/material.dart';

/// What an owner who is under 18 is asked and told about their household
/// group, matching what `firestore.rules` lets them do (BUT-2764).
abstract final class HouseholdSwitchFlow {
  /// Whether [group]'s switch may move to [value]. An owner known not to be an
  /// adult cannot end a household others are in, neither by switching it off
  /// nor by marking another group, and is asked before marking one with others
  /// in it.
  static Future<bool> mayChange(
    BuildContext context, {
    required FriendCategory group,
    required bool value,
  }) async {
    if (!ownerIsKnownMinor()) return true;

    final ends = value ? _otherOwnHouseholds(group) : [group];
    if (ends.any(_hasOthers)) {
      await showCannotEnd(context);
      return false;
    }
    if (!value || !_hasOthers(group)) return true;

    final l10n = context.l10n;
    final yes = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: l10n.householdMarkTitle,
      message: l10n.householdMarkMessage,
      confirmText: l10n.householdMarkConfirm,
    );
    return yes == true && context.mounted;
  }

  /// False while the profile is not loaded.
  static bool ownerIsKnownMinor() =>
      ServiceLocator.get<OwnProfileReader>()
          .currentUserProfile
          ?.isAccountAdult ==
      false;

  /// Whether ending [group] as a household is refused to an under-18 owner.
  static bool keepsHousehold(FriendCategory group) =>
      group.isHousehold && _hasOthers(group) && ownerIsKnownMinor();

  static Future<void> showCannotEnd(BuildContext context) =>
      DialogFactory.showError(
        context,
        title: context.l10n.householdCannotEndTitle,
        message: context.l10n.householdCannotEndMessage,
      );

  static bool _hasOthers(FriendCategory group) =>
      group.friendUserIds.any((id) => id != group.ownerId);

  static List<FriendCategory> _otherOwnHouseholds(FriendCategory group) {
    final userId = ServiceLocator.tryGet<PermissionService>()?.currentUserId;
    final groups = ServiceLocator.get<FriendsActions>();
    if (userId == null) return const [];
    return [
      for (final c in groups.categories.categoriesList)
        if (c.isHousehold && c.id != group.id && c.ownerId == userId) c,
    ];
  }
}
