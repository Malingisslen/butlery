// lib/views/social/friends_list/friends_tab.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/viewmodels/friends_viewmodel.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/layout/butlery_page_body.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/views/social/friend_requests/friend_request_card.dart';
import 'package:butlery/views/social/friends_list/invitation_link_share.dart';
import 'package:butlery/views/social/friends_list/search_result_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';

/// The Vänner tab: a search box that looks among friends and for new people,
/// incoming requests answered in place, the invite row and the friends.
class FriendsTabBody extends StatefulWidget {
  const FriendsTabBody({required this.viewModel, super.key});

  final FriendsViewModel viewModel;

  @override
  State<FriendsTabBody> createState() => _FriendsTabBodyState();
}

class _FriendsTabBodyState extends State<FriendsTabBody> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';

  static const double _emptyStateHeight = 300;

  FriendsViewModel get _vm => widget.viewModel;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String query) {
    setState(() => _query = query.trim());
    _vm.updateSearch(query);
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.isNotEmpty;
    return RefreshIndicator(
      onRefresh: _vm.refresh,
      child: ListView(
        padding: ButleryPageBody.margin(
          context,
          bottom: AppDimensions.space32,
        ),
        children: [
          const SizedBox(height: AppDimensions.space12),
          ButlerySearchBox(
            controller: _controller,
            hintText: context.l10n.socialSearchFriendsOrFindNewHint,
            onChanged: _onChanged,
          ),
          if (searching) ..._searchBody(context) else ..._listBody(context),
        ],
      ),
    );
  }

  List<Widget> _listBody(BuildContext context) {
    final l10n = context.l10n;
    final incoming = _vm.incomingRequests;
    final sentCount = _vm.sentRequests.length;
    final friends = _vm.friends;
    return [
      if (incoming.isNotEmpty) ...[
        const SizedBox(height: AppDimensions.space16),
        SectionHeading(
          l10n.socialRequestsSectionCount(incoming.length),
          tone: SectionHeadingTone.emphasis,
        ),
        for (final request in incoming) ...[
          FriendRequestCard.buildIncomingCard(
            context,
            request,
            _vm,
            false,
            (_) {},
          ),
          const ButleryDivider(),
        ],
      ],
      ButleryListSection(
        rows: [
          if (sentCount > 0)
            ButleryListRow(
              label: l10n.socialSentRequestsLink(sentCount),
              onTap: () => Navigator.pushNamed(context, Routes.friendRequests),
            ),
          ButleryListRow(
            label: l10n.socialInviteFriends,
            subtitle: l10n.socialShareProfileLink,
            onTap: () => InvitationLinkShare.shareInvitationLink(context, _vm),
          ),
        ],
      ),
      if (friends.isEmpty && incoming.isEmpty)
        SizedBox(
          height: _emptyStateHeight,
          child: StateWidget.empty(
            variant: EmptyStateVariant.noFriends,
            title: l10n.friendsEmptyHeadline,
            subtitle: l10n.friendsEmptySubtitle,
          ),
        )
      else if (friends.isNotEmpty)
        _friendsSection(context, friends.length, friends),
    ];
  }

  List<Widget> _searchBody(BuildContext context) {
    final l10n = context.l10n;
    final needle = _query.toLowerCase();
    final matching = [
      for (final f in _vm.friends)
        if (f.displayName.toLowerCase().contains(needle)) f,
    ];
    final friendIds = {for (final f in _vm.friends) f.uid};
    final others = [
      for (final u in _vm.searchResults)
        if (!friendIds.contains(u.uid)) u,
    ];
    return [
      if (matching.isNotEmpty)
        _friendsSection(context, matching.length, matching),
      const SizedBox(height: AppDimensions.space16),
      SectionHeading(
        l10n.socialFindNewPeople,
        tone: SectionHeadingTone.emphasis,
      ),
      const SizedBox(height: AppDimensions.space8),
      if (_vm.isSearching)
        Padding(
          padding: const EdgeInsets.all(AppDimensions.space16),
          child: Center(child: Text(l10n.socialSearchingUsers)),
        )
      else if (others.isEmpty)
        SizedBox(
          height: _emptyStateHeight,
          child: _vm.searchDegraded
              ? StateWidget.error(
                  message: _vm.searchError ?? l10n.socialSearchUnavailable,
                )
              : StateWidget.noFriendsSearchResults(),
        )
      else
        for (final user in others) ...[
          SearchResultCard.build(context, user, _vm),
          const SizedBox(height: AppDimensions.space4),
        ],
    ];
  }

  Widget _friendsSection(
    BuildContext context,
    int count,
    List<UserProfile> friends,
  ) {
    return ButleryListSection(
      title: context.l10n.socialFriendsSection(count),
      rows: [
        for (final friend in friends)
          ButleryItemRow(
            key: ValueKey(friend.uid),
            padded: false,
            leading: AvatarCircle(
              imageUrl: friend.avatarUrl,
              displayName: friend.displayName,
            ),
            title: friend.displayName,
            subtitle: friend.visibleBio?.isNotEmpty == true
                ? friend.visibleBio
                : null,
            showChevron: true,
            onTap: () => Navigator.pushNamed(
              context,
              Routes.friendProfile,
              arguments: friend,
            ),
          ),
      ],
    );
  }
}
