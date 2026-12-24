import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_share_viewmodel.dart';
import 'package:butlery/widgets/common/chips/butlery_removable_chip.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/list/person_check_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

/// The ticked groups and friends, each with a cross.
class RecipeSharePicks extends StatelessWidget {
  const RecipeSharePicks({required this.viewModel, super.key});

  final RecipeShareViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    if (viewModel.pickedCount == 0) return const SizedBox.shrink();
    ButleryRemovableChip chip(Key key, String name, VoidCallback onRemove) =>
        ButleryRemovableChip(
          key: key,
          label: name,
          onRemove: onRemove,
          removeLabel: context.l10n.commonRemoveLabel(name),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space4),
      child: Wrap(
        spacing: AppDimensions.space8,
        runSpacing: AppDimensions.space4,
        children: [
          for (final group in viewModel.pickedGroups)
            chip(
              ValueKey('picked-group-${group.id}'),
              group.name,
              () => viewModel.toggleGroup(group),
            ),
          for (final friend in viewModel.pickedFriends)
            chip(
              ValueKey('picked-friend-${friend.uid}'),
              friend.displayName,
              () => viewModel.toggleFriend(friend.uid),
            ),
        ],
      ),
    );
  }
}

/// The friends or the groups to tick, or why there is no list.
class RecipeSharePeople extends StatelessWidget {
  const RecipeSharePeople({required this.viewModel, super.key});

  final RecipeShareViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (viewModel.loadingPeople) return _note(context, l10n.commonLoading);
    if (viewModel.peopleUnreadable) {
      return InlineError(
        what: l10n.friendsLoadFailed,
        actionLabel: l10n.commonRetry,
        onAction: viewModel.load,
      );
    }
    final searching = viewModel.query.trim().isNotEmpty;
    final List<Widget> rows;
    if (viewModel.tab == RecipeShareTab.friends) {
      rows = [
        for (final friend in viewModel.friends)
          PersonCheckRow(
            key: ValueKey('share-friend-${friend.uid}'),
            name: friend.displayName,
            avatarUrl: friend.avatarUrl,
            checked: viewModel.isFriendPicked(friend.uid),
            onChanged: (_) => viewModel.toggleFriend(friend.uid),
          ),
      ];
      if (rows.isEmpty) {
        return _note(
          context,
          searching
              ? l10n.shareNoFriendsMatchedSearch
              : l10n.shareNoFriendsAvailable,
        );
      }
    } else {
      rows = [
        for (final group in viewModel.groups)
          PersonCheckRow(
            key: ValueKey('share-group-${group.ownerId}-${group.id}'),
            name: group.name,
            detail: l10n.shareGroupMembersCount(group.friendUserIds.length),
            checked: viewModel.isGroupPicked(group),
            onChanged: (_) => viewModel.toggleGroup(group),
          ),
      ];
      if (rows.isEmpty) {
        return _note(
          context,
          searching
              ? l10n.shareNoGroupsMatchedSearch
              : l10n.shareNoGroupsAvailable,
        );
      }
    }
    return ButlerySheetCard(rows: rows, margin: false);
  }

  Widget _note(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppDimensions.space16),
    child: Text(
      text,
      style: AppTextStyles.bodyMedium.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}
