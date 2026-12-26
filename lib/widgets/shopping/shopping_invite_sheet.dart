// lib/widgets/shopping/shopping_invite_sheet.dart
//
// "Bjud in vänner": the third step of the sharing sheet. BUT-2089: nobody is
// seated by someone else, so this sends invitations and the person joins when
// they accept.

import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/services/search/typo_search.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/operations/list_invitation_operations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/shopping/pending_invitees_section.dart';

Future<void> showShoppingInviteSheet(
  BuildContext context, {
  required UnifiedShoppingList list,
  required Map<String, String> userDisplayNames,
  required List<UserProfile> availableFriends,
  required Set<String> memberIds,
  ListInvitationOperations? invitations,
}) {
  return showButlerySheet<void>(
    context: context,
    maxHeightFraction: 0.9,
    builder: (context) => ShoppingInviteSheet(
      list: list,
      userDisplayNames: userDisplayNames,
      availableFriends: availableFriends,
      memberIds: memberIds,
      invitations: invitations,
    ),
  );
}

class ShoppingInviteSheet extends StatefulWidget {
  const ShoppingInviteSheet({
    super.key,
    required this.list,
    required this.userDisplayNames,
    required this.availableFriends,
    required this.memberIds,
    this.invitations,
  });

  final UnifiedShoppingList list;
  final Map<String, String> userDisplayNames;
  final List<UserProfile> availableFriends;
  final Set<String> memberIds;

  /// Defaults to the friends service's; injectable for tests.
  final ListInvitationOperations? invitations;

  @override
  State<ShoppingInviteSheet> createState() => _ShoppingInviteSheetState();
}

class _ShoppingInviteSheetState extends State<ShoppingInviteSheet> {
  final _searchController = TextEditingController();
  final Set<String> _selected = {};
  Set<String> _pendingInvitees = const {};
  SharedListPermission _level = SharedListPermission.edit;
  bool _busy = false;
  String? _error;
  late final ListInvitationOperations _invitations;

  @override
  void initState() {
    super.initState();
    _invitations =
        widget.invitations ??
        ServiceLocator.get<FriendsActions>().invitations.listInvitations;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<UserProfile> get _filtered {
    final query = _searchController.text.toLowerCase();
    return TypoSearch.filter(
      widget.availableFriends.where((f) => !widget.memberIds.contains(f.uid)),
      query,
      exact: (f) => f.displayName.toLowerCase().contains(query),
      texts: (f) => [f.displayName],
    );
  }

  String _nameOf(String userId) => storedNameOr(
    knownStoredName(widget.userDisplayNames[userId]) ??
        widget.availableFriends
            .where((f) => f.uid == userId)
            .map((f) => f.displayName)
            .firstOrNull,
    context.l10n.shoppingUnknownUser,
  );

  Future<void> _invite() async {
    if (_selected.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final summary = await _invitations.invite(
        listId: widget.list.id,
        userIds: _selected.toList(),
        permission: _level.name,
      );
      if (!mounted) return;
      final l10n = context.l10n;
      if (summary.callFailed) {
        setState(() {
          _error = summary.outcome == ListInvitationOutcome.offline
              ? l10n.errorNetwork
              : l10n.listInviteFailed;
        });
        return;
      }
      setState(() {
        _selected.clear();
        // One line for not a friend and for a block, so a block never shows.
        if (summary.notInvited.isNotEmpty) {
          _error = l10n.listInviteNotInvited(
            summary.notInvited.map(_nameOf).join(', '),
          );
        }
      });
      if (summary.invited.isNotEmpty) {
        SnackBarUtils.showSuccess(
          context,
          summary.invited.length == 1
              ? l10n.listInviteSentOne(_nameOf(summary.invited.single))
              : l10n.listInviteSentMany(summary.invited.length),
        );
      }
    } catch (e) {
      AppLogger.error('Inviting to shopping list failed', e);
      if (mounted) setState(() => _error = context.l10n.listInviteFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final friends = _filtered;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Text(
                l10n.listInviteHeading,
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
            PendingInviteesSection(
              operations: _invitations,
              listId: widget.list.id,
              nameFor: _nameOf,
              onPendingChanged: (ids) => setState(() {
                _pendingInvitees = ids;
                _selected.removeAll(ids);
              }),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space16,
              ),
              child: InviteLevelPicker(
                value: _level,
                onChanged: _busy ? null : (v) => setState(() => _level = v),
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space16,
              ),
              child: ButlerySearchBox(
                controller: _searchController,
                hintText: l10n.shoppingSearchFriends,
                onChanged: (_) => setState(() {}),
              ),
            ),
            Flexible(
              child: friends.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(AppDimensions.space16),
                      child: Text(
                        _searchController.text.isNotEmpty
                            ? l10n.shoppingNoFriendsFound
                            : l10n.shoppingAllFriendsAreMembers,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ButlerySheetListCard(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: friends.length,
                        separatorBuilder: (_, _) =>
                            const ButleryDivider(spacing: 1),
                        itemBuilder: (context, i) =>
                            _friendTile(friends[i], cs),
                      ),
                    ),
            ),
            if (_selected.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: ActionButtons.primaryButton(
                  context,
                  label: l10n.listInviteButtonCount(_selected.length),
                  icon: ButleryIcons.userPlus,
                  isLoading: _busy,
                  onPressed: _busy ? null : _invite,
                  isExpanded: true,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _friendTile(UserProfile friend, ColorScheme cs) {
    final invited = _pendingInvitees.contains(friend.uid);
    final shownName = storedNameOr(
      friend.displayName,
      context.l10n.shoppingUnknownUser,
    );
    return ButleryCheckboxTile(
      secondary: AvatarCircle(
        imageUrl: friend.avatarUrl,
        displayName: shownName,
        tone: AvatarCircleTone.paper,
      ),
      title: Text(shownName, style: AppTextStyles.contentTitle),
      subtitle: invited
          ? Text(
              context.l10n.listInviteAlreadyInvited,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          : null,
      value: _selected.contains(friend.uid),
      onChanged: invited
          ? null
          : (selected) => setState(() {
              if (selected) {
                _selected.add(friend.uid);
              } else {
                _selected.remove(friend.uid);
              }
            }),
    );
  }
}
