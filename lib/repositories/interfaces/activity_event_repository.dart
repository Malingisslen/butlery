import 'package:butlery/models/social/activity_event.dart';

/// One page of the feed. [hasMore] and [nextBefore] describe what was READ, so
/// a page that lost rows to filtering neither ends the feed nor rereads them.
class ActivityEventPage {
  const ActivityEventPage({
    required this.events,
    this.hasMore = false,
    this.nextBefore,
  });

  static const empty = ActivityEventPage(events: []);

  final List<ActivityEvent> events;
  final bool hasMore;

  /// Where the next page starts; null when nothing was read.
  final DateTime? nextBefore;
}

/// Repository interface for social activity events.
abstract class ActivityEventRepository {
  /// Write a new activity event.
  Future<void> addEvent(ActivityEvent event);

  /// Replaces `extraData` on the stored event with [event]'s id. Returns
  /// false when there is no such event to update; reads nothing.
  Future<bool> updateExtraData(ActivityEvent event);

  /// Deletes one of the signed-in user's own events. Reads nothing: the rules
  /// refuse an event that is somebody else's or already gone.
  Future<void> removeEvent(String eventId);

  /// Fetch recent activity from a set of friends, paginated by timestamp.
  /// Events of a type this version does not know are left out.
  Future<ActivityEventPage> fetchFriendActivity({
    required List<String> friendIds,
    int limit = 20,
    DateTime? before,
  });

  /// Delete all events by a specific user (for GDPR deletion).
  Future<int> deleteAllByUser(String userId);

  /// Export all activity events authored by [userId] for GDPR Article 20.
  /// Returns raw `{id, data}` shapes. Implementations MUST validate the
  /// caller owns [userId].
  Future<List<Map<String, dynamic>>> exportEventsByUser(
    String userId, {
    int maxDocuments = 1000,
  });
}
