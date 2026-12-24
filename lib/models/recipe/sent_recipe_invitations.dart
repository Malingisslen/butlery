import 'package:clock/clock.dart';

/// Someone who said yes and can read the recipe.
class AcceptedRecipeInvitee {
  const AcceptedRecipeInvitee({required this.userId, this.since});

  final String userId;

  /// When they said yes. Null when the stored time cannot be read, which does
  /// not take their access away.
  final DateTime? since;
}

/// Someone picked by name who has not answered.
class WaitingRecipeInvitee {
  const WaitingRecipeInvitee({
    required this.userId,
    required this.sentAt,
    required this.expiresAt,
  });

  final String userId;
  final DateTime sentAt;
  final DateTime expiresAt;
}

/// A group whose invitation can still be answered. Never who is in it: the
/// owner is told only how many it went to (Malin 2026-12-23).
class WaitingRecipeGroup {
  const WaitingRecipeGroup({
    required this.groupId,
    required this.invitedCount,
    required this.sentAt,
    required this.expiresAt,
  });

  final String groupId;

  /// How many it reached, not how many are left to answer: someone who says yes
  /// leaves the number and is listed by name, someone who says no stays in it.
  final int invitedCount;
  final DateTime? sentAt;
  final DateTime expiresAt;
}

/// Whom the signed-in user has invited to one recipe of their own
/// (BUT-2660).
class SentRecipeInvitations {
  const SentRecipeInvitations({
    this.accepted = const [],
    List<WaitingRecipeInvitee> waiting = const [],
    List<WaitingRecipeGroup> groups = const [],
  }) : _waiting = waiting,
       _groups = groups;

  /// Oldest yes first, those who came through a group among the others.
  final List<AcceptedRecipeInvitee> accepted;
  final List<WaitingRecipeInvitee> _waiting;
  final List<WaitingRecipeGroup> _groups;

  // Asked each time, since the same object can be shown for days.

  /// Oldest first.
  List<WaitingRecipeInvitee> get waiting => [
    for (final invitee in _waiting)
      if (clock.now().isBefore(invitee.expiresAt)) invitee,
  ];

  List<WaitingRecipeGroup> get groups => [
    for (final group in _groups)
      if (clock.now().isBefore(group.expiresAt)) group,
  ];

  bool get isEmpty => accepted.isEmpty && waiting.isEmpty && groups.isEmpty;
}
