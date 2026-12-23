// lib/widgets/shopping/shopping_sharing_sheet.dart
//
// "Delning · N medlemmar": one sheet in place of the two sharing dialogs. A row
// per member, a second sheet for one member's permission, "Bjud in vänner" and
// "Lämna listan".

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/operations/list_invitation_operations.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/shopping/shopping_invite_sheet.dart';
import 'package:butlery/widgets/shopping/shopping_leave_list_action.dart';
import 'package:butlery/widgets/shopping/shopping_member_permission_sheet.dart';

Future<void> showShoppingSharingSheet(
  BuildContext context, {
  required UnifiedShoppingList list,
  required Map<String, String> userDisplayNames,
  List<UserProfile>? availableFriends,
  ListInvitationOperations? invitations,
}) {
  return showButlerySheet<void>(
    context: context,
    maxHeightFraction: 0.9,
    builder: (context) => ShoppingSharingSheet(
      list: list,
      userDisplayNames: userDisplayNames,
      availableFriends: availableFriends,
      invitations: invitations,
    ),
  );
}

class ShoppingSharingSheet extends StatefulWidget {
  const ShoppingSharingSheet({
    super.key,
    required this.list,
    required this.userDisplayNames,
    this.availableFriends,
    this.invitations,
  });

  final UnifiedShoppingList list;
  final Map<String, String> userDisplayNames;

  /// Loaded from the friends service when "Bjud in vänner" is pressed unless
  /// given; injectable for tests.
  final List<UserProfile>? availableFriends;
  final ListInvitationOperations? invitations;

  @override
  State<ShoppingSharingSheet> createState() => _ShoppingSharingSheetState();
}

class _ShoppingSharingSheetState extends State<ShoppingSharingSheet> {
  late Map<String, SharedListPermission> _permissions;
  late final String? _currentUserId;
  bool _busy = false;
  String? _error;

  /// BUT-1777: the list copy the rows on screen were computed from, captured
  /// when the sheet opened. A permission change is judged against this, not
  /// against the live stream copy, so a change reasoned about while another
  /// device moved the membership is refused instead of replayed. It is NOT
  /// [_permissions]: that holds a synthetic owner entry for display, which
  /// would read as drift against a server that never had it. It advances with
  /// every membership change this sheet makes itself.
  late UnifiedShoppingList _declaredBase;

  @override
  void initState() {
    super.initState();
    _currentUserId = ServiceLocator.get<PermissionService>().currentUser?.uid;
    _declaredBase = widget.list;
    _permissions = Map.of(widget.list.memberPermissions);
    _permissions.putIfAbsent(
      widget.list.ownerId,
      () => SharedListPermission.admin,
    );
  }

  bool get _isOwner => widget.list.ownerId == _currentUserId;

  bool get _canManage =>
      widget.list.isCollaborative &&
      _currentUserId != null &&
      (_isOwner || _permissions[_currentUserId] == SharedListPermission.admin);

  // BUT-1718: "not the owner", not `_canManage`: that governs managing OTHER
  // members, which the rules refuse to every non-owner, so hanging leave on it
  // would hide it from the view-only member most likely to want out.
  bool get _canLeave =>
      widget.list.isCollaborative &&
      _currentUserId != null &&
      !_isOwner &&
      widget.list.memberPermissions.containsKey(_currentUserId);

  String _nameOf(String userId) => storedNameOr(
    widget.userDisplayNames[userId],
    context.l10n.shoppingUnknownUser,
  );

  String _labelOf(SharedListPermission p, bool isOwner) {
    final l10n = context.l10n;
    if (isOwner) return l10n.shoppingPermissionOwner;
    return switch (p) {
      SharedListPermission.view => l10n.shoppingPermissionView,
      SharedListPermission.edit => l10n.shoppingPermissionEdit,
      SharedListPermission.admin => l10n.shoppingPermissionAdmin,
    };
  }

  void _rebaseMembers(Map<String, SharedListPermission> members) {
    _declaredBase = _declaredBase.copyWith(memberPermissions: members);
  }

  Future<void> _openMember(String userId) async {
    if (_busy) return;
    final name = _nameOf(userId);
    final choice = await showShoppingMemberPermissionSheet(
      context,
      memberName: name,
      current: _permissions[userId] ?? SharedListPermission.view,
    );
    if (choice == null || !mounted) return;
    if (choice.remove) {
      await _removeMember(userId, name);
    } else if (choice.permission != _permissions[userId]) {
      await _updatePermission(userId, choice.permission!);
    }
  }

  Future<void> _updatePermission(
    String userId,
    SharedListPermission permission,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = ServiceLocator.get<UnifiedShoppingService>();
      final success = await service.collaborative.updateMemberPermission(
        listId: widget.list.id,
        userId: userId,
        permission: permission,
        viewedBase: _declaredBase,
      );
      if (success) {
        _rebaseMembers({
          ..._declaredBase.memberPermissions,
          userId: permission,
        });
        if (!mounted) return;
        setState(() => _permissions[userId] = permission);
        SnackBarUtils.showSuccess(
          context,
          context.l10n.shoppingPermissionUpdated(_nameOf(userId)),
        );
      } else {
        // Consumed before the mounted check: the read is what clears the
        // reason, so bailing out first strands it for the next reader.
        final reason = service.consumeMutationError();
        if (!mounted) return;
        // BUT-1726: the service knows WHY; the generic line is the fallback.
        setState(
          () =>
              _error = reason ?? context.l10n.shoppingCouldNotUpdatePermission,
        );
      }
    } catch (e) {
      AppLogger.error('Shopping member permission update failed', e);
      if (mounted) {
        setState(
          () => _error = context.l10n.shoppingCouldNotUpdatePermission,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeMember(String userId, String userName) async {
    final confirmed = await showButleryDialog<bool>(
      context: context,
      builder: (context) => ButleryDialog.confirm(
        title: context.l10n.shoppingRemoveMember,
        message: context.l10n.shoppingRemoveMemberConfirm(userName),
        primaryLabel: context.l10n.commonRemove,
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = ServiceLocator.get<UnifiedShoppingService>();
      final success = await service.collaborative.removeMember(
        listId: widget.list.id,
        userId: userId,
      );
      if (success) {
        _rebaseMembers(Map.of(_declaredBase.memberPermissions)..remove(userId));
        if (!mounted) return;
        setState(() => _permissions.remove(userId));
        SnackBarUtils.showSuccess(
          context,
          context.l10n.shoppingMemberRemoved(userName),
        );
      } else {
        final reason = service.consumeMutationError();
        if (!mounted) return;
        setState(
          () => _error = reason ?? context.l10n.shoppingCouldNotRemoveMember,
        );
      }
    } catch (e) {
      AppLogger.error('Shopping member removal failed', e);
      if (mounted) {
        setState(() => _error = context.l10n.shoppingCouldNotRemoveMember);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _invite() async {
    if (_busy) return;
    var friends = widget.availableFriends;
    if (friends == null) {
      try {
        final service = ServiceLocator.get<UnifiedFriendsService>();
        await service.initialize();
        friends = service.friends;
      } catch (e) {
        if (!mounted) return;
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.shoppingCouldNotLoadFriends(
            SnackBarUtils.userFriendlyMessage(context, e),
          ),
        );
        return;
      }
    }
    if (!mounted) return;
    await showShoppingInviteSheet(
      context,
      list: widget.list,
      userDisplayNames: widget.userDisplayNames,
      availableFriends: friends,
      memberIds: _permissions.keys.toSet(),
      invitations: widget.invitations,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    // The owner first, then the rest in the order the list holds them.
    final ids = [
      widget.list.ownerId,
      ..._permissions.keys.where((id) => id != widget.list.ownerId),
    ];

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppDimensions.space16),
            child: Text(
              l10n.shoppingSharingSheetTitle(ids.length),
              style: AppTextStyles.titleLarge,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.space16,
                0,
                AppDimensions.space16,
                AppDimensions.space8,
              ),
              child: InlineError(what: _error!),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                ButlerySheetCard(
                  rows: [for (final id in ids) _memberRow(id, cs)],
                ),
              ],
            ),
          ),
          ButlerySheetCard(
            rows: [
              if (_canManage)
                ButleryItemRow(
                  key: const ValueKey('sharing-invite'),
                  title: l10n.listInviteHeading,
                  leadingIcon: ButleryIcons.userPlus,
                  showChevron: true,
                  enabled: !_busy,
                  onTap: _invite,
                ),
              if (_canLeave)
                ButleryItemRow(
                  key: const ValueKey('sharing-leave'),
                  title: l10n.shoppingLeaveList,
                  leadingIcon: ButleryIcons.logOut,
                  danger: true,
                  enabled: !_busy,
                  onTap: () => ShoppingLeaveListAction.confirmAndLeave(
                    context,
                    widget.list,
                    // Closes this sheet once the question is answered yes, before
                    // the write lands: the read rule denies the list the instant
                    // it does, and popping earlier would take the confirm dialog's
                    // own context with it.
                    onConfirmed: () => Navigator.pop(context),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _memberRow(String userId, ColorScheme cs) {
    final isOwner = userId == widget.list.ownerId;
    final isSelf = userId == _currentUserId;
    final name = _nameOf(userId);
    final permission = _permissions[userId] ?? SharedListPermission.view;
    // Someone who manages the list opens a member; the owner's row and your
    // own are not editable here (leaving is its own action).
    final tappable = _canManage && !isOwner && !isSelf;
    return ButleryItemRow(
      key: ValueKey('sharing-member-$userId'),
      leading: AvatarCircle(
        displayName: knownStoredName(widget.userDisplayNames[userId]).orEmpty(),
      ),
      title: name,
      subtitle: _labelOf(permission, isOwner),
      trailing: isSelf
          ? Text(
              context.l10n.commonYou,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          : null,
      showChevron: tappable,
      enabled: !_busy,
      onTap: tappable ? () => _openMember(userId) : null,
    );
  }
}
