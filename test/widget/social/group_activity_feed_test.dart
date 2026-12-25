// test/widget/social/group_activity_feed_test.dart
//
// The group page's activity feed: which friends it asks about, how it draws
// each kind of event, and that it stops polling in the background.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/activity_event_repository.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/widgets/common/recipe_thumbnail.dart';
import 'package:butlery/widgets/social/group_activity_feed.dart';

class _FakeActivityRepo implements ActivityEventRepository {
  List<ActivityEvent> events;
  int fetchCount = 0;
  List<String>? askedFor;
  int? askedLimit;

  _FakeActivityRepo(this.events);

  @override
  Future<ActivityEventPage> fetchFriendActivity({
    required List<String> friendIds,
    int limit = 20,
    DateTime? before,
  }) async {
    fetchCount++;
    askedFor = friendIds;
    askedLimit = limit;
    return ActivityEventPage(events: events);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFriendsService implements UnifiedFriendsService {
  final String _myId;
  final List<FriendCategory> _cats;
  final List<UserProfile> _friends;

  _FakeFriendsService({
    required String myId,
    required List<FriendCategory> categories,
    required List<UserProfile> friends,
  }) : _myId = myId,
       _cats = categories,
       _friends = friends;

  @override
  String? get currentUserId => _myId;

  @override
  List<FriendCategory> get categoriesList => List.unmodifiable(_cats);

  @override
  List<UserProfile> get friends => List.unmodifiable(_friends);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UserProfile _profile(
  String uid, {
  String? name,
  bool isHidden = false,
}) => UserProfile(
  uid: uid,
  displayName: name ?? uid[0].toUpperCase() + uid.substring(1),
  email: '$uid@butlery.test',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 4, 20),
  isHidden: isHidden,
);

ActivityEvent _activity({
  required String id,
  required String actor,
  required ActivityEventType type,
  String recipeId = 'r1',
  String recipeTitle = 'Kycklinggryta',
  Map<String, dynamic>? extra,
  DateTime? at,
}) => ActivityEvent(
  id: id,
  actorId: actor,
  actorDisplayName: actor[0].toUpperCase() + actor.substring(1),
  type: type,
  recipeId: recipeId,
  recipeTitle: recipeTitle,
  extraData: extra ?? const {},
  createdAt: at ?? DateTime.now(),
);

Widget _wrap(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('sv'),
    home: Scaffold(body: child),
  );
}

_FakeFriendsService _friendsWithGroup({
  required String me,
  required List<String> memberIds,
  List<String>? friendIds,
  Set<String> hidden = const {},
}) {
  return _FakeFriendsService(
    myId: me,
    categories: [
      FriendCategory(
        id: 'g1',
        name: 'Familjen',
        ownerId: me,
        friendUserIds: memberIds,
        createdAt: DateTime(2026, 1, 1),
      ),
    ],
    friends: (friendIds ?? memberIds)
        .map((id) => _profile(id, isHidden: hidden.contains(id)))
        .toList(),
  );
}

void main() {
  group('GroupActivityFeed', () {
    testWidgets('empty state → SizedBox.shrink (no feed rendered)', (
      tester,
    ) async {
      final repo = _FakeActivityRepo(const []);
      final friends = _friendsWithGroup(me: 'me', memberIds: ['erik']);

      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: friends,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // No activity, nothing renders.
      expect(
        find.descendant(
          of: find.byType(GroupActivityFeed),
          matching: find.byType(Container),
        ),
        findsNothing,
      );
    });

    // One member the rules will not let the reader see refuses the whole query.
    testWidgets('asks for activity from the friends in the group only', (
      tester,
    ) async {
      final repo = _FakeActivityRepo(const []);
      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: _friendsWithGroup(
              me: 'me',
              memberIds: ['me', 'erik', 'okand'],
              friendIds: ['erik', 'sara'],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(repo.askedFor, ['erik']);
      expect(repo.askedLimit, 5, reason: 'the feed shows five rows');
    });

    testWidgets('a friend a moderator has hidden is not asked about', (
      tester,
    ) async {
      final repo = _FakeActivityRepo(const []);
      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: _friendsWithGroup(
              me: 'me',
              memberIds: ['erik', 'sara'],
              hidden: {'erik'},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(repo.askedFor, ['sara']);
    });

    testWidgets('published recipes name the number and list at most three', (
      tester,
    ) async {
      Map<String, dynamic> recipes(int n) => {
        'recipes': [
          for (var i = 0; i < n; i++) {'id': 'r$i', 'title': 'Rätt $i'},
        ],
      };
      final repo = _FakeActivityRepo([
        _activity(
          id: 'p1',
          actor: 'erik',
          type: ActivityEventType.published,
          extra: recipes(1),
        ),
        _activity(
          id: 'p2',
          actor: 'sara',
          type: ActivityEventType.published,
          extra: recipes(12),
        ),
      ]);
      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: _friendsWithGroup(
              me: 'me',
              memberIds: ['erik', 'sara'],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Erik har publicerat ett nytt recept'), findsOneWidget);
      expect(find.text('Sara har publicerat 12 nya recept'), findsOneWidget);
      // One from Erik, three of Sara's twelve, and "Visa alla" for her.
      expect(find.byType(RecipeThumbnail), findsNWidgets(4));
      expect(find.text('Visa alla'), findsOneWidget);
    });

    testWidgets('a group without friends reads no activity', (tester) async {
      final repo = _FakeActivityRepo(const []);
      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: _friendsWithGroup(
              me: 'me',
              memberIds: ['okand'],
              friendIds: const [],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(repo.fetchCount, 0);
    });

    testWidgets('shows the five newest events, newest first', (tester) async {
      final now = DateTime.now();
      final repo = _FakeActivityRepo([
        for (final i in [3, 0, 5, 1, 4, 2])
          _activity(
            id: 'a$i',
            actor: 'erik',
            type: ActivityEventType.startedCooking,
            recipeTitle: 'rätt $i',
            at: now.subtract(Duration(minutes: i)),
          ),
      ]);
      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: _friendsWithGroup(me: 'me', memberIds: ['erik']),
          ),
        ),
      );
      await tester.pump();

      final lines = [
        for (final t in tester.widgetList<Text>(find.textContaining('rätt')))
          t.data,
      ];
      expect(lines, [
        for (var i = 0; i < 5; i++) 'Erik började laga rätt $i',
      ]);
    });

    testWidgets('a cooked and a shared recipe name the friend and the recipe', (
      tester,
    ) async {
      final now = DateTime.now();
      final repo = _FakeActivityRepo([
        _activity(id: 'a1', actor: 'erik', type: ActivityEventType.cooked),
        _activity(
          id: 'a2',
          actor: 'erik',
          type: ActivityEventType.shared,
          recipeTitle: 'Fisksoppa',
          at: now.subtract(const Duration(minutes: 1)),
        ),
      ]);
      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: _friendsWithGroup(me: 'me', memberIds: ['erik']),
          ),
        ),
      );
      await tester.pump();

      final l10n = await AppLocalizations.delegate.load(const Locale('sv'));
      expect(
        find.text('Erik ${l10n.feedActionCooked} Kycklinggryta'),
        findsOneWidget,
      );
      expect(
        find.text('Erik ${l10n.feedActionShared} Fisksoppa'),
        findsOneWidget,
      );
    });

    testWidgets('addedIngredient activity renders Swedish copy', (
      tester,
    ) async {
      final now = DateTime.now();
      final repo = _FakeActivityRepo([
        _activity(
          id: 'a1',
          actor: 'sara',
          type: ActivityEventType.addedIngredient,
          extra: const {'ingredient': 'smör'},
          at: now,
        ),
      ]);
      final friends = _friendsWithGroup(me: 'me', memberIds: ['sara']);

      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: friends,
          ),
        ),
      );

      // Let the initial activity fetch resolve.
      await tester.pump();
      await tester.pump();

      expect(find.text('Sara lade till smör'), findsOneWidget);
    });

    // BUT-764: regression guard for the BUT-629 lifecycle pause/resume.
    // Without this, a refactor that breaks the lifecycle wiring would
    // silently re-introduce the ~30 fetches/hr cost on backgrounded phones.
    testWidgets('pauses activity polling while app backgrounded', (
      tester,
    ) async {
      final now = DateTime.now();
      final repo = _FakeActivityRepo([
        _activity(
          id: 'a1',
          actor: 'erik',
          type: ActivityEventType.startedCooking,
          at: now,
        ),
      ]);
      final friends = _friendsWithGroup(me: 'me', memberIds: ['erik']);

      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: friends,
          ),
        ),
      );

      // Init fetch has been scheduled — pump twice to flush the microtask.
      await tester.pump();
      await tester.pump();
      expect(repo.fetchCount, 1, reason: 'one fetch on init');

      // App goes background. The 2-min Timer.periodic should be cancelled.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      // Advance well past the 2-min refresh interval. With the timer
      // cancelled, no additional fetch should fire.
      await tester.pump(const Duration(minutes: 5));
      expect(repo.fetchCount, 1, reason: 'no fetch while backgrounded');

      // App returns to foreground. didChangeAppLifecycleState should fire
      // an immediate refresh + restart the periodic timer.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(
        repo.fetchCount,
        2,
        reason: 'one immediate fetch on resume (no stale data)',
      );

      // Advance one full refresh interval — the resumed periodic timer
      // should fire one more fetch.
      await tester.pump(const Duration(minutes: 2));
      expect(
        repo.fetchCount,
        greaterThanOrEqualTo(3),
        reason: 'periodic timer resumed after foreground',
      );

      // Tear down cleanly so the periodic timer doesn't leak into the
      // next test (and to avoid the "Timer is still pending" tester error).
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
    });

    testWidgets('startedCooking activity renders Swedish copy', (tester) async {
      final now = DateTime.now();
      final repo = _FakeActivityRepo([
        _activity(
          id: 'a1',
          actor: 'erik',
          type: ActivityEventType.startedCooking,
          recipeTitle: 'köttbullar',
          at: now,
        ),
      ]);
      final friends = _friendsWithGroup(me: 'me', memberIds: ['erik']);

      await tester.pumpWidget(
        _wrap(
          GroupActivityFeed(
            groupId: 'g1',
            activityRepository: repo,
            friendsService: friends,
          ),
        ),
      );

      await tester.pump();
      await tester.pump();

      expect(find.text('Erik började laga köttbullar'), findsOneWidget);
    });
  });
}
