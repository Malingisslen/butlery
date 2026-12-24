/// A recipe invitation shares `social_requests` with friend requests, group
/// invitations and list invitations. While the feature is off it must show in
/// none of their views, whether a friend sent it or a group brought it.
library;

import 'dart:io';

import 'package:clock/clock.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/utils/timestamp_provider.dart';
import 'package:butlery/repositories/firebase/firebase_social_request_repository.dart';
import 'package:butlery/repositories/firebase/friends/incoming_invitations.dart';
import 'package:butlery/repositories/firebase/friends/list_invitation_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;

  Map<String, dynamic> row(String type, {String? from = 'anna'}) {
    final now = clock.now();
    return {
      'type': type,
      'fromUserId': ?from,
      'recipeOwnerId': 'anna',
      'toUserId': 'bob',
      'status': 'pending',
      'sentAt': now,
      'expiresAt': now.add(const Duration(days: 7)),
      'recipeId': 'r1',
      // As wide as a row can be, so only the type keeps it out.
      'groupId': 'g1',
      'listId': 'l1',
      'viaGroupId': 'g1',
    };
  }

  FirebaseSocialRequestRepository social(String uid) =>
      FirebaseSocialRequestRepository(
        firestore: firestore,
        authRepository: FakeAuthRepository()..setAuthState(userId: uid),
        timestampProvider: const TestTimestampProvider(),
      );
  ListInvitationRepository lists(String uid) => ListInvitationRepository(
    firestore: firestore,
    socialRequests: social(uid),
  );

  /// How many rows each reader behind a view answers with.
  Future<Map<String, int>> counts() async {
    final anna = social('anna');
    final bob = social('bob');
    final received = await bob.getFriendRequestStatistics('bob');
    final sent = await anna.getFriendRequestStatistics('anna');
    final groupsReceived = await bob.getInvitationStatistics('bob');
    final groupsSent = await anna.getInvitationStatistics('anna');
    return {
      'friend, received': (await bob.getIncomingFriendRequests()).length,
      'friend, sent': (await anna.getSentFriendRequests()).length,
      'friend, received live':
          (await bob.incomingFriendRequestsStream('bob').first).length,
      'friend, sent live':
          (await anna.sentFriendRequestsStream('anna').first).length,
      'friend, exists': await anna.friendRequestExists('anna', 'bob') ? 1 : 0,
      'friend, count received': received['incoming']!,
      'friend, count sent': sent['sent']!,
      'share request, exists':
          await anna.recipeShareRequestExists('anna', 'bob', 'r1') ? 1 : 0,
      'share request, waiting for the owner':
          (await bob.pendingRecipeShareRequestsFor('r1')).length,
      'group, received': (await bob.getReceivedInvitations()).length,
      'group, sent': (await anna.getSentInvitations()).length,
      'group, received live':
          (await bob.receivedInvitationsStream('bob').first).length,
      'group, sent live':
          (await anna.sentInvitationsStream('anna').first).length,
      'group, waiting': await anna.hasPendingInvitation('g1', 'bob') ? 1 : 0,
      'group, count received': groupsReceived['pendingReceived']!,
      'group, count sent': groupsSent['pendingSent']!,
      'list, received live': (await lists(
        'bob',
      ).receivedListInvitationsStream('bob').first).length,
      'list, sent live': (await lists(
        'anna',
      ).sentListInvitationsStream('anna', 'l1').first).length,
    };
  }

  setUp(() => firestore = FakeFirebaseFirestore());

  test(
    'no friend, group or list reader answers with a recipe invitation',
    () async {
      final requests = firestore.collection('social_requests');
      await requests.doc('ri_friend').set(row('recipeInvitation'));
      await requests.doc('ri_group').set(row('recipeInvitation', from: null));

      expect((await counts()).values.toSet(), {0});

      // The same readers do find a row of their own type.
      for (final type in [
        'friend',
        'groupInvitation',
        'listInvitation',
        'recipeShareRequest',
      ]) {
        await requests.doc(type).set(row(type));
      }
      expect((await counts()).values.toSet(), {1});
    },
  );

  test('nor does the list reader when it shares its listener with recipe '
      'invitations', () async {
    final requests = firestore.collection('social_requests');
    await requests.doc('ri_friend').set(row('recipeInvitation'));
    await requests.doc('li').set(row('listInvitation'));
    final shared = ListInvitationRepository(
      firestore: firestore,
      socialRequests: social('bob'),
      incoming: IncomingInvitations(
        firestore: firestore,
        recipeInvitationsOn: () => true,
      ),
    );

    final received = await shared.receivedListInvitationsStream('bob').first;

    expect(received.map((r) => r.id), ['li']);
  });

  // A new reader has to be put here, and in the test above when what it reads
  // reaches a view.
  test('the files that open social_requests are the ones checked', () {
    final opens = RegExp(
      r"FirestoreCollections\.socialRequests|'social_requests'",
    );
    final files = {
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (opens.hasMatch(file.readAsStringSync()))
            file.path.replaceAll(r'\', '/'),
    };

    expect(files, {
      'lib/core/constants/firestore_collections.dart',
      // Read above.
      'lib/repositories/firebase/firebase_social_request_repository.dart',
      'lib/repositories/firebase/friends/list_invitation_repository.dart',
      // Asks for `type == friend` before it writes.
      'lib/services/unified/friends/friends_firebase_sync.dart',
      // By the id of a row the friend readers above found.
      'lib/services/unified/operations/friends_management_operations.dart',
      // The Art. 15 export, which is to carry every type.
      'lib/repositories/firebase/firebase_data_export_repository.dart',
      // Read above, through the list invitations' reader.
      'lib/repositories/firebase/friends/incoming_invitations.dart',
      // Recipe invitations only: the ones sent, and one declined by its id.
      'lib/repositories/firebase/firebase_invited_recipe_repository.dart',
    });
  });
}
