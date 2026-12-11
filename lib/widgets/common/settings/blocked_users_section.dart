import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/list/butlery_media_row.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/widgets/common/dialogs/dialog_actions_stack.dart';

/// The list of blocked people with unblock actions, as rows on the Blockerade
/// personer page.
class BlockedUsersSection extends StatefulWidget {
  const BlockedUsersSection({super.key});

  @override
  State<BlockedUsersSection> createState() => _BlockedUsersSectionState();
}

class _BlockedUsersSectionState extends State<BlockedUsersSection> {
  List<String> _blockedUserIds = [];
  Map<String, UserProfile> _userProfiles = {};
  Map<String, DateTime> _blockedAt = {};
  bool _isLoading = true;

  // BUT-1039: multi-select bulk-unblock (mirrors the BUT-1038 group pattern).
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _loadBlockedUsers();
  }

  Future<void> _loadBlockedUsers() async {
    final friendsService = ServiceLocator.get<FriendsActions>();
    final blocked = friendsService.management.getBlockedUsers();

    // Batch-fetch display names for all blocked users
    final Map<String, UserProfile> profiles = {};
    if (blocked.isNotEmpty) {
      final userService = ServiceLocator.get<ProfileDirectory>();
      final result = await userService.getUserProfiles(blocked);
      for (final profile in result.profiles) {
        profiles[profile.uid] = profile;
      }
      // An unresolved profile shows as "Okänd användare"; logged so the
      // drop is not invisible (BUT-2027).
      if (result.unavailableIds.isNotEmpty) {
        AppLogger.warning(
          'Could not resolve ${result.unavailableIds.length}/'
          '${blocked.length} blocked user profile(s)',
        );
      }
    }

    // The date is a nicety: any failure leaves the rows without one.
    var blockedAt = <String, DateTime>{};
    if (blocked.isNotEmpty) {
      try {
        blockedAt = await friendsService.management.getBlockedAtByUserId();
      } catch (e) {
        AppLogger.warning('Could not read when blocks were made: $e');
      }
    }

    if (mounted) {
      setState(() {
        _blockedUserIds = blocked;
        _blockedAt = blockedAt;
        _userProfiles = profiles;
        _isLoading = false;
      });
    }
  }

  Future<void> _unblockUser(String userId) async {
    final displayName = _nameOf(userId);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l10n.blockedUsersUnblockTitle),
        content: Text(context.l10n.blockedUsersUnblockMessage(displayName)),
        actions: stackedDialogActions([
          DialogCancelButton(onPressed: () => Navigator.pop(ctx, false)),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onSurface,
            ),
            child: Text(context.l10n.blockedUsersUnblock),
          ),
        ]),
      ),
    );

    if (confirmed != true || !mounted) return;
    final friendsService = ServiceLocator.get<FriendsActions>();
    final unblocked = await friendsService.management.unblockUser(userId);
    if (!mounted) return;
    if (!unblocked) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.socialCouldNotUnblockUser,
      );
    }
    await _loadBlockedUsers();
  }

  void _startSelection() {
    setState(() => _selectionMode = true);
  }

  /// Taking the last tick off leaves selection mode.
  void _toggleSelection(String uid) {
    setState(() {
      if (!_selectedIds.remove(uid)) _selectedIds.add(uid);
      if (_selectedIds.isEmpty) _selectionMode = false;
    });
  }

  void _cancelSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  Future<void> _unblockSelected() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l10n.blockedUsersBulkUnblockTitle),
        content: Text(context.l10n.blockedUsersBulkUnblockMessage(ids.length)),
        actions: stackedDialogActions([
          DialogCancelButton(onPressed: () => Navigator.pop(ctx, false)),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onSurface,
            ),
            child: Text(context.l10n.blockedUsersUnblock),
          ),
        ]),
      ),
    );
    if (confirmed != true || !mounted) return;

    final friendsService = ServiceLocator.get<FriendsActions>();
    final succeeded = await friendsService.management.unblockUsers(ids);
    if (!mounted) return;

    // The primitive returns a success count, not failed names, so the summary
    // is count-based: a clean count, or "N of M" when some unblocks failed.
    SnackBarUtils.showInfo(
      context,
      succeeded == ids.length
          ? context.l10n.blockedUsersBulkUnblockResult(succeeded)
          : context.l10n.blockedUsersBulkUnblockPartial(succeeded, ids.length),
    );
    _cancelSelection();
    await _loadBlockedUsers();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_isLoading) {
      return Padding(
        padding: const EdgeInsets.all(AppDimensions.space16),
        child: Center(
          child: PlateLineMessage(message: l10n.loadingBlockedUsers),
        ),
      );
    }
    if (_blockedUserIds.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: AppDimensions.space16),
        child: Text(
          l10n.blockedUsersEmpty,
          style: AppTextStyles.labelMedium,
        ),
      );
    }
    final count = _selectedIds.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space16),
          child: Text(
            l10n.blockedUsersSharesHiddenNote,
            style: AppTextStyles.labelMedium,
          ),
        ),
        ButleryListSection(rows: _blockedUserIds.map(_buildRow).toList()),
        // Selecting several is offered only when there is more than one to
        // choose between.
        if (_selectionMode)
          ButleryListSection(
            rows: [
              // The count is announced as it changes; the unblock row only
              // exists once there is something to unblock.
              Semantics(
                liveRegion: true,
                child: Text(
                  l10n.bulkSelectedCount(count),
                  style: AppTextStyles.labelMedium,
                ),
              ),
              if (count > 0)
                ButleryListRow(
                  key: const ValueKey('blocked-users-selection-count'),
                  label: l10n.blockedUsersUnblockSelectedCount(count),
                  leading: ButleryIcons.unlock,
                  onTap: _unblockSelected,
                ),
              ButleryListRow(
                key: const ValueKey('blocked-users-selection-cancel'),
                label: l10n.commonCancel,
                onTap: _cancelSelection,
              ),
            ],
          )
        else if (_blockedUserIds.length > 1)
          ButleryListSection(
            rows: [
              ButleryListRow(
                key: const ValueKey('blocked-users-select-enter'),
                label: l10n.selectionEnterBlockedUsers,
                onTap: _startSelection,
              ),
            ],
          ),
      ],
    );
  }

  String _nameOf(String userId) =>
      _userProfiles[userId]?.displayName ?? context.l10n.displayUnknownUser;

  Widget _buildRow(String userId) {
    final l10n = context.l10n;
    final displayName = _nameOf(userId);
    final blockedAt = _blockedAt[userId];
    final leading = AvatarCircle(
      imageUrl: _userProfiles[userId]?.avatarUrl,
      displayName: displayName,
    );
    final date = blockedAt == null
        ? null
        : l10n.blockedUsersBlockedOn(
            DateFormat.yMMMd(l10n.localeName).format(blockedAt),
          );
    if (!_selectionMode) {
      return ButleryMediaRow(
        key: ValueKey('blocked-user-$userId'),
        leading: leading,
        title: displayName,
        subtitle: date,
        trailing: ButleryTextButton(
          label: l10n.blockedUsersUnblock,
          dense: true,
          onPressed: () => _unblockUser(userId),
        ),
      );
    }
    final picked = _selectedIds.contains(userId);
    return ButleryMediaRow(
      key: ValueKey('blocked-user-$userId'),
      leading: leading,
      title: displayName,
      subtitle: date,
      selected: picked,
      trailing: ButleryIcon(
        picked ? ButleryIcons.checkSquare : ButleryIcons.square,
      ),
      onTap: () => _toggleSelection(userId),
    );
  }
}
