import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/models/social_request.dart';

/// Reads the owner's own `recipe_invite_members` documents and the invitations
/// they have sent by name, into one answer per recipe id.
///
/// A seat's `viaGroupId` is left behind on purpose. It is empty for a minor
/// who came through a group (`acceptRecipeInvitation`), so passing it on would
/// let the owner tell who is one.
Map<String, SentRecipeInvitations> sentRecipeInvitationsFrom({
  required Iterable<Map<String, dynamic>> members,
  required Iterable<SocialRequest> named,
}) {
  final accepted = <String, List<AcceptedRecipeInvitee>>{};
  final groups = <String, List<WaitingRecipeGroup>>{};
  for (final data in members) {
    final recipeId = SerializationUtils.safeString(data, 'recipeId');
    if (recipeId.isEmpty) continue;
    accepted[recipeId] = _accepted(data);
    groups[recipeId] = _groups(data);
  }

  final waiting = <String, List<WaitingRecipeInvitee>>{};
  for (final request in named) {
    final recipeId = request.recipeId;
    if (!request.isRecipeInvitation || recipeId == null) continue;
    // The two are read apart, so for a moment a yes can be in both.
    final hasSaidYes =
        accepted[recipeId]?.any((a) => a.userId == request.toUserId) ?? false;
    if (hasSaidYes) continue;
    (waiting[recipeId] ??= []).add(
      WaitingRecipeInvitee(
        userId: request.toUserId,
        sentAt: request.sentAt,
        expiresAt: request.expiresAt,
      ),
    );
  }

  return {
    for (final recipeId in {...accepted.keys, ...waiting.keys})
      recipeId: SentRecipeInvitations(
        accepted: accepted[recipeId] ?? const [],
        waiting: (waiting[recipeId] ?? [])
          ..sort((a, b) => a.sentAt.compareTo(b.sentAt)),
        groups: groups[recipeId] ?? const [],
      ),
  };
}

/// `memberIds` decides who has access, as it does on the server; `seats` only
/// adds since when.
List<AcceptedRecipeInvitee> _accepted(Map<String, dynamic> data) {
  final ids = data['memberIds'];
  final seats = _map(data['seats']);
  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  return [
    if (ids is List)
      for (final id in ids.whereType<String>())
        AcceptedRecipeInvitee(
          userId: id,
          since: SerializationUtils.safeDateTime(_map(seats[id]), 'since'),
        ),
  ]..sort((a, b) => (a.since ?? epoch).compareTo(b.since ?? epoch));
}

List<WaitingRecipeGroup> _groups(Map<String, dynamic> data) {
  final groups = <WaitingRecipeGroup>[];
  for (final MapEntry(key: groupId, :value) in _map(
    data['groupInvites'],
  ).entries) {
    final invite = _map(value);
    final count = invite['count'];
    final expiresAt = SerializationUtils.safeDateTime(invite, 'expiresAt');
    if (count is! num || expiresAt == null) continue;
    groups.add(
      WaitingRecipeGroup(
        groupId: groupId,
        invitedCount: count.toInt(),
        sentAt: SerializationUtils.safeDateTime(invite, 'sentAt'),
        expiresAt: expiresAt,
      ),
    );
  }
  return groups;
}

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};
