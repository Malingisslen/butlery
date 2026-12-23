import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/viewmodels/collaborative_shopping_viewmodel.dart';

/// Who the list is shared with, seen from the signed-in user.
extension CollaborativeShoppingPeople on CollaborativeShoppingViewModel {
  /// The names of [participantNames] that are not the signed-in user's.
  List<String> get otherParticipantNames {
    final uid = currentUserId;
    return {
      if (currentList?.ownerId != uid)
        ?knownStoredName(currentList?.ownerDisplayName),
      for (final item in [...activeItems, ...completedItemsList])
        if (item.assignedToUserId != uid)
          ?knownStoredName(item.assignedToDisplayName),
    }.toList();
  }

  /// The other members [otherParticipantNames] does not name.
  int get otherParticipantsWithoutName {
    final others =
        (currentList?.memberCount ?? 0) - 1 - otherParticipantNames.length;
    return others > 0 ? others : 0;
  }
}
