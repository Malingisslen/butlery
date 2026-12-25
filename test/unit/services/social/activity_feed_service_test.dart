/// Unit tests for [ActivityFeedService] — privacy enforcement (BUT-906).
///
/// The load-bearing contract: `emitEvent` must NOT write an event when the
/// current user has opted out of broadcasting (`shareActivityToFeed == false`),
/// and MUST still write when they're opted in OR when the profile is null
/// (default-broadcast preserved for accounts that predate the field). A
/// regression here silently broadcasts a user who explicitly opted out — a
/// privacy leak no other test would catch.
///
/// Strategy: the service gets `PermissionService`, `UserService` and
/// `FriendsRepository` through its constructor, with ids that differ from the
/// locator's defaults, so a service that went back to looking them up there
/// would write for the wrong user and these tests would fail.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/social/activity_event.dart';
import 'package:butlery/models/profile_lookup.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/activity_event_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/friends_repository.dart';
import 'package:butlery/services/social/activity_feed_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';

import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

/// Records `addEvent` writes without sending. Tests assert against
/// [addedEvents]; we never `when(...)` it, so [Fake] (raises on anything
/// unimplemented) is more honest than a Mock that auto-stubs to null.
class _RecordingActivityRepo extends Fake implements ActivityEventRepository {
  final List<ActivityEvent> addedEvents = [];

  List<String>? fetchedForFriendIds;
  final List<DateTime?> askedBefore = [];

  /// Answered in order; an empty page when they run out.
  List<ActivityEventPage> pages = [];

  @override
  Future<void> addEvent(ActivityEvent event) async {
    addedEvents.add(event);
  }

  @override
  Future<ActivityEventPage> fetchFriendActivity({
    required List<String> friendIds,
    int limit = 20,
    DateTime? before,
  }) async {
    fetchedForFriendIds = friendIds;
    askedBefore.add(before);
    return pages.isEmpty ? ActivityEventPage.empty : pages.removeAt(0);
  }
}

class _FriendsRepo extends Fake implements FriendsRepository {
  _FriendsRepo(this.friendIds);

  final List<String> friendIds;
  String? askedFor;

  @override
  Future<List<String>> fetchFriendIds(String userId) async {
    askedFor = userId;
    return friendIds;
  }
}

class _FriendsInMemory extends Fake implements FriendsReader {
  _FriendsInMemory(this.friends);

  @override
  final List<UserProfile> friends;
}

UserProfile _friend(String uid, {bool isHidden = false}) => UserProfile(
  uid: uid,
  displayName: uid,
  email: '$uid@butlery.test',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 6, 1),
  isHidden: isHidden,
);

ActivityEvent _by(String actorId) => ActivityEvent(
  id: 'e-$actorId',
  actorId: actorId,
  actorDisplayName: actorId,
  type: ActivityEventType.published,
  recipeId: 'r',
  recipeTitle: 'Soppa',
);

UserProfile _profile({
  required bool shareActivityToFeed,
  Map<String, bool> activityFeedEventTypes = const {},
  bool hasSeenActivityFeedHint = false,
}) => UserProfile(
  uid: 'actor-1',
  displayName: 'Anna Andersson',
  email: 'anna@butlery.test',
  joinedAt: DateTime(2026, 1, 1),
  lastActiveAt: DateTime(2026, 6, 1),
  shareActivityToFeed: shareActivityToFeed,
  activityFeedEventTypes: activityFeedEventTypes,
  hasSeenActivityFeedHint: hasSeenActivityFeedHint,
);

void main() {
  late _RecordingActivityRepo repo;
  late _CountingUserService userService;
  late FakePermissionService permissionService;
  late ActivityFeedService service;
  late _FriendsRepo friends;
  late _FriendsInMemory inMemory;

  ActivityFeedService makeService(ActivityEventRepository events) =>
      ActivityFeedService(
        repository: events,
        getPermissionService: () => permissionService,
        getUserService: () => userService,
        getFriendsRepository: () => friends,
        getFriends: () => inMemory,
      );

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());

    repo = _RecordingActivityRepo();
    friends = _FriendsRepo(['friend-1', 'friend-2']);
    inMemory = _FriendsInMemory([_friend('friend-1'), _friend('friend-2')]);
    // BaseService's signed-in preflight is the one lookup that stays.
    TestServiceLocator.registerMock<AuthRepository>(
      FakeAuthRepository()..setAuthState(userId: 'actor-1'),
    );
    userService = _CountingUserService();
    permissionService = FakePermissionService();
    permissionService.setPermissionState(currentUserId: 'actor-1');

    // BUT-1220: emitEvent persists the one-time hint flag on first broadcast.
    when(() => userService.markActivityFeedHintSeen()).thenAnswer((_) async {});

    service = makeService(repo);
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  group('cooked rows (BUT-2647)', () {
    final cookedAt = DateTime(2026, 12, 22, 18, 30);
    late _RuleFaithfulRepo rows;

    Recipe recipe({
      String createdBy = 'actor-1',
      List<String> imageUrls = const ['https://recept.example/soppa.jpg'],
    }) => RecipeFactory.build(
      id: 'r1',
      title: 'Soppa',
      createdBy: createdBy,
      imageUrls: imageUrls,
    );

    Future<void> photo({DateTime? at}) => service.emitCookedPhotos(
      recipeId: 'r1',
      recipeTitle: 'Soppa',
      cookedAt: at ?? cookedAt.add(const Duration(minutes: 5)),
      photoUrls: const ['p1', 'p2'],
      caption: 'Mums',
    );

    setUp(() {
      rows = _RuleFaithfulRepo();
      service = makeService(rows);
      when(
        () => userService.currentUserProfile,
      ).thenReturn(_profile(shareActivityToFeed: true));
    });

    test('a cook carries the title and the own picture, never a rating or a '
        'note', () async {
      final rated = recipe().copyWith(rating: 5.0);
      expect(await service.emitCooked(rated, cookedAt: cookedAt), isTrue);

      final row = rows.stored.values.single;
      expect(row.type, ActivityEventType.cooked);
      expect(row.recipeTitle, 'Soppa');
      expect(row.createdAt, cookedAt);
      expect(row.toFirestore().keys.toSet(), {
        'actorId',
        'actorDisplayName',
        'type',
        'recipeId',
        'recipeTitle',
        'extraData',
        'createdAt',
      });
      expect(row.extraData, {
        'recipeImageUrl': 'https://recept.example/soppa.jpg',
      });
    });

    test("someone else's recipe goes out without its picture", () async {
      await service.emitCooked(recipe(createdBy: 'other'), cookedAt: cookedAt);
      expect(rows.stored.values.single.extraData, isEmpty);
    });

    test('a photo after the mark lands on the same row', () async {
      await service.emitCooked(recipe(), cookedAt: cookedAt);
      await photo();

      final row = rows.stored.values.single;
      expect(row.createdAt, cookedAt);
      expect(row.photoUrls, ['p1', 'p2']);
      expect(row.caption, 'Mums');
    });

    test('a mark after the photo makes no second row and keeps the photo, and '
        'answers false', () async {
      await photo();
      final wrote = await service.emitCooked(
        recipe(),
        cookedAt: cookedAt.add(const Duration(hours: 1)),
      );

      expect(wrote, isFalse);
      expect(rows.stored.values.single.photoUrls, ['p1', 'p2']);
    });

    test('the next day is a new row', () async {
      await service.emitCooked(recipe(), cookedAt: cookedAt);
      await service.emitCooked(
        recipe(),
        cookedAt: cookedAt.add(const Duration(days: 1)),
      );
      expect(rows.stored, hasLength(2));
    });

    test('Ångra removes the row, photo included, also when the feed has been '
        'turned off since', () async {
      await service.emitCooked(recipe(), cookedAt: cookedAt);
      await photo();
      when(
        () => userService.currentUserProfile,
      ).thenReturn(_profile(shareActivityToFeed: false));

      await service.retractCooked('r1', cookedAt: cookedAt);
      expect(rows.stored, isEmpty);
    });

    for (final (name, profile) in [
      ('the feed', _profile(shareActivityToFeed: false)),
      (
        'cooked rows',
        _profile(
          shareActivityToFeed: true,
          activityFeedEventTypes: const {'cooked': false},
        ),
      ),
    ]) {
      test(
        'a user who turned off $name sends neither cook nor photo',
        () async {
          when(() => userService.currentUserProfile).thenReturn(profile);
          expect(
            await service.emitCooked(recipe(), cookedAt: cookedAt),
            isFalse,
          );
          await photo();
          expect(rows.stored, isEmpty);
        },
      );
    }
  });

  group('emitEvent privacy enforcement (BUT-906)', () {
    test(
      'opted-out user (shareActivityToFeed == false) is NOT broadcast',
      () async {
        when(
          () => userService.currentUserProfile,
        ).thenReturn(_profile(shareActivityToFeed: false));

        await service.emitEvent(
          ActivityEventType.cooked,
          'recipe-1',
          'Köttbullar',
        );

        expect(
          repo.addedEvents,
          isEmpty,
          reason:
              'opt-out must suppress the feed write — broadcasting an '
              'event for a user who disabled it is a privacy leak',
        );
      },
    );

    test('opted-in user (shareActivityToFeed == true) IS broadcast', () async {
      when(
        () => userService.currentUserProfile,
      ).thenReturn(_profile(shareActivityToFeed: true));

      await service.emitEvent(
        ActivityEventType.cooked,
        'recipe-1',
        'Köttbullar',
      );

      expect(
        repo.addedEvents,
        hasLength(1),
        reason: 'opt-in is the default broadcasting behaviour',
      );
      final event = repo.addedEvents.single;
      expect(event.actorId, equals('actor-1'));
      expect(event.recipeId, equals('recipe-1'));
      expect(event.recipeTitle, equals('Köttbullar'));
      expect(event.type, equals(ActivityEventType.cooked));
    });

    test(
      'null profile (pre-field account) IS broadcast — default preserved',
      () async {
        // Accounts created before the field, or a profile not yet loaded,
        // must keep the previous broadcasting behaviour. The opt-out check is
        // `== false`, so null falls through to the emit.
        when(() => userService.currentUserProfile).thenReturn(null);

        await service.emitEvent(
          ActivityEventType.shared,
          'recipe-2',
          'Pannkakor',
        );

        expect(
          repo.addedEvents,
          hasLength(1),
          reason:
              'a null profile must not be treated as an opt-out — that '
              'would silently mute every legacy/unloaded account',
        );
      },
    );

    test('unauthenticated user is not broadcast (no actor)', () async {
      // Guards that the opt-out short-circuit did not accidentally move the
      // auth gate; an event with no actor must never be written.
      permissionService.setPermissionState(currentUserId: null);
      when(
        () => userService.currentUserProfile,
      ).thenReturn(_profile(shareActivityToFeed: true));

      await service.emitEvent(
        ActivityEventType.cooked,
        'recipe-3',
        'Lasagne',
      );

      expect(
        repo.addedEvents,
        isEmpty,
        reason: 'no current user id → no event, regardless of opt-in',
      );
    });

    test('repository failure is swallowed — emit never throws', () async {
      // emitEvent is fire-and-forget and documents "never throws"; a failing
      // write must degrade to a logged warning, not surface to the caller.
      final throwingService = makeService(_ThrowingActivityRepo());
      when(
        () => userService.currentUserProfile,
      ).thenReturn(_profile(shareActivityToFeed: true));

      await expectLater(
        throwingService.emitEvent(
          ActivityEventType.cooked,
          'recipe-4',
          'Risgrynsgröt',
        ),
        completes,
      );
    });
  });

  group('fetchFeed', () {
    test('reads the injected friends list for the injected user', () async {
      await service.fetchFeed();

      expect(friends.askedFor, 'actor-1');
      expect(repo.fetchedForFriendIds, ['friend-1', 'friend-2']);
    });

    test('a friend a moderator has hidden is not asked about, and nobody in '
        'memory is looked up', () async {
      inMemory = _FriendsInMemory([
        _friend('friend-1', isHidden: true),
        _friend('friend-2'),
      ]);
      repo.pages = [
        ActivityEventPage(events: [_by('friend-2')]),
      ];

      final page = await service.fetchFeed();

      expect(repo.fetchedForFriendIds, ['friend-2']);
      expect(page.events, hasLength(1));
      expect(userService.batchLookups, 0);
    });

    test('nothing is read when every friend is hidden', () async {
      inMemory = _FriendsInMemory([
        _friend('friend-1', isHidden: true),
        _friend('friend-2', isHidden: true),
      ]);

      expect((await service.fetchFeed()).events, isEmpty);
      expect(repo.fetchedForFriendIds, isNull);
    });

    test('before the friends have loaded, hidden people are found by '
        'profile, one lookup for the page', () async {
      inMemory = _FriendsInMemory(const []);
      userService.setUserState(
        users: {
          'friend-1': _friend('friend-1', isHidden: true),
          'friend-2': _friend('friend-2'),
        },
      );
      repo.pages = [
        ActivityEventPage(
          events: [_by('friend-1'), _by('friend-2')],
          hasMore: true,
          nextBefore: DateTime(2026, 5, 1),
        ),
      ];

      final page = await service.fetchFeed();

      expect(page.events.single.actorId, 'friend-2');
      expect(page.hasMore, isTrue);
      expect(page.nextBefore, DateTime(2026, 5, 1));
      expect(userService.batchLookups, 1);
    });

    test('a profile that cannot be read keeps its rows', () async {
      inMemory = _FriendsInMemory(const []);
      userService.setUserState(unavailableIds: {'friend-1'});
      repo.pages = [
        ActivityEventPage(events: [_by('friend-1')]),
      ];

      expect((await service.fetchFeed()).events, hasLength(1));
    });

    test('a page with nothing to show is followed by the next one', () async {
      repo.pages = [
        ActivityEventPage(
          events: const [],
          hasMore: true,
          nextBefore: DateTime(2026, 5, 1),
        ),
        ActivityEventPage(events: [_by('friend-1')]),
      ];

      final page = await service.fetchFeed();

      expect(page.events, hasLength(1));
      expect(repo.askedBefore, [null, DateTime(2026, 5, 1)]);
    });

    test('but not without end', () async {
      repo.pages = [
        for (var i = 1; i < 10; i++)
          ActivityEventPage(
            events: const [],
            hasMore: true,
            nextBefore: DateTime(2026, 5, 28 - i),
          ),
      ];

      final page = await service.fetchFeed();

      expect(repo.askedBefore, hasLength(3));
      expect(page.hasMore, isTrue);
      expect(page.nextBefore, DateTime(2026, 5, 25));
    });

    test('a failed read is thrown, not answered with an empty feed', () async {
      final failing = makeService(_ThrowingActivityRepo());

      await expectLater(failing.fetchFeed(), throwsStateError);
    });
  });

  group('per-event-type gating (BUT-1220)', () {
    test(
      'a type explicitly disabled is NOT broadcast even with master on',
      () async {
        when(() => userService.currentUserProfile).thenReturn(
          _profile(
            shareActivityToFeed: true,
            activityFeedEventTypes: {ActivityEventType.cooked.name: false},
          ),
        );

        await service.emitEvent(
          ActivityEventType.cooked,
          'recipe-1',
          'Köttbullar',
        );

        expect(
          repo.addedEvents,
          isEmpty,
          reason:
              'an explicit per-type opt-out must suppress that type even '
              'while the master toggle is on',
        );
      },
    );

    test(
      'a type absent from the map IS broadcast (absent = enabled)',
      () async {
        // Only `cooked` is disabled; `shared` is absent → must still broadcast.
        when(() => userService.currentUserProfile).thenReturn(
          _profile(
            shareActivityToFeed: true,
            activityFeedEventTypes: {ActivityEventType.cooked.name: false},
          ),
        );

        await service.emitEvent(
          ActivityEventType.shared,
          'recipe-2',
          'Pannkakor',
        );

        expect(
          repo.addedEvents,
          hasLength(1),
          reason: 'an event type with no map entry defaults to enabled',
        );
        expect(repo.addedEvents.single.type, equals(ActivityEventType.shared));
      },
    );

    test('master-off suppresses even a per-type-enabled event', () async {
      when(() => userService.currentUserProfile).thenReturn(
        _profile(
          shareActivityToFeed: false,
          activityFeedEventTypes: {ActivityEventType.cooked.name: true},
        ),
      );

      await service.emitEvent(
        ActivityEventType.cooked,
        'recipe-3',
        'Lasagne',
      );

      expect(
        repo.addedEvents,
        isEmpty,
        reason:
            'the master toggle overrides per-type opt-ins — off means '
            'nothing broadcasts',
      );
    });
  });

  group('one-time first-event hint (BUT-1220)', () {
    test(
      'first successful broadcast triggers the hint and persists the flag',
      () async {
        when(() => userService.currentUserProfile).thenReturn(
          _profile(shareActivityToFeed: true, hasSeenActivityFeedHint: false),
        );

        expect(service.firstEventHint.value, isFalse);

        await service.emitEvent(
          ActivityEventType.cooked,
          'recipe-1',
          'Köttbullar',
        );

        expect(
          service.firstEventHint.value,
          isTrue,
          reason: 'the in-session hint notifier fires on the first broadcast',
        );
        verify(() => userService.markActivityFeedHintSeen()).called(1);
      },
    );

    test('a user who already saw the hint does not re-trigger it', () async {
      when(() => userService.currentUserProfile).thenReturn(
        _profile(shareActivityToFeed: true, hasSeenActivityFeedHint: true),
      );

      await service.emitEvent(
        ActivityEventType.cooked,
        'recipe-1',
        'Köttbullar',
      );

      expect(
        service.firstEventHint.value,
        isFalse,
        reason: 'the durable flag suppresses the hint on subsequent runs',
      );
      verifyNever(() => userService.markActivityFeedHintSeen());
    });

    test(
      'a suppressed event (per-type off) does NOT trigger the hint',
      () async {
        when(() => userService.currentUserProfile).thenReturn(
          _profile(
            shareActivityToFeed: true,
            activityFeedEventTypes: {ActivityEventType.cooked.name: false},
            hasSeenActivityFeedHint: false,
          ),
        );

        await service.emitEvent(
          ActivityEventType.cooked,
          'recipe-1',
          'Köttbullar',
        );

        expect(
          service.firstEventHint.value,
          isFalse,
          reason:
              'the hint must only fire when an event was actually '
              'broadcast — a gated-out event is not a first broadcast',
        );
        verifyNever(() => userService.markActivityFeedHintSeen());
      },
    );
  });
}

class _ThrowingActivityRepo extends Fake implements ActivityEventRepository {
  @override
  Future<void> addEvent(ActivityEvent event) async {
    throw StateError('write failed');
  }

  @override
  Future<ActivityEventPage> fetchFriendActivity({
    required List<String> friendIds,
    int limit = 20,
    DateTime? before,
  }) async {
    throw StateError('read failed');
  }
}

class _CountingUserService extends MockUserService {
  int batchLookups = 0;

  @override
  Future<ProfileBatchLookup> getUserProfiles(List<String> userIds) {
    batchLookups++;
    return super.getUserProfiles(userIds);
  }
}

/// Answers as `firestore.rules` does for `activity_events`, run against the
/// emulator 2026-12-22: `createdAt` of a stored event cannot change, and an
/// event that is not there can be neither updated nor deleted.
class _RuleFaithfulRepo extends Fake implements ActivityEventRepository {
  final Map<String, ActivityEvent> stored = {};

  @override
  Future<void> addEvent(ActivityEvent event) async {
    final there = stored[event.id];
    if (there != null && there.createdAt != event.createdAt) {
      throw StateError('permission-denied');
    }
    stored[event.id] = event;
  }

  @override
  Future<bool> updateExtraData(ActivityEvent event) async {
    final there = stored[event.id];
    if (there == null) return false;
    stored[event.id] = ActivityEvent(
      id: there.id,
      actorId: there.actorId,
      actorDisplayName: there.actorDisplayName,
      type: there.type,
      recipeId: there.recipeId,
      recipeTitle: there.recipeTitle,
      extraData: event.extraData,
      createdAt: there.createdAt,
    );
    return true;
  }

  @override
  Future<void> removeEvent(String eventId) async {
    if (stored.remove(eventId) == null) throw StateError('permission-denied');
  }
}
