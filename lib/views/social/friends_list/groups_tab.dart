// lib/views/social/friends_list/groups_tab.dart

import 'package:flutter/material.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/models/group_invitation.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/social/friends_list/group_invitation_card.dart';
import 'package:butlery/views/social/recipe_invitations_host.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';

/// GroupsTab - Groups tab component
/// Displays user's groups and pending group invitations.
class GroupsTab {
  static Widget build(
    BuildContext context,
    UnifiedFriendsService friendsService, {
    VoidCallback? onCreateGroup,
  }) => RecipeInvitationsHost(
    builder: (context, recipeCards) => _content(
      context,
      friendsService,
      recipeCards,
      onCreateGroup: onCreateGroup,
    ),
  );

  static Widget _content(
    BuildContext context,
    UnifiedFriendsService friendsService,
    List<Widget> recipeCards, {
    VoidCallback? onCreateGroup,
  }) {
    final groups = friendsService.categories.getMemberCategories();
    final pendingInvitations =
        friendsService.invitations.pendingReceivedInvitations;
    final noInvitations = pendingInvitations.isEmpty && recipeCards.isEmpty;

    if (friendsService.isLoading && groups.isEmpty && noInvitations) {
      return StateWidget.loading(message: context.l10n.groupLoadingGroups);
    }

    return RefreshIndicator(
      onRefresh: () async {
        await Future.wait([
          friendsService.categories.refresh(),
          friendsService.invitations.refresh(),
        ]);
      },
      child: CustomScrollView(
        slivers: [
          // Pending invitations section
          if (!noInvitations) ...[
            SliverToBoxAdapter(
              child: _buildInvitationsHeader(
                context,
                pendingInvitations,
                recipeCards.length,
              ),
            ),
            if (recipeCards.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space12,
                  vertical: AppDimensions.space4,
                ),
                sliver: SliverList.list(children: recipeCards),
              ),
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final invitation = pendingInvitations[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.space12,
                      vertical: AppDimensions.space4,
                    ),
                    child: GroupInvitationCard.build(
                      context,
                      invitation,
                      friendsService,
                    ),
                  );
                },
                childCount: pendingInvitations.length,
              ),
            ),
            // Separator
            if (groups.isNotEmpty)
              SliverToBoxAdapter(
                child: _buildSeparator(context),
              ),
          ],

          if (groups.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: ButleryTopBar.sideMargin(context),
                ),
                child: _buildGroupsSection(context, groups, onCreateGroup),
              ),
            ),

          // A user with only invitations still needs a way to start a group.
          if (groups.isEmpty && !noInvitations && onCreateGroup != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: ButleryTopBar.sideMargin(context),
                ),
                child: ButleryListSection(
                  rows: [
                    ButleryListRow(
                      label: context.l10n.groupCreateGroup,
                      leading: ButleryIcons.plus,
                      onTap: onCreateGroup,
                    ),
                  ],
                ),
              ),
            ),

          // Empty state — BUT-979: branded illustration + first-touch copy
          // via the noGroups variant. Old `groupNoGroupsYet` /
          // `groupNoGroupsDescription` keys stay in the arb files for any
          // unrelated callers but this widget now flows the friendlier
          // `emptyNoGroupsTitle` ("Matlagning tillsammans, enklare").
          if (groups.isEmpty && noInvitations) ...[
            SliverFillRemaining(
              child: StateWidget.noGroups(
                actionLabel: onCreateGroup != null
                    ? context.l10n.groupCreateGroup
                    : null,
                onCreateGroup: onCreateGroup,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Widget _buildInvitationsHeader(
    BuildContext context,
    List<GroupInvitation> invitations,
    int recipeCount,
  ) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: ButleryTopBar.sideMargin(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ButleryListSection(
            title: recipeCount > 0
                ? context.l10n.recipeInvitationsSection
                : context.l10n.groupInvitationsCount(invitations.length),
            rows: const [],
          ),
          if (recipeCount == 0) ...[
            const SizedBox(height: AppDimensions.space4),
            Text(
              context.l10n.groupInvitationsDescription,
              style: AppTextStyles.bodySmall.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Widget _buildGroupsSection(
    BuildContext context,
    List<FriendCategory> groups,
    VoidCallback? onCreateGroup,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppDimensions.space16),
        Row(
          children: [
            Expanded(
              child: SectionHeading(
                context.l10n.groupMyGroupsCount(groups.length),
              ),
            ),
            if (onCreateGroup != null)
              ButleryTextButton(
                label: context.l10n.groupNewGroup,
                icon: ButleryIcons.plus,
                dense: true,
                onPressed: onCreateGroup,
              ),
          ],
        ),
        ButleryListSection(
          rows: [for (final group in groups) _groupRow(context, group)],
        ),
      ],
    );
  }

  static Widget _groupRow(BuildContext context, FriendCategory group) {
    final description = group.description;
    return ButleryItemRow(
      key: ValueKey(group.id),
      padded: false,
      leading: AvatarCircle(glyph: group.emoji ?? '👥'),
      title: group.name,
      subtitle: description?.isNotEmpty == true
          ? '$description\n${group.summary}'
          : group.summary,
      showChevron: true,
      onTap: () =>
          Navigator.pushNamed(context, Routes.groupDetail, arguments: group.id),
    );
  }

  static Widget _buildSeparator(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(AppDimensions.space16),
      child: Column(
        children: [
          SizedBox(height: AppDimensions.space16),
          ButleryDivider(),
          SizedBox(height: AppDimensions.space8),
        ],
      ),
    );
  }
}
