/// Group detail view for group management and member coordination.

// lib/views/social/group_detail_view.dart

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'dart:async';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/social/groups/group_dialogs.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/social/add_members_to_group_view.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/household_week_scope.dart';

// Import focused components
import 'package:butlery/views/social/group_detail/group_detail_header.dart';
import 'package:butlery/views/social/group_detail/group_detail_app_bar.dart';
import 'package:butlery/views/social/group_detail/group_members_list.dart';
import 'package:butlery/widgets/social/groups/group_shared_content_section.dart';

// Import ViewModel and new dialogs
import 'package:butlery/viewmodels/social_group_detail_viewmodel.dart';
import 'package:butlery/widgets/social/groups/leave_group_flow.dart';
import 'package:butlery/widgets/social/groups/household_switch_flow.dart';
import 'package:butlery/views/social/group_detail/group_share_actions.dart';
import 'package:butlery/views/social/group_detail/group_share_section.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/social/family_presence_bar.dart';
import 'package:butlery/widgets/social/group_activity_feed.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout/layout_containers.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/services/unified/operations/friend_categories_operations.dart';

/// Group detail view with member management and sharing capabilities.
class GroupDetailView extends StatefulWidget {
  final String groupId;

  const GroupDetailView({
    super.key,
    required this.groupId,
  });

  @override
  State<GroupDetailView> createState() => _GroupDetailViewState();
}

class _GroupDetailViewState extends State<GroupDetailView>
    with ErrorHandlingMixin, GroupShareActions<GroupDetailView> {
  // ViewModel - single source of truth for business logic and state
  late SocialGroupDetailViewModel _viewModel;

  @override
  SocialGroupDetailViewModel get viewModel => _viewModel;

  // Local UI state (not part of business logic)
  bool _isNavigating = false;
  bool _reloading = false;
  bool _changingHousehold = false;

  @override
  void initState() {
    super.initState();
    _initializeViewModel();
  }

  /// Initialize ViewModel with dependencies and set up listener
  void _initializeViewModel() {
    _viewModel = SocialGroupDetailViewModel.forGroup(widget.groupId);

    // Listen to ViewModel changes to trigger UI updates
    _viewModel.addListener(_onViewModelChanged);
  }

  /// Handle ViewModel state changes
  void _onViewModelChanged() {
    if (!mounted) return;
    setState(() {
      // State update triggered by ViewModel changes
    });

    // Handle navigation for removed/deleted groups
    if (_viewModel.group == null &&
        _viewModel.errorMessage == null &&
        !_reloading &&
        !_isNavigating) {
      _navigateAway();
    }
  }

  Future<void> _retryLoad() async {
    // clearError() notifies before the load starts, and a null group with no
    // error would then read as a removed group.
    _reloading = true;
    try {
      await _viewModel.loadGroupData();
    } catch (_) {
      // loadGroupData has put the failure in errorMessage for the view.
    } finally {
      _reloading = false;
    }
    if (mounted) _onViewModelChanged();
  }

  /// Navigate away when group is deleted or user removed
  void _navigateAway() {
    if (_isNavigating || !mounted) return;
    setState(() {
      _isNavigating = true;
    });
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _viewModel.removeListener(_onViewModelChanged);
    _viewModel.dispose();
    super.dispose();
  }

  Future<void> _refreshData() async {
    await _viewModel.refreshData();
  }

  Widget _buildGroupHeader(FriendCategory group) {
    return GroupDetailHeader.build(
      context,
      group,
      isAdmin: _viewModel.isAdmin,
      isHousehold: _viewModel.isHousehold,
      onToggleHousehold: (value) => _toggleHousehold(group, value),
    );
  }

  Future<void> _toggleHousehold(FriendCategory group, bool value) async {
    // A second tap while the first is still being checked asks nothing twice.
    if (_changingHousehold) return;
    _changingHousehold = true;
    try {
      if (await HouseholdSwitchFlow.mayChange(
            context,
            group: group,
            value: value,
          ) &&
          mounted) {
        final change = await _viewModel.toggleHousehold(value);
        if (change == HouseholdChange.saved) {
          // The server makes or ends the household from this, so which week
          // and pantry apply is asked again (BUT-2840).
          ServiceLocator.tryGet<HouseholdWeekScope>()?.invalidate();
          ServiceLocator.tryGet<HouseholdPantryScope>()?.invalidate();
        } else if (mounted) {
          SnackBarUtils.showFailure(
            context,
            what: change == HouseholdChange.offline
                ? context.l10n.errorNetwork
                : context.l10n.householdChangeFailed,
          );
        }
      }
    } finally {
      _changingHousehold = false;
    }
  }

  void _handleMenuAction(String action, FriendCategory group) {
    switch (action) {
      case 'edit':
        _showEditGroupDialog(group);
        break;
      case 'delete':
        _showDeleteGroupDialog(group);
        break;
      case 'leave_group': // Handle leave group from popup menu
        _leaveGroup(group);
        break;
    }
  }

  Future<void> _showEditGroupDialog(FriendCategory group) async {
    final updated = await GroupDialogs.showEditGroupDialog(
      context,
      group: group,
    );

    if (updated != null && mounted) {
      SnackBarUtils.showSuccess(context, context.l10n.groupUpdated);
      await _viewModel.loadGroupData();
    }
  }

  Future<void> _showAddMembersDialog() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AddMembersToGroupView(groupId: widget.groupId),
      ),
    );

    if (result == true && mounted) {
      SnackBarUtils.showSuccess(
        context,
        context.l10n.groupInvitationsSentSuccess,
      );
      await _viewModel.loadGroupData();
    }
  }

  Future<void> _showDeleteGroupDialog(FriendCategory group) async {
    if (_isNavigating) {
      return;
    }

    final shouldDelete = await GroupDialogs.showDeleteGroupDialog(
      context,
      group: group,
    );

    if (shouldDelete == true && mounted && !_isNavigating) {
      if (mounted) {
        setState(() {
          _isNavigating = true;
        });
      }

      try {
        await Future.delayed(const Duration(milliseconds: 100));

        if (!mounted) {
          return;
        }

        SnackBarUtils.showSuccess(
          context,
          context.l10n.groupDeleted(group.name),
        );

        Navigator.pushReplacementNamed(
          context,
          '/friends',
          arguments: {'tabIndex': 2}, // Navigate to groups tab
        );
      } catch (e) {
        if (mounted) {
          Navigator.pop(context);
        }
      } finally {
        if (mounted) {
          setState(() {
            _isNavigating = false;
          });
        }
      }
    }
  }

  /// Show both members and pending invitations
  Widget _buildMembersSection(List<UserProfile> members) {
    return GroupMembersList.build(
      context,
      members: members,
      pendingInvitations: _viewModel.pendingInvitations,
      inviteeNames: _viewModel.inviteeNames,
      group: _viewModel.group!,
      onAddMembers: _showAddMembersDialog,
      onMemberRemoved: () => _viewModel.loadGroupData(),
      onInvitationCancelled: () => _viewModel.loadGroupData(),
    );
  }

  Future<void> _leaveGroup(FriendCategory group) => LeaveGroupFlow.run(
    context,
    viewModel: _viewModel,
    group: group,
    onDeleteEmptyGroup: () => _showDeleteGroupDialog(group),
    onLeft: (message) {
      SnackBarUtils.showSuccess(context, message);
      Navigator.pushReplacementNamed(
        context,
        '/friends',
        arguments: {'tabIndex': 2},
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    // Show loading state while initial data loads
    if (_viewModel.isLoading && _viewModel.group == null) {
      // The bar names the page, not the loading; the body says what is
      // fetched under the plate line (B-18).
      return ButleryPage.undersida(
        title: context.l10n.socialGroups,
        body: StateWidget.loading(message: context.l10n.groupLoadingInfo),
      );
    }

    if (_viewModel.group == null && _viewModel.errorMessage != null) {
      return ButleryPage.undersida(
        title: context.l10n.socialGroups,
        body: StateWidget.error(
          message: _viewModel.errorMessage!,
          actionLabel: context.l10n.commonRetry,
          onAction: _retryLoad,
        ),
      );
    }

    if (_viewModel.group == null) {
      return ButleryPage.undersida(
        title: context.l10n.groupNotFound,
        body: StateWidget.empty(
          title: context.l10n.groupNotFound,
          subtitle: context.l10n.groupNotFoundDescription,
          icon: ButleryIcons.triangleAlert,
        ),
      );
    }

    // Main group detail UI
    final group = _viewModel.group!;
    final members = _viewModel.members;

    // The two actions the page is for sit at its foot, as drawn, where the
    // tab bar would be.
    return ButleryPage.undersida(
      title: group.name,
      backTo: context.l10n.socialFriendsAndGroups,
      showTabBar: false,
      actions: GroupDetailAppBar.actions(
        context,
        group: group,
        isResolvingLeave: _viewModel.isResolvingLeave,
        onMenuAction: (action) => _handleMenuAction(action, group),
      ),
      bottomNavigationBar: BottomActionContainer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FormButton(
              key: const ValueKey('groupDetail.whatToEat'),
              label: context.l10n.askWhatToEat,
              onPressed: () => startMealVotePoll(group),
              expand: true,
            ),
            const SizedBox(height: AppDimensions.space12),
            ActionButtons.outlinedButton(
              context,
              key: const ValueKey('groupDetail.share'),
              label: context.l10n.groupShareSheetButton,
              onPressed: () => GroupShareSection.showSheet(
                context,
                onShareRecipe: () => showRecipeSelectionForGroup(group),
                onShareMenu: () => showMenuSelectionForGroup(group),
                onShareShoppingList: () =>
                    showShoppingListSelectionForGroup(group),
              ),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _refreshData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: ButleryPageBody.margin(
            context,
            bottom: AppDimensions.space32,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // BUT-407: online-members presence bar for this group.
              FamilyPresenceBar(groupId: group.id),
              GroupActivityFeed(groupId: group.id),
              _buildGroupHeader(group),
              const SizedBox(height: AppDimensions.space16),
              _buildMembersSection(members),
              const SizedBox(height: AppDimensions.space24),
              GroupSharedContentSection(group: group),
            ],
          ),
        ),
      ),
    );
  }
}
