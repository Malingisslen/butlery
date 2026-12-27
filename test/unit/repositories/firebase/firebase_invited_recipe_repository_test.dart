/// The recipes others have invited the user to: what is listened to and when,
/// the three callables, the no, and writing one's own part.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
// fake_cloud_firestore throws through it and does not export it.
// ignore: depend_on_referenced_packages
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/timestamp_provider.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/repositories/firebase/firebase_invited_recipe_repository.dart';
import 'package:butlery/repositories/firebase/friends/incoming_invitations.dart';
import 'package:butlery/repositories/firebase/invited_mine_write.dart';
import 'package:butlery/repositories/firebase/invited_recipe_mapper.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

class _MockResult extends Mock
    implements HttpsCallableResult<Map<String, dynamic>> {}

class _MockFirestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockDoc extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _Flags extends Fake implements FeatureFlagService {
  bool on = true;

  @override
  bool isEnabled(String flag) => on;
}

const _copyPath = 'users/bob/invited_recipes/anna_r1';

Map<String, dynamic> _copy(
  String recipeId, {
  String state = 'active',
  int acceptedDay = 1,
}) => {
  'ownerId': 'anna',
  'recipeId': recipeId,
  'ownerDisplayName': 'Anna',
  'state': state,
  'acceptedAt': Timestamp.fromDate(DateTime.utc(2026, 12, acceptedDay)),
  'core': {'title': 'Recept $recipeId'},
  'mine': {
    'isFavorite': false,
    'personalTagIds': <String>[],
    'personalTags': <Map<String, dynamic>>[],
    'cookCount': 2,
    'lastCookedAt': null,
  },
};

void main() {
  late FakeFirebaseFirestore firestore;
  late _MockFunctions functions;
  late _MockCallable callable;
  late _Flags flags;

  setUpAll(() => registerFallbackValue(const GetOptions()));

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = _MockFunctions();
    callable = _MockCallable();
    flags = _Flags();
  });

  FirebaseInvitedRecipeRepository repo({
    FirebaseFirestore? store,
    bool complete = true,
  }) {
    final gate = RecipeInvitationsGate(
      featureFlags: () => flags,
      complete: complete,
    );
    return FirebaseInvitedRecipeRepository(
      firestore: store ?? firestore,
      authRepository: FakeAuthRepository()..setAuthState(userId: 'bob'),
      gate: gate,
      incoming: IncomingInvitations(
        firestore: store ?? firestore,
        recipeInvitationsOn: () => gate.isOn,
      ),
      timestampProvider: const TestTimestampProvider(),
      functions: functions,
    );
  }

  void callableReturns(String name, Map<String, dynamic> data) {
    final result = _MockResult();
    when(
      () => functions.httpsCallable(name, options: any(named: 'options')),
    ).thenReturn(callable);
    when(
      () => callable.call<Map<String, dynamic>>(any()),
    ).thenAnswer((_) async => result);
    when(() => result.data).thenReturn(data);
  }

  Object? sentInput() => verify(
    () => callable.call<Map<String, dynamic>>(captureAny()),
  ).captured.single;

  Matcher throwsUnavailable() => throwsA(isA<ResourceNotFoundException>());

  group('watchActive', () {
    test('active copies only, newest yes first, one broken left out', () async {
      final copies = firestore.collection('users/bob/invited_recipes');
      await copies.doc('anna_r1').set(_copy('r1'));
      await copies.doc('anna_r2').set(_copy('r2', acceptedDay: 5));
      await copies.doc('anna_r3').set(_copy('r3', state: 'trashed'));
      await copies.doc('anna_r4').set({..._copy('r4'), 'core': 'trasig'});
      await firestore.doc('users/cia/invited_recipes/anna_r5').set(_copy('r5'));

      final recipes = await repo().watchActive().first;

      expect(recipes.map((r) => r.id), ['r2', 'r1']);
      expect(recipes.first.invitation!.copyId, 'anna_r2');
    });

    test('with the gate off nothing is listened to', () async {
      // Any use of the store throws: a mock with nothing stubbed.
      final untouched = _MockFirestore();

      flags.on = false;
      expect(await repo(store: untouched).watchActive().toList(), [isEmpty]);
      // The flag on, but the feature not finished.
      flags.on = true;
      expect(
        await repo(store: untouched, complete: false).watchActive().toList(),
        [isEmpty],
      );
      verifyZeroInteractions(untouched);
    });

    test(
      'switched off while listening, the copies go at the next change',
      () async {
        await firestore.doc(_copyPath).set(_copy('r1'));
        final seen = <int>[];
        final sub = repo().watchActive().listen((r) => seen.add(r.length));
        await pumpEventQueue();

        flags.on = false;
        await firestore.doc(_copyPath).update({'ownerDisplayName': 'Annika'});
        await pumpEventQueue();
        await sub.cancel();

        expect(seen.first, 1);
        expect(seen.last, 0);
      },
    );
  });

  group('invitations sent and received', () {
    final now = clock.now();
    final later = now.add(const Duration(days: 5));
    final earlier = now.subtract(const Duration(days: 1));

    Future<void> seedRow(
      String id, {
      required String to,
      String owner = 'bob',
      String recipeId = 'r1',
      String status = 'pending',
      DateTime? expiresAt,
      String? viaGroupId,
    }) => firestore.doc('social_requests/$id').set({
      'type': 'recipeInvitation',
      if (viaGroupId == null) 'fromUserId': owner,
      'recipeOwnerId': owner,
      'toUserId': to,
      'status': status,
      'sentAt': Timestamp.fromDate(earlier),
      'expiresAt': Timestamp.fromDate(expiresAt ?? later),
      'recipeId': recipeId,
      'recipeTitle': 'Linssoppa',
      'recipeImageUrl': null,
      'timeMinutes': 30,
      'portions': 4,
      'message': 'Prova!',
      'viaGroupId': viaGroupId,
      'viaGroupName': viaGroupId == null ? null : 'Matlaget',
      'fromUserName': 'Anna',
    });

    test('one received by name and one through a group both say whose the '
        'recipe is', () async {
      await seedRow('ri_name', to: 'bob', owner: 'anna');
      await seedRow('ri_group', to: 'bob', owner: 'eva', viaGroupId: 'g1');
      await seedRow('ri_ownerless', to: 'bob', owner: '');
      await seedRow('ri_late', to: 'bob', owner: 'anna', expiresAt: earlier);
      await seedRow('ri_no', to: 'bob', owner: 'anna', status: 'rejected');
      await seedRow('ri_cia', to: 'cia', owner: 'anna');

      final received = {
        for (final r in await repo().watchReceived().first) r.id: r,
      };

      expect(received.keys, unorderedEquals(['ri_name', 'ri_group']));
      final byName = received['ri_name']!;
      expect(byName.ownerId, 'anna');
      expect(byName.ownerDisplayName, 'Anna');
      expect(byName.recipeId, 'r1');
      expect(byName.recipeTitle, 'Linssoppa');
      expect(byName.timeMinutes, 30);
      expect(byName.portions, 4);
      expect(byName.message, 'Prova!');
      expect(byName.viaGroupName, isNull);
      expect(received['ri_group']!.ownerId, 'eva');
      expect(received['ri_group']!.viaGroupName, 'Matlaget');
    });

    test('the owner sees who has said yes and when, who is asked by name, '
        'and of a group only a number', () async {
      final yes = DateTime.utc(2026, 12, 3);
      await firestore.doc('recipe_invite_members/bob_r1').set({
        'ownerId': 'bob',
        'recipeId': 'r1',
        'memberIds': ['dan', 'cia'],
        'seats': {
          'cia': {'since': Timestamp.fromDate(yes), 'viaGroupId': 'g1'},
          'dan': {
            'since': Timestamp.fromDate(yes.add(const Duration(days: 1))),
            'viaGroupId': null,
          },
        },
        'groupInvites': {
          'g1': {
            'count': 6,
            'sentAt': Timestamp.fromDate(earlier),
            'expiresAt': Timestamp.fromDate(later),
          },
          'g_late': {
            'count': 2,
            'sentAt': Timestamp.fromDate(earlier),
            'expiresAt': Timestamp.fromDate(earlier),
          },
        },
      });
      await firestore.doc('recipe_invite_members/anna_r9').set({
        'ownerId': 'anna',
        'recipeId': 'r9',
        'memberIds': ['bob'],
      });
      await seedRow('ri_eva', to: 'eva');
      // Said yes, and the row is not yet taken away.
      await seedRow('ri_cia', to: 'cia');
      await seedRow('ri_late', to: 'fia', expiresAt: earlier);
      await seedRow('ri_no', to: 'gun', status: 'rejected');
      await seedRow('ri_group', to: 'hedda', viaGroupId: 'g1');
      await seedRow('ri_r2', to: 'eva', recipeId: 'r2');

      final sent = await repo().watchSent().first;

      expect(sent.keys, unorderedEquals(['r1', 'r2']));
      final r1 = sent['r1']!;
      expect(r1.accepted.map((a) => a.userId), ['cia', 'dan']);
      expect(r1.accepted.first.since!.isAtSameMomentAs(yes), isTrue);
      expect(r1.waiting.map((w) => w.userId), ['eva']);
      expect(r1.groups.map((g) => (g.groupId, g.invitedCount)), [('g1', 6)]);
      expect(sent['r2']!.waiting.single.userId, 'eva');
      expect(sent['r2']!.accepted, isEmpty);
    });

    test('someone with access is listed though their seat cannot be '
        'read', () async {
      await firestore.doc('recipe_invite_members/bob_r1').set({
        'ownerId': 'bob',
        'recipeId': 'r1',
        'memberIds': ['cia'],
        'seats': 'trasig',
        'groupInvites': null,
      });

      final r1 = (await repo().watchSent().first)['r1']!;

      expect(r1.accepted.single.userId, 'cia');
      expect(r1.accepted.single.since, isNull);
    });

    test('with the gate off nothing is listened to', () async {
      flags.on = false;
      final off = repo(store: _MockFirestore());

      expect(await off.watchReceived().toList(), [isEmpty]);
      expect(await off.watchSent().toList(), [isEmpty]);
    });
  });

  group('callables', () {
    test('send tells who was invited and why the others were not', () async {
      callableReturns('sendRecipeInvitations', {
        'sent': [
          {'userId': 'cia', 'invitationId': 'ri_1'},
        ],
        'skipped': [
          for (final reason in [
            'self',
            'already_member',
            'already_invited',
            'full',
            'unavailable',
            'something_new',
          ])
            {'userId': reason, 'reason': reason},
        ],
      });

      final result = await repo().send(
        recipeId: 'r1',
        userIds: ['cia', 'dan'],
        message: 'Prova',
      );

      expect(sentInput(), {
        'recipeId': 'r1',
        'userIds': ['cia', 'dan'],
        'message': 'Prova',
      });
      expect(result.sent, {'cia': 'ri_1'});
      expect(result.skipped.map((s) => s.reason), [
        RecipeInviteSkipReason.self,
        RecipeInviteSkipReason.alreadyMember,
        RecipeInviteSkipReason.alreadyInvited,
        RecipeInviteSkipReason.full,
        RecipeInviteSkipReason.unavailable,
        RecipeInviteSkipReason.unavailable,
      ]);
    });

    test('a group goes as owner and id and comes back as numbers', () async {
      callableReturns('sendRecipeInvitations', {
        'sent': <Object?>[],
        'skipped': <Object?>[],
        'groups': [
          {'groupId': 'g1', 'sent': 3, 'full': 1},
        ],
      });

      final result = await repo().send(
        recipeId: 'r1',
        groups: const [RecipeInviteGroup(ownerId: 'eva', groupId: 'g1')],
      );

      expect(sentInput(), {
        'recipeId': 'r1',
        'userIds': <String>[],
        'groups': [
          {'ownerId': 'eva', 'groupId': 'g1'},
        ],
      });
      expect(result.sent, isEmpty);
      expect(result.groups.keys, ['g1']);
      expect(result.groups['g1']!.sent, 3);
      expect(result.groups['g1']!.full, 1);
    });

    test('a copy goes the same way and comes back as numbers', () async {
      callableReturns('shareRecipeCopies', {
        'people': 1,
        'groups': [
          {'groupId': 'g1', 'reached': 3},
        ],
      });

      final result = await repo().shareCopies(
        recipeId: 'r1',
        userIds: ['cia'],
        groups: const [RecipeInviteGroup(ownerId: 'eva', groupId: 'g1')],
        message: 'Prova',
      );

      expect(sentInput(), {
        'recipeId': 'r1',
        'userIds': ['cia'],
        'groups': [
          {'ownerId': 'eva', 'groupId': 'g1'},
        ],
        'message': 'Prova',
      });
      expect(result.people, 1);
      expect(result.groups, {'g1': 3});
      expect(result.reached, 4);
      final options =
          verify(
                () => functions.httpsCallable(
                  'shareRecipeCopies',
                  options: captureAny(named: 'options'),
                ),
              ).captured.single
              as HttpsCallableOptions;
      expect(options.timeout, const Duration(seconds: 300));
    });

    test('no copy is sent from an unfinished build', () async {
      await expectLater(
        repo(complete: false).shareCopies(recipeId: 'r1', userIds: ['cia']),
        throwsUnavailable(),
      );
      verifyNever(() => functions.httpsCallable(any()));
    });

    test('accept gives the copy to open', () async {
      callableReturns('acceptRecipeInvitation', {
        'success': true,
        'copyId': 'anna_r1',
        'ownerId': 'anna',
        'recipeId': 'r1',
      });

      final accepted = await repo().accept('ri_1');

      expect(sentInput(), {'invitationId': 'ri_1'});
      expect(accepted.copyId, 'anna_r1');
      expect(accepted.ownerId, 'anna');
      expect(accepted.recipeId, 'r1');
    });

    test('withdraw and leave each name the one the server asks for', () async {
      callableReturns('endRecipeInvitation', {'success': true});

      await repo().withdraw(recipeId: 'r1', userId: 'cia');
      expect(sentInput(), {'recipeId': 'r1', 'userId': 'cia'});
      await repo().withdrawGroup(recipeId: 'r1', groupId: 'g1');
      expect(sentInput(), {'recipeId': 'r1', 'groupId': 'g1'});
      await repo().leave(recipeId: 'r1', ownerId: 'anna');
      expect(sentInput(), {'recipeId': 'r1', 'ownerId': 'anna'});
    });

    test('the gate stops sending and accepting, never ending', () async {
      callableReturns('endRecipeInvitation', {'success': true});
      flags.on = false;

      await expectLater(
        repo().send(recipeId: 'r1', userIds: ['cia']),
        throwsUnavailable(),
      );
      await expectLater(repo().accept('ri_1'), throwsUnavailable());
      await repo().leave(recipeId: 'r1', ownerId: 'anna');
      await repo().withdraw(recipeId: 'r1', userId: 'cia');
      await repo().withdrawGroup(recipeId: 'r1', groupId: 'g1');

      verify(() => functions.httpsCallable('endRecipeInvitation')).called(3);
      verifyNoMoreInteractions(functions);
    });
  });

  group('decline', () {
    Future<void> seedRow({
      String to = 'bob',
      String type = 'recipeInvitation',
      String status = 'pending',
    }) => firestore.doc('social_requests/ri_1').set({
      'type': type,
      'recipeOwnerId': 'anna',
      'toUserId': to,
      'status': status,
      'recipeId': 'r1',
      'viaGroupId': 'g1',
    });

    test(
      "a no on a group's row, which has no sender, with the gate off",
      () async {
        await seedRow();
        flags.on = false;

        await repo().decline('ri_1');

        final row = (await firestore.doc('social_requests/ri_1').get()).data()!;
        expect(row['status'], 'rejected');
        expect(row['respondedAt'], isA<Timestamp>());
      },
    );

    test('only a waiting recipe invitation of one\'s own', () async {
      await expectLater(repo().decline('ri_1'), throwsUnavailable());
      for (final seed in [
        () => seedRow(to: 'cia'),
        () => seedRow(type: 'friend'),
        () => seedRow(status: 'rejected'),
      ]) {
        await seed();
        final before = (await firestore.doc('social_requests/ri_1').get())
            .data();
        await expectLater(repo().decline('ri_1'), throwsUnavailable());
        expect(
          (await firestore.doc('social_requests/ri_1').get()).data(),
          before,
        );
      }
    });

    test('it asks the server first, so offline nothing is written', () async {
      final store = _MockFirestore();
      final requests = _MockCollection();
      final doc = _MockDoc();
      when(() => store.collection('social_requests')).thenReturn(requests);
      when(() => requests.doc('ri_1')).thenReturn(doc);
      when(() => doc.get(any())).thenThrow(
        FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      );

      await expectLater(
        repo(store: store).decline('ri_1'),
        throwsA(
          isA<FirebaseException>().having((e) => e.code, 'code', 'unavailable'),
        ),
      );
      final asked = verify(() => doc.get(captureAny())).captured.single;
      expect((asked as GetOptions).source, Source.server);
      verifyNever(() => doc.update(any()));
    });
  });

  group('one\'s own part', () {
    late DocumentReference<Map<String, dynamic>> copy;

    setUp(() async {
      copy = firestore.doc(_copyPath);
      await copy.set(_copy('r1'));
    });

    Future<Map<String, dynamic>> mine() async =>
        (await copy.get()).data()!['mine'] as Map<String, dynamic>;

    test('a favourite touches nothing else', () async {
      final before = (await copy.get()).data()!;

      await repo().setFavorite('anna_r1', isFavorite: true);

      final after = (await copy.get()).data()!;
      expect((after['mine'] as Map)['isFavorite'], isTrue);
      (after['mine'] as Map)['isFavorite'] = false;
      expect(after, before);
    });

    Future<void> ownTag(String id, String name) =>
        firestore.doc('users/bob/personal_tags/$id').set({'name': name});

    test('tags are written as ids and names that agree', () async {
      await ownTag('t1', 'Fredag');
      await repo().setPersonalTags('anna_r1', [
        RecipePersonalTag.manual(tagId: 't1', name: 'Gammalt'),
        RecipePersonalTag.manual(tagId: 't1', name: 'Fredag'),
      ]);

      expect((await mine())['personalTagIds'], ['t1']);
      expect((await mine())['personalTags'], [
        {
          'tagId': 't1',
          'name': 'Fredag',
          'sources': ['manual'],
        },
      ]);
    });

    test('a tag deleted or renamed since the screen read it is not written '
        'back (BUT-2715)', () async {
      await copy.update({
        'mine.personalTagIds': ['held'],
        'mine.personalTags': [
          {
            'tagId': 'held',
            'name': 'Nytt',
            'sources': ['manual'],
          },
        ],
      });
      await ownTag('added', 'Döpt om');

      await repo().setPersonalTags('anna_r1', [
        RecipePersonalTag.manual(tagId: 'held', name: 'Gammalt'),
        RecipePersonalTag.manual(tagId: 'deleted', name: 'Borta'),
        RecipePersonalTag.manual(tagId: 'added', name: 'Innan'),
      ]);

      expect((await mine())['personalTagIds'], ['held', 'added']);
      expect(
        [
          for (final tag in (await mine())['personalTags'] as List)
            (tag as Map)['name'],
        ],
        ['Nytt', 'Döpt om'],
      );
    });

    test('a tag nobody can answer for is kept, as offline', () async {
      whenCalling(Invocation.method(#get, null))
          .on(firestore.doc('users/bob/personal_tags/t1'))
          .thenThrow(
            FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          );

      await repo().setPersonalTags('anna_r1', [
        RecipePersonalTag.manual(tagId: 't1', name: 'Ny offline'),
      ]);

      expect((await mine())['personalTagIds'], ['t1']);
    });

    test('exactly as many tags as the rule takes are written', () async {
      for (var i = 0; i < InvitedMineWrite.maxPersonalTags; i++) {
        await ownTag('$i', '$i');
      }
      await repo().setPersonalTags('anna_r1', [
        for (var i = 0; i < InvitedMineWrite.maxPersonalTags; i++)
          RecipePersonalTag.manual(tagId: '$i', name: '$i'),
      ]);

      expect(
        (await mine())['personalTagIds'],
        hasLength(InvitedMineWrite.maxPersonalTags),
      );
    });

    test('only the signed-in user\'s own invited copy may be read', () async {
      final copyOfRecipe = invitedRecipeFrom('anna_r1', _copy('r1'));

      expect(
        await repo().validateReadPermission('bob', 'anna_r1', copyOfRecipe),
        isTrue,
      );
      expect(
        await repo().validateReadPermission('cia', 'anna_r1', copyOfRecipe),
        isFalse,
      );
      expect(
        await repo().validateReadPermission('bob', 'anna_r1', null),
        isFalse,
      );
    });

    test('more tags than the rule takes are refused before they queue', () {
      final many = [
        for (var i = 0; i <= InvitedMineWrite.maxPersonalTags; i++)
          RecipePersonalTag.manual(tagId: '$i', name: '$i'),
      ];
      expect(
        () => repo().setPersonalTags('anna_r1', many),
        throwsArgumentError,
      );
    });

    test('cooked adds to the count, undone puts the date back', () async {
      final day = DateTime.utc(2026, 12, 20);

      await copy.update(InvitedMineWrite.cooked(lastCookedAt: day));
      expect((await mine())['cookCount'], 3);
      expect(
        ((await mine())['lastCookedAt'] as Timestamp).toDate().toUtc(),
        day,
      );

      // A later date stands when an earlier day is ticked off.
      await copy.update(InvitedMineWrite.cooked());
      expect((await mine())['cookCount'], 4);
      expect((await mine())['lastCookedAt'], isNotNull);

      // Undo puts the earlier day back, and clears it when there was none.
      final earlier = DateTime.utc(2026, 12, 1);
      await copy.update(InvitedMineWrite.uncooked(lastCookedAt: earlier));
      expect((await mine())['cookCount'], 3);
      expect(
        ((await mine())['lastCookedAt'] as Timestamp).toDate().toUtc(),
        earlier,
      );

      await copy.update(InvitedMineWrite.uncooked(lastCookedAt: null));
      expect((await mine())['cookCount'], 2);
      expect((await mine())['lastCookedAt'], isNull);
      expect((await mine()).keys, hasLength(5));
    });

    (_MockFirestore, _MockDoc) storeWithCopy() {
      final store = _MockFirestore();
      final users = _MockCollection();
      final copies = _MockCollection();
      final user = _MockDoc();
      final doc = _MockDoc();
      when(() => store.collection('users')).thenReturn(users);
      when(() => users.doc('bob')).thenReturn(user);
      when(() => user.collection('invited_recipes')).thenReturn(copies);
      when(() => copies.doc('anna_r1')).thenReturn(doc);
      return (store, doc);
    }

    test(
      'a copy that is gone is said to be, whichever way it is refused',
      () async {
        for (final code in ['permission-denied', 'not-found']) {
          final (store, doc) = storeWithCopy();
          when(() => doc.update(any())).thenAnswer(
            (_) => Future.error(
              FirebaseException(plugin: 'cloud_firestore', code: code),
            ),
          );
          await expectLater(
            repo(store: store).setFavorite('anna_r1', isFavorite: true),
            throwsUnavailable(),
          );
        }
      },
    );

    test('offline the write is left queued and the caller goes on', () async {
      final (store, doc) = storeWithCopy();
      when(() => doc.update(any())).thenAnswer((_) => Completer<void>().future);

      await repo(store: store).setFavorite('anna_r1', isFavorite: true);

      verify(() => doc.update({'mine.isFavorite': true})).called(1);
    });
  });

  group('a change of the user\'s tag', () {
    Map<String, dynamic> tagged(String id, List<String> tags) {
      final copy = _copy(id);
      return {
        ...copy,
        'core': {
          ...copy['core'] as Map<String, dynamic>,
          'personalTagIds': ['a'],
        },
        'mine': {
          ...copy['mine'] as Map<String, dynamic>,
          'personalTagIds': tags,
          'personalTags': [
            for (final t in tags)
              RecipePersonalTag.manual(tagId: t, name: t).toMap(),
          ],
        },
      };
    }

    /// Ids and names per copy; lists, since a record compares its lists by
    /// identity.
    Future<List<List<Object?>>> tags(String uid) async => [
      for (final doc
          in (await firestore.collection('users/$uid/invited_recipes').get())
              .docs)
        [
          doc.data()['mine']['personalTagIds'],
          [
            for (final t in doc.data()['mine']['personalTags'] as List)
              (t as Map)['name'],
          ],
        ],
    ];

    setUp(() async {
      final bobs = firestore.collection('users/bob/invited_recipes');
      await bobs.doc('anna_r1').set(tagged('r1', ['a', 'b']));
      await bobs.doc('anna_r2').set(tagged('r2', ['a']));
      await bobs.doc('anna_r3').set(tagged('r3', ['b']));
      await firestore
          .doc('users/cia/invited_recipes/anna_r1')
          .set(tagged('r1', ['a']));
    });

    test('renames it on the copies that have it', () async {
      expect(await repo().renamePersonalTag('a', 'Fest'), 2);
      expect(await tags('bob'), [
        [
          ['a', 'b'],
          ['Fest', 'b'],
        ],
        [
          ['a'],
          ['Fest'],
        ],
        [
          ['b'],
          ['b'],
        ],
      ]);
    });

    test('takes it off, and leaves the content and the others as they '
        'were', () async {
      expect(await repo().removePersonalTag('a'), 2);
      expect(await tags('bob'), [
        [
          ['b'],
          ['b'],
        ],
        [isEmpty, isEmpty],
        [
          ['b'],
          ['b'],
        ],
      ]);
      expect(await tags('cia'), [
        [
          ['a'],
          ['a'],
        ],
      ]);
      final copy = (await firestore.doc(_copyPath).get()).data()!;
      expect(copy['core'], tagged('r1', const [])['core']);
      expect((copy['mine'] as Map).keys, hasLength(5));
      expect((copy['mine'] as Map)['cookCount'], 2);
    });

    test('merges it into another, once', () async {
      final to = RecipePersonalTag.manual(tagId: 'b', name: 'b').toMap();
      expect(await repo().replacePersonalTag('a', 'b', to), 2);
      expect(await tags('bob'), [
        for (var i = 0; i < 3; i++)
          [
            ['b'],
            ['b'],
          ],
      ]);
    });

    test('with the gate off reads and writes nothing', () async {
      final store = _MockFirestore();
      final off = repo(store: store, complete: false);
      expect(await off.renamePersonalTag('a', 'Fest'), 0);
      expect(await off.removePersonalTag('a'), 0);
      expect(await off.replacePersonalTag('a', 'b', const {}), 0);
      verifyZeroInteractions(store);
    });
  });

  test("the owner's recipe cannot be written through the base class", () async {
    await firestore.doc(_copyPath).set(_copy('r1'));
    final recipe = invitedRecipeFrom('anna_r1', _copy('r1'))!;
    final denied = throwsA(isA<PermissionDeniedException>());

    await expectLater(repo().create(recipe), denied);
    await expectLater(repo().update(recipe), denied);
    await expectLater(repo().delete('anna_r1'), denied);
    expect((await firestore.doc(_copyPath).get()).data(), _copy('r1'));
  });
}
