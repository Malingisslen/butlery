/// Service for emitting and fetching social activity feed events.
library;

import 'package:flutter/foundation.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/activity_event_repository.dart';
import 'package:butlery/repositories/interfaces/friends_repository.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service.dart';

typedef _Broadcaster = ({String userId, UserProfile? profile});

class ActivityFeedService extends BaseService {
  final ActivityEventRepository _repository;
  final PermissionService Function() _getPermissionService;
  final UserService Function() _getUserService;
  final FriendsRepository Function() _getFriendsRepository;
  final FriendsReader? Function() _getFriends;

  /// Pages read in a row while none of their rows can be shown.
  static const int _maxPagesPerFetch = 3;

  ActivityFeedService({
    required ActivityEventRepository repository,
    required PermissionService Function() getPermissionService,
    required UserService Function() getUserService,
    required FriendsRepository Function() getFriendsRepository,
    required FriendsReader? Function() getFriends,
  }) : _repository = repository,
       _getPermissionService = getPermissionService,
       _getUserService = getUserService,
       _getFriendsRepository = getFriendsRepository,
       _getFriends = getFriends;

  @override
  String get serviceName => 'ActivityFeedService';

  /// BUT-1220: fires exactly once, the first time this user actually broadcasts
  /// an activity event, so the UI can surface a one-time "your friends can now
  /// see your activity" hint. Listeners reset it after showing the hint. The
  /// durable once-only guard is [UserProfile.hasSeenActivityFeedHint]; this
  /// notifier is the in-session trigger.
  final ValueNotifier<bool> firstEventHint = ValueNotifier<bool>(false);

  /// Fire-and-forget: emit an activity event visible to the actor's friends.
  /// Never throws — logs a warning on failure.
  Future<void> emitEvent(
    ActivityEventType type,
    String recipeId,
    String recipeTitle, {
    Map<String, dynamic>? extraData,
  }) async {
    try {
      final actor = _broadcaster(type);
      if (actor == null) return;
      await _repository.addEvent(
        ActivityEvent.create(
          actorId: actor.userId,
          actorDisplayName: actor.profile?.displayName ?? '?',
          type: type,
          recipeId: recipeId,
          recipeTitle: recipeTitle,
          extraData: extraData,
        ),
      );
      await _afterBroadcast(actor.profile);
    } catch (e) {
      AppLogger.warning('Failed to emit activity event: $e');
    }
  }

  /// Shows a cook of [recipe] in the friends' feed. There is one row per
  /// recipe and day ([ActivityEvent.cookedId]): when a photo already made it,
  /// the rules refuse this write and the photo's row stays.
  ///
  /// Carries the title and the user's own picture only. The rating and the
  /// note stay on the cook record, which nobody else reads.
  ///
  /// Never throws. Returns whether this call wrote the row; without a
  /// connection that answer comes when the write has been sent.
  Future<bool> emitCooked(Recipe recipe, {required DateTime cookedAt}) async {
    try {
      final actor = _broadcaster(ActivityEventType.cooked);
      if (actor == null) return false;
      final ownRecipe = recipe.createdBy == actor.userId;
      final image = ownRecipe
          ? RecipePhotoCopier.firstOwnPhoto(recipe.imageUrls, actor.userId)
          : null;
      await _repository.addEvent(
        _cookedEvent(
          actor,
          recipeId: recipe.id,
          recipeTitle: recipe.title,
          cookedAt: cookedAt,
          extraData: {'recipeImageUrl': ?image},
        ),
      );
      await _afterBroadcast(actor.profile);
      return true;
    } catch (e) {
      AppLogger.info('Cooked row not written: $e');
      return false;
    }
  }

  /// Puts a cook's photos in the friends' feed: on the row that day's
  /// "Lagat idag" made, or on a new one. Never throws.
  Future<void> emitCookedPhotos({
    required String recipeId,
    required String recipeTitle,
    required DateTime cookedAt,
    required List<String> photoUrls,
    String? caption,
  }) async {
    try {
      final actor = _broadcaster(ActivityEventType.cooked);
      if (actor == null || photoUrls.isEmpty) return;
      final event = _cookedEvent(
        actor,
        recipeId: recipeId,
        recipeTitle: recipeTitle,
        cookedAt: cookedAt,
        extraData: {
          'photoUrl': photoUrls.first,
          // BUT-949: full album so the feed can render a carousel.
          'photoUrls': photoUrls,
          'caption': ?caption,
        },
      );
      if (await _repository.updateExtraData(event)) return;
      await _repository.addEvent(event);
      await _afterBroadcast(actor.profile);
    } catch (e) {
      AppLogger.warning('Failed to emit cook photos: $e');
    }
  }

  /// Ångra: takes the row of the cook at [cookedAt] out of the feed, whatever
  /// the user's feed settings are by now. Never throws.
  Future<void> retractCooked(
    String recipeId, {
    required DateTime cookedAt,
  }) async {
    try {
      final userId = _getPermissionService().currentUserId;
      if (userId == null) return;
      await _repository.removeEvent(
        ActivityEvent.cookedId(userId, recipeId, cookedAt),
      );
    } catch (e) {
      AppLogger.warning('Failed to retract the cooked row: $e');
    }
  }

  ActivityEvent _cookedEvent(
    _Broadcaster actor, {
    required String recipeId,
    required String recipeTitle,
    required DateTime cookedAt,
    required Map<String, dynamic> extraData,
  }) => ActivityEvent.create(
    id: ActivityEvent.cookedId(actor.userId, recipeId, cookedAt),
    actorId: actor.userId,
    actorDisplayName: actor.profile?.displayName ?? '?',
    type: ActivityEventType.cooked,
    recipeId: recipeId,
    recipeTitle: recipeTitle,
    extraData: extraData,
    createdAt: cookedAt,
  );

  /// The signed-in user, or null when nothing of [type] may go to the feed.
  _Broadcaster? _broadcaster(ActivityEventType type) {
    final userId = _getPermissionService().currentUserId;
    if (userId == null) return null;
    final profile = _getUserService().currentUserProfile;

    // BUT-906: respect the user's activity-broadcast master opt-out.
    // Fire-and-forget, so a disabled feed silently skips the emit.
    if (profile?.shareActivityToFeed == false) return null;

    // BUT-1220: under the master toggle, respect the per-event-type opt-out.
    // An absent entry counts as enabled, so legacy/unset profiles broadcast
    // every type exactly as before.
    if (profile != null && !profile.isActivityEventTypeEnabled(type.name)) {
      return null;
    }
    return (userId: userId, profile: profile);
  }

  /// BUT-1220: first successful broadcast → trigger the one-time hint and
  /// persist the durable flag so it never fires again. A failed flag write
  /// must not count as a failed broadcast.
  Future<void> _afterBroadcast(UserProfile? profile) async {
    if (profile == null || profile.hasSeenActivityFeedHint) return;
    firstEventHint.value = true;
    try {
      await _getUserService().markActivityFeedHintSeen();
    } catch (e) {
      AppLogger.warning('Activity feed hint flag not saved: $e');
    }
  }

  /// Fetch the activity feed for the current user's friends, without anyone a
  /// moderator has hidden. Throws when it could not be read, so that a failure
  /// is not shown as an empty feed.
  Future<ActivityEventPage> fetchFeed({
    int limit = 20,
    DateTime? before,
  }) async {
    final userId = _getPermissionService().currentUserId;
    if (userId == null) return ActivityEventPage.empty;

    final friendIds = await _getFriendsRepository().fetchFriendIds(userId);
    final known = {
      for (final friend in _getFriends()?.friends ?? const <UserProfile>[])
        friend.uid: friend,
    };
    final shown = [
      for (final id in friendIds)
        if (!(known[id]?.isHidden ?? false)) id,
    ];
    if (shown.isEmpty) return ActivityEventPage.empty;

    var page = ActivityEventPage(
      events: const [],
      hasMore: true,
      nextBefore: before,
    );
    for (
      var read = 0;
      page.events.isEmpty && page.hasMore && read < _maxPagesPerFetch;
      read++
    ) {
      final next = await _repository.fetchFriendActivity(
        friendIds: shown,
        limit: limit,
        before: page.nextBefore,
      );
      page = ActivityEventPage(
        events: await _withoutHidden(next.events, known.keys.toSet()),
        hasMore: next.hasMore,
        nextBefore: next.nextBefore,
      );
    }
    return page;
  }

  /// Looks up only the people who are not among the friends in memory, as when
  /// the feed opens before that list has loaded; the profile cache answers the
  /// next time. Someone whose profile cannot be read keeps their rows.
  Future<List<ActivityEvent>> _withoutHidden(
    List<ActivityEvent> events,
    Set<String> known,
  ) async {
    final unknown = {for (final e in events) e.actorId}.difference(known);
    if (unknown.isEmpty) return events;
    final lookup = await _getUserService().getUserProfiles(unknown.toList());
    final hidden = {
      for (final p in lookup.profiles)
        if (p.isHidden) p.uid,
    };
    return hidden.isEmpty
        ? events
        : [
            for (final e in events)
              if (!hidden.contains(e.actorId)) e,
          ];
  }
}
