/// Unit tests for UnifiedFriendsService and its sub-modules
///
/// The UnifiedFriendsService facade cannot be constructed in unit tests because
/// its constructor creates FirebaseFriendsRepository (which needs real Firebase).
/// Instead we test:
/// 1. FriendsFirebaseSyncOperations — friend request / relationship Firebase sync
/// 2. MockUnifiedFriendsService — verifies the mock matches the production API
///    (state management, feature interface access, internal operations)
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/friend_request.dart';
import 'package:butlery/services/unified/friends/friends_firebase_sync.dart';
import 'package:butlery/services/unified/types/service_states.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  // -----------------------------------------------------------------------
  // Part 1: MockUnifiedFriendsService — verifies mock exposes production API
  // -----------------------------------------------------------------------
  group('MockUnifiedFriendsService API contract', () {
    late MockUnifiedFriendsService mock;

    setUp(() {
      mock = MockUnifiedFriendsService();
    });

    tearDown(() {
      mock.dispose();
    });

    test('defaults to empty state', () {
      mock.setFriendsState();
      expect(mock.friends, isEmpty);
      expect(mock.incomingRequests, isEmpty);
      expect(mock.outgoingRequests, isEmpty);
      expect(mock.blockedUsers, isEmpty);
      expect(mock.isInitialized, isFalse);
      expect(mock.isLoading, isFalse);
      expect(mock.error, isNull);
      expect(mock.hasError, isFalse);
    });

    test('setFriendsState configures friends list', () {
      final friend = UserProfile(
        uid: 'f1',
        displayName: 'Friend 1',
        email: 'f1@example.com',
        joinedAt: DateTime.now(),
        lastActiveAt: DateTime.now(),
      );
      mock.setFriendsState(friends: [friend], isInitialized: true);

      expect(mock.friends.length, 1);
      expect(mock.friends.first.uid, 'f1');
      expect(mock.isInitialized, isTrue);
    });

    test('setFriendsState configures requests', () {
      final incoming = FriendRequest(
        id: 'r1',
        fromUserId: 'sender',
        toUserId: 'me',
        sentAt: DateTime.now(),
        status: FriendRequestStatus.pending,
      );
      final outgoing = FriendRequest(
        id: 'r2',
        fromUserId: 'me',
        toUserId: 'target',
        sentAt: DateTime.now(),
        status: FriendRequestStatus.pending,
      );
      mock.setFriendsState(
        incomingRequests: [incoming],
        outgoingRequests: [outgoing],
      );

      expect(mock.incomingRequests.length, 1);
      expect(mock.outgoingRequests.length, 1);
    });

    test('setFriendsState configures blocked users', () {
      mock.setFriendsState(blockedUsers: {'blocked-1', 'blocked-2'});

      expect(mock.blockedUsers, contains('blocked-1'));
      expect(mock.blockedUsers, contains('blocked-2'));
      expect(mock.blockedUsers.length, 2);
    });

    test('setFriendsState configures error state', () {
      mock.setFriendsState(error: 'Network error');

      expect(mock.hasError, isTrue);
      expect(mock.error, 'Network error');
    });

    test('stateStream emits state', () async {
      mock.setFriendsState(isInitialized: true);

      // stateStream should be a valid stream
      expect(mock.stateStream, isA<Stream<FriendsServiceState>>());
    });

    test('loading state can be configured', () {
      mock.setFriendsState(isLoading: true);
      expect(mock.isLoading, isTrue);
    });
  });

  // -----------------------------------------------------------------------
  // Part 3: FriendsFirebaseSyncOperations — sync logic with FakeFirestore
  // -----------------------------------------------------------------------
  group('Friend Request Firebase Sync', () {
    late FakeFirebaseFirestore fakeFirestore;
    late FriendsFirebaseSyncOperations syncOps;

    setUp(() {
      fakeFirestore = FakeFirebaseFirestore();
      syncOps = FriendsFirebaseSyncOperations(
        firestore: fakeFirestore,
        getCurrentUserId: () => 'test-user-id',
      );
    });

    test('should sync friend request to Firebase', () async {
      final request = FriendRequest(
        id: 'req-123',
        fromUserId: 'test-user-id',
        toUserId: 'target-user',
        message: 'Let\'s be friends!',
        sentAt: DateTime.now(),
        status: FriendRequestStatus.pending,
      );

      await syncOps.syncFriendRequestToFirebase(request);

      final requests = await fakeFirestore
          .collection('social_requests')
          .where('fromUserId', isEqualTo: 'test-user-id')
          .get();

      expect(requests.docs.length, equals(1));
      final data = requests.docs.first.data();
      expect(data['toUserId'], equals('target-user'));
      expect(data['message'], equals('Let\'s be friends!'));
      expect(data['type'], equals('friend'));
      expect(data['status'], equals('pending'));
    });

    test(
      'the request is stamped, keyed on its own id',
      () async {
        final request = FriendRequest(
          id: 'req-stamp',
          fromUserId: 'sender-uid',
          toUserId: 'target-user',
          sentAt: DateTime.utc(2026, 9, 1),
          status: FriendRequestStatus.pending,
        );

        await syncOps.syncFriendRequestToFirebase(request);

        final requests = await fakeFirestore
            .collection(FirestoreCollections.socialRequests)
            .get();
        expect(requests.docs, hasLength(1));
        final requestDocId = requests.docs.single.id;

        final stamp = await fakeFirestore
            .collection(FirestoreCollections.users)
            .doc('sender-uid')
            .collection(FirestoreCollections.userRateLimits)
            .doc('social_requests')
            .get();
        expect(stamp.exists, isTrue, reason: 'the sender must be stamped');
        expect(stamp.data()!.keys.toSet(), {
          'lastWrite',
          'expireAt',
          'lastDocId',
        });
        expect(stamp.data()!['lastDocId'], requestDocId);
      },
    );

    test('should update friend request status to accepted', () async {
      final request = FriendRequest(
        id: 'req-456',
        fromUserId: 'sender',
        toUserId: 'test-user-id',
        sentAt: DateTime.now(),
        status: FriendRequestStatus.pending,
      );

      await fakeFirestore.collection('social_requests').add({
        'type': 'friend',
        'fromUserId': request.fromUserId,
        'toUserId': request.toUserId,
        'status': 'pending',
        'sentAt': request.sentAt,
      });

      final acceptedRequest = request.copyWith(
        status: FriendRequestStatus.accepted,
        respondedAt: DateTime.now(),
      );

      await syncOps.updateFriendRequestStatus(acceptedRequest);

      final requests = await fakeFirestore
          .collection('social_requests')
          .where('fromUserId', isEqualTo: 'sender')
          .get();

      expect(requests.docs.first.data()['status'], equals('accepted'));
    });

    test('should delete cancelled friend request', () async {
      final request = FriendRequest(
        id: 'req-cancel',
        fromUserId: 'test-user-id',
        toUserId: 'other-user',
        sentAt: DateTime.now(),
        status: FriendRequestStatus.pending,
      );

      await fakeFirestore.collection('social_requests').add({
        'type': 'friend',
        'fromUserId': request.fromUserId,
        'toUserId': request.toUserId,
        'status': 'pending',
        'sentAt': request.sentAt,
      });

      final cancelledRequest = request.copyWith(
        status: FriendRequestStatus.cancelled,
      );

      await syncOps.updateFriendRequestStatus(cancelledRequest);

      final requests = await fakeFirestore
          .collection('social_requests')
          .where('fromUserId', isEqualTo: 'test-user-id')
          .get();

      expect(requests.docs, isEmpty);
    });
  });

  group('Answering one request leaves the others between the two alone', () {
    late FakeFirebaseFirestore fakeFirestore;
    late FriendsFirebaseSyncOperations syncOps;

    setUp(() async {
      fakeFirestore = FakeFirebaseFirestore();
      syncOps = FriendsFirebaseSyncOperations(
        firestore: fakeFirestore,
        getCurrentUserId: () => 'me',
      );
      final requests = fakeFirestore.collection('social_requests');
      for (final (id, type, status) in [
        ('a-old', 'friend', 'accepted'),
        ('b-group', 'groupInvitation', 'pending'),
        ('c-new', 'friend', 'pending'),
        ('d-duplicate', 'friend', 'pending'),
      ]) {
        await requests.doc(id).set({
          'type': type,
          'fromUserId': 'sender',
          'toUserId': 'me',
          'status': status,
        });
      }
    });

    FriendRequest answered(FriendRequestStatus status) => FriendRequest(
      id: 'c-new',
      fromUserId: 'sender',
      toUserId: 'me',
      sentAt: DateTime.utc(2026, 12, 22),
      status: status,
    );

    Future<Map<String, Object?>> statuses() async => {
      for (final doc
          in (await fakeFirestore.collection('social_requests').get()).docs)
        doc.id: doc.data()['status'],
    };

    test('a rejection reaches every unanswered friend request', () async {
      await syncOps.updateFriendRequestStatus(
        answered(FriendRequestStatus.rejected),
      );

      expect(await statuses(), {
        'a-old': 'accepted',
        'b-group': 'pending',
        'c-new': 'rejected',
        'd-duplicate': 'rejected',
      });
    });

    test('a cancel deletes every unanswered friend request only', () async {
      await syncOps.updateFriendRequestStatus(
        answered(FriendRequestStatus.cancelled),
      );

      expect(await statuses(), {'a-old': 'accepted', 'b-group': 'pending'});
    });
  });

  group('Friend Relationship Firebase Sync', () {
    late FakeFirebaseFirestore fakeFirestore;
    late FriendsFirebaseSyncOperations syncOps;

    setUp(() {
      fakeFirestore = FakeFirebaseFirestore();
      syncOps = FriendsFirebaseSyncOperations(
        firestore: fakeFirestore,
        getCurrentUserId: () => 'test-user-id',
      );
    });

    test('should sync friend to Firebase with mutual relationship', () async {
      final friend = UserProfile(
        uid: 'friend-789',
        displayName: 'My Friend',
        email: 'friend@example.com',
        joinedAt: DateTime.now(),
        lastActiveAt: DateTime.now(),
      );

      await syncOps.syncFriendToFirebase(friend);

      final userFriend = await fakeFirestore
          .collection('users')
          .doc('test-user-id')
          .collection('friends')
          .doc('friend-789')
          .get();

      expect(userFriend.exists, isTrue);
      expect(userFriend.data()?['displayName'], equals('My Friend'));
      expect(userFriend.data()?['displayNameLower'], equals('my friend'));

      final reverseFriend = await fakeFirestore
          .collection('users')
          .doc('friend-789')
          .collection('friends')
          .doc('test-user-id')
          .get();

      expect(reverseFriend.exists, isTrue);
    });

    test('should remove friend from Firebase bidirectionally', () async {
      const friendId = 'friend-to-remove';

      await fakeFirestore
          .collection('users')
          .doc('test-user-id')
          .collection('friends')
          .doc(friendId)
          .set({'friendSince': Timestamp.now()});

      await fakeFirestore
          .collection('users')
          .doc(friendId)
          .collection('friends')
          .doc('test-user-id')
          .set({'friendSince': Timestamp.now()});

      await syncOps.removeFriendFromFirebase(friendId);

      final userFriend = await fakeFirestore
          .collection('users')
          .doc('test-user-id')
          .collection('friends')
          .doc(friendId)
          .get();
      expect(userFriend.exists, isFalse);

      final reverseFriend = await fakeFirestore
          .collection('users')
          .doc(friendId)
          .collection('friends')
          .doc('test-user-id')
          .get();
      expect(reverseFriend.exists, isFalse);
    });

    test('should not sync when user is not authenticated', () async {
      final noAuthSyncOps = FriendsFirebaseSyncOperations(
        firestore: fakeFirestore,
        getCurrentUserId: () => null,
      );

      final friend = UserProfile(
        uid: 'friend-no-auth',
        displayName: 'No Auth Friend',
        email: 'noauth@example.com',
        joinedAt: DateTime.now(),
        lastActiveAt: DateTime.now(),
      );

      await noAuthSyncOps.syncFriendToFirebase(friend);

      final result = await fakeFirestore
          .collection('users')
          .doc('friend-no-auth')
          .collection('friends')
          .get();

      expect(result.docs, isEmpty);
    });
  });
}
