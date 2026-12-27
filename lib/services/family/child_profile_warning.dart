import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// Whether a confirmation must warn that the server deletes the children's
/// diner profiles once no adult is left in a household (BUT-2764).
///
/// The app cannot tell whether another member is an adult, so the sentences
/// the answers lead to are conditional. A read that fails or takes longer
/// than [patience] answers true.
class ChildProfileWarning {
  const ChildProfileWarning({
    required HouseholdLinks links,
    required OwnProfileReader? profiles,
    required bool Function() isOnline,
    this.patience = rosterPatience,
  }) : _links = links,
       _profiles = profiles,
       _isOnline = isOnline;

  final HouseholdLinks _links;
  final OwnProfileReader? _profiles;
  final bool Function() _isOnline;
  final Duration patience;

  bool? get _isAdult => _profiles?.currentUserProfile?.isAccountAdult;

  /// For a person on the way out who is not known to be a minor: of [group]'s
  /// household, or of every household when [group] is null (account deletion).
  Future<bool> forAdultLeaving([FriendCategory? group]) async {
    if (_isAdult == false || (group != null && !group.isHousehold)) {
      return false;
    }
    return _childAtRisk(group, needsAnotherMember: true);
  }

  /// For a person known not to be an adult who removes a member from [group],
  /// unmarks it or deletes it.
  Future<bool> forMinorActingOn(FriendCategory group) async {
    if (_isAdult != false || !group.isHousehold) return false;
    return _childAtRisk(group, needsAnotherMember: false);
  }

  Future<bool> _childAtRisk(
    FriendCategory? group, {
    required bool needsAnotherMember,
  }) async {
    if (!_isOnline()) return true;
    try {
      return await _read(
        group,
        needsAnotherMember,
      ).timeout(patience, onTimeout: () => true);
    } catch (e) {
      AppLogger.warning('Could not read the household before warning: $e');
      return true;
    }
  }

  Future<bool> _read(FriendCategory? group, bool needsAnotherMember) async {
    final repository = _links.households();
    final diners = _links.dinerProfiles();
    final userId = _links.currentUserId();
    if (repository == null || diners == null || userId == null) return true;

    final all = await repository.getForUser(userId);
    if (all.isEmpty) {
      // An empty answer from the cache throws here rather than passing as
      // "in no household".
      await repository.shareStanding(userId);
      return false;
    }
    for (final Household household in all) {
      if (group != null &&
          !(household.isLinkedToGroup &&
              household.sourceGroupId == group.id &&
              household.sourceGroupOwnerId == group.ownerId)) {
        continue;
      }
      if (needsAnotherMember &&
          !household.members.any((m) => m.userId != userId)) {
        continue;
      }
      final profiles = await diners.getByHousehold(household.id);
      if (profiles.any((p) => p.isMinor)) return true;
    }
    return false;
  }
}
