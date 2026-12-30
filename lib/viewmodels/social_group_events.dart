part of 'social_group_detail_viewmodel.dart';

extension _SocialGroupEvents on SocialGroupDetailViewModel {
  void _initialize() {
    _setupEventListening();
    // executeAsync has already put the failure in errorMessage for the view.
    loadGroupData().catchError((Object _) {});
  }

  /// Set up event listening for group changes.
  void _setupEventListening() {
    _eventSubscription = GroupEventBus.stream.listen((eventType) {
      switch (eventType) {
        case GroupEventType.created:
          // Not relevant for existing group
          break;
        case GroupEventType.updated:
        case GroupEventType.memberAdded:
        case GroupEventType.memberRemoved:
          // Check if current user is still a member
          _handleMembershipChange();
          break;
        case GroupEventType.deleted:
          // Check if this group was deleted
          _handleGroupDeletion();
          break;
      }
    });
  }

  /// Handle membership change events.
  void _handleMembershipChange() {
    final currentGroup = _friendsService.getCategoryById(groupId);
    final currentUserId = _permissionService.currentUserId;

    if (currentGroup != null && currentUserId != null) {
      final isStillMember = currentGroup.friendUserIds.contains(currentUserId);

      if (!isStillMember) {
        // User was removed from this group
        _clearUnavailableGroup();
        return;
      }
    }

    // Still a member, reload data
    loadGroupData();
  }

  /// Handle group deletion events.
  void _handleGroupDeletion() {
    final currentGroup = _friendsService.getCategoryById(groupId);
    if (currentGroup == null) {
      // Group was deleted
      _clearUnavailableGroup();
    } else {
      // Group still exists, reload data
      loadGroupData();
    }
  }
}
