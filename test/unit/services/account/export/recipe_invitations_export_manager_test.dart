/// Art. 15 coverage for recipe invitations: the real export repository over a
/// fake Firestore, so the path, the owner filter, the caps and what is left
/// out are each pinned.
library;

import 'dart:convert';

import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/services/account/export/recipe_invitations_export_manager.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';

class _ThrowingRepository extends Fake implements FirebaseDataExportRepository {
  @override
  Future<List<Map<String, dynamic>>> exportInvitedRecipes(
    String userId, {
    int maxDocuments = 200,
  }) => throw StateError('users/secret-uid/invited_recipes');

  @override
  Future<List<Map<String, dynamic>>> exportRecipeInvitationsSent(
    String userId, {
    int maxDocuments = 500,
  }) => throw StateError('recipe_invite_members/secret-uid');
}

void main() {
  const me = 'user-me';
  const anna = 'user-anna';
  final accepted = Timestamp.fromDate(DateTime.utc(2026, 12, 20));

  late FakeFirebaseFirestore firestore;
  late FirebaseDataExportRepository repository;
  late RecipeInvitationsExportManager manager;

  setUpAll(BaseUnitTest.setupUnit);

  setUp(() {
    firestore = FakeFirebaseFirestore();
    final auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: me),
        userId: me,
        isAuthenticated: true,
      );
    repository = FirebaseDataExportRepository(
      firestore: firestore,
      authRepository: auth,
    );
    manager = RecipeInvitationsExportManager(dataExportRepository: repository);
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  Future<void> invite(
    String holder,
    String recipeId, {
    String state = 'active',
  }) => firestore.doc('users/$holder/invited_recipes/${anna}_$recipeId').set({
    'ownerId': anna,
    'recipeId': recipeId,
    'ownerDisplayName': 'Anna',
    'state': state,
    'core': {
      'title': 'Lasagne',
      'ingredients': ['hemlig ingrediens'],
      'sourceUrl': 'https://example.com/hemlig',
    },
    'mine': {
      'isFavorite': true,
      'personalTags': [
        {'tagId': 't', 'name': 'Fredag'},
      ],
      'personalTagIds': ['t'],
      'cookCount': 2,
      'lastCookedAt': accepted,
    },
    'acceptedAt': accepted,
  });

  Future<void> sent(String owner, String recipeId) =>
      firestore.doc('recipe_invite_members/${owner}_$recipeId').set({
        'ownerId': owner,
        'recipeId': recipeId,
        'memberIds': [anna],
        'seats': {
          anna: {'since': accepted, 'viaGroupId': 'g1'},
        },
        'groupInvites': {
          'g1': {'count': 3, 'sentAt': accepted, 'expiresAt': accepted},
        },
      });

  test('a recipe I was invited to: title, who and my own additions, never '
      'its content', () async {
    await invite(me, 'r1');
    await invite('someone-else', 'r2');

    final section = await manager.exportInvitedRecipes(me);

    expect(section['total_count'], 1);
    final row = (section['invited_recipes'] as List).single as Map;
    expect(row['recipe_id'], 'r1');
    expect(row['title'], 'Lasagne');
    expect(row['owner_id'], anna);
    expect(row['owner_display_name'], 'Anna');
    expect(row['accepted_at'], contains('2026-12-20'));
    expect(row['paused'], isFalse);
    expect((row['your_additions'] as Map)['cookCount'], 2);
    expect(json.encode(section), isNot(contains('hemlig')));
    expect(section.containsKey('truncated'), isFalse);
  });

  test('an invitation to a recipe in its owner\'s trash says it is paused, '
      'and still not its content', () async {
    await invite(me, 'r1', state: 'trashed');

    final section = await manager.exportInvitedRecipes(me);

    final row = (section['invited_recipes'] as List).single as Map;
    expect(row['paused'], isTrue);
    expect(row['title'], 'Lasagne');
    expect(json.encode(section), isNot(contains('hemlig')));
  });

  test('those I sent: who said yes, and a group as a number', () async {
    await sent(me, 'r1');
    await sent('someone-else', 'r2');

    final section = await manager.exportInvitationsSent(me);

    expect(section['total_count'], 1);
    final row = (section['recipes'] as List).single as Map;
    expect(row['recipe_id'], 'r1');
    expect((row['invited'] as List).single, {
      'user_id': anna,
      'accepted_at': contains('2026-12-20'),
      'through_group_id': 'g1',
    });
    expect(row['group_invitations'], [
      {
        'group_id': 'g1',
        'people_reached': 3,
        'sent_at': isA<String>(),
        'expires_at': isA<String>(),
      },
    ]);
    json.encode(section);
  });

  test('a read past the cap says so', () async {
    for (var i = 0; i < 201; i++) {
      await invite(me, 'r$i');
    }
    for (var i = 0; i < 501; i++) {
      await sent(me, 'r$i');
    }

    final invited = await manager.exportInvitedRecipes(me);
    expect(invited['total_count'], 200);
    expect(invited['truncated'], isTrue);
    final members = await manager.exportInvitationsSent(me);
    expect(members['total_count'], 500);
    expect(members['truncated'], isTrue);
  });

  test('another person is refused', () async {
    await expectLater(
      () => repository.exportInvitedRecipes(anna),
      throwsA(anything),
    );
    await expectLater(
      () => repository.exportRecipeInvitationsSent(anna),
      throwsA(anything),
    );
  });

  test('a failed read is named without its path', () async {
    final failing = RecipeInvitationsExportManager(
      dataExportRepository: _ThrowingRepository(),
    );
    final invited = await failing.exportInvitedRecipes(me);
    expect(invited['error_code'], 'invited-recipes-export-failed');
    final members = await failing.exportInvitationsSent(me);
    expect(members['error_code'], 'recipe-invitations-sent-export-failed');
    expect(json.encode([invited, members]), isNot(contains('secret-uid')));
  });
}
