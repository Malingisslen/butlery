import 'package:clock/clock.dart';
import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/activity_event_repository.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/social/published_recipes_block.dart';

const int _kMaxItems = 5;
const Duration _kActivityRefreshInterval = Duration(minutes: 2);

/// What the group's members who are the viewer's friends have cooked, shared
/// and started lately. Hidden while there is nothing to show.
class GroupActivityFeed extends StatefulWidget {
  const GroupActivityFeed({
    required this.groupId,
    this.activityRepository,
    this.friendsService,
    super.key,
  });

  final String groupId;
  final ActivityEventRepository? activityRepository;
  final FriendsReader? friendsService;

  @override
  State<GroupActivityFeed> createState() => _GroupActivityFeedState();
}

class _GroupActivityFeedState extends State<GroupActivityFeed>
    with WidgetsBindingObserver {
  Timer? _activityRefreshTimer;

  List<ActivityEvent> _activities = const [];
  Map<String, UserProfile> _profileById = const {};
  // True while the host app is in the foreground / visible. We pause the
  // 2-min activity poll while backgrounded (BUT-629) — overnight phones
  // would otherwise hit fetchFriendActivity 30×/hour for nothing.
  // On resume we fire one immediate refresh to re-prime the feed.
  bool _foregrounded = true;

  ActivityEventRepository get _activityRepo =>
      widget.activityRepository ??
      ServiceLocator.get<ActivityEventRepository>();

  FriendsReader? get _friendsService =>
      widget.friendsService ?? ServiceLocator.tryGet<FriendsReader>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshActivity();
    _startActivityTimer();
  }

  @override
  void didUpdateWidget(covariant GroupActivityFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId != widget.groupId) {
      _refreshActivity();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _activityRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final shouldRun = state == AppLifecycleState.resumed;
    if (shouldRun == _foregrounded) return;
    _foregrounded = shouldRun;
    if (shouldRun) {
      // Re-prime immediately on resume so the user doesn't see stale data
      // for up to 2 min, then resume the periodic cadence.
      _refreshActivity();
      _startActivityTimer();
    } else {
      _activityRefreshTimer?.cancel();
      _activityRefreshTimer = null;
    }
  }

  void _startActivityTimer() {
    _activityRefreshTimer?.cancel();
    _activityRefreshTimer = Timer.periodic(
      _kActivityRefreshInterval,
      (_) => _refreshActivity(),
    );
  }

  Future<void> _refreshActivity() async {
    final friendIds = _resolveGroupFriendIds();
    if (friendIds.isEmpty) {
      if (!mounted) return;
      setState(() => _activities = const []);
      return;
    }
    try {
      final page = await _activityRepo.fetchFriendActivity(
        friendIds: friendIds,
        limit: _kMaxItems,
      );
      if (!mounted) return;
      setState(() {
        _activities = page.events;
        _profileById = _buildProfileMap();
      });
    } catch (e) {
      AppLogger.warning('GroupActivityFeed: activity fetch failed: $e');
    }
  }

  // Empty list = group not found or service unavailable → no
  // activity. Members who are not the viewer's friends are left out: the rules let
  // only friends read an activity event, and one unreadable event refuses the
  // whole query. Nor is anyone a moderator has hidden asked about.
  List<String> _resolveGroupFriendIds() {
    final friends = _friendsService;
    if (friends == null) return const [];
    final group = friends.categoriesList.firstWhereOrNull(
      (c) => c.id == widget.groupId,
    );
    if (group == null) return const [];
    final ids = group.allMemberIds.toSet();
    return [
      for (final f in friends.friends)
        if (ids.contains(f.uid) &&
            f.uid != friends.currentUserId &&
            !f.isHidden)
          f.uid,
    ];
  }

  Map<String, UserProfile> _buildProfileMap() {
    final friends = _friendsService;
    if (friends == null) return const {};
    return {for (final f in friends.friends) f.uid: f};
  }

  @override
  Widget build(BuildContext context) {
    final items = _activities.sorted(
      (a, b) => b.createdAt.compareTo(a.createdAt),
    );
    if (items.isEmpty) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(
        vertical: AppDimensions.space8,
      ),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(
          left: BorderSide(
            color: cs.onSurface,
            width: AppDimensions.borderWidthAccentEdge,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final activity in items.take(_kMaxItems))
            _FeedRow(
              key: ValueKey(activity.id),
              activity: activity,
              profile: _profileById[activity.actorId],
            ),
        ],
      ),
    );
  }
}

class _FeedRow extends StatelessWidget {
  const _FeedRow({
    required this.activity,
    required this.profile,
    super.key,
  });

  final ActivityEvent activity;
  final UserProfile? profile;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final actorName = profile?.displayName ?? activity.actorDisplayName;
    final published = activity.type == ActivityEventType.published;

    final head = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          AvatarCircle(
            imageUrl: profile?.avatarUrl,
            displayName: actorName,
          ),
          const SizedBox(width: AppDimensions.space8),
          Expanded(
            child: Text(
              _composeLine(context.l10n, actorName),
              style: AppTextStyles.bodyBold.copyWith(color: cs.onSurface),
              // The published line ends in what happened, so it wraps.
              maxLines: published ? null : 1,
              overflow: published ? null : TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppDimensions.space8),
          Text(
            _relativeLabel(activity.createdAt),
            style: AppTextStyles.labelSmall.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    if (!published) return head;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
          ),
          child: PublishedRecipesBlock(event: activity),
        ),
      ],
    );
  }

  String _composeLine(AppLocalizations l10n, String actorName) {
    return switch (activity.type) {
      ActivityEventType.addedIngredient => l10n.activityAddedIngredient(
        actorName,
        (activity.extraData['ingredient'] as String?).orEmpty(),
      ),
      ActivityEventType.startedCooking => l10n.activityStartedCooking(
        actorName,
        activity.recipeTitle,
      ),
      ActivityEventType.cooked =>
        '$actorName ${l10n.feedActionCooked} ${activity.recipeTitle}',
      ActivityEventType.shared =>
        '$actorName ${l10n.feedActionShared} ${activity.recipeTitle}',
      ActivityEventType.published =>
        '$actorName ${l10n.feedActionPublished(activity.publishedRecipes.length)}',
    };
  }

  String _relativeLabel(DateTime at) {
    final clamped = at.isAfter(clock.now()) ? clock.now() : at;
    return ContextualTimeFormatter.standard(clamped);
  }
}
