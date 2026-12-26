/// Hushållet del 6b: dish wishes under `households/{hid}/dish_wishes`.
/// FakeFirebaseFirestore's `runTransaction` is a passthrough with no
/// isolation, so what is proved here is the SHAPE each write leaves (the one
/// `firestore.rules` accepts) and that it acts on the stored wish; two
/// writers at once are the emulator lane's to prove.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/repositories/firebase/firebase_household_dish_wish_repository.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _hid = 'h1';
const DishWishRecipe _lasagne = (
  ownerId: 'alice',
  recipeId: 'r1',
  title: 'Lasagne',
);
const _lasagneId = 'alice_r1';

/// Offline, Firestore refuses a transaction with `unavailable`.
class _OfflineFirestore extends FakeFirebaseFirestore {
  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) => Future.error(
    FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
  );
}

FirebaseHouseholdDishWishRepository _as(
  FakeFirebaseFirestore firestore,
  String uid,
) {
  final auth = FakeAuthRepository();
  auth.setAuthState(
    user: FakeUser(uid: uid),
    userId: uid,
    isAuthenticated: true,
  );
  return FirebaseHouseholdDishWishRepository(
    firestore: firestore,
    authRepository: auth,
  );
}

CollectionReference<Map<String, dynamic>> _wishes(FakeFirebaseFirestore f) =>
    f.collection('households').doc(_hid).collection('dish_wishes');

Future<void> _household(FakeFirebaseFirestore f) =>
    f.collection('households').doc(_hid).set({
      'memberUserIds': ['alice', 'bob', 'carol'],
    });

Future<void> _seed(
  FakeFirebaseFirestore f,
  String id, {
  List<String> votes = const ['bob'],
  List<String> kids = const [],
  List<String>? contributors,
}) => _wishes(f).doc(id).set({
  'recipeId': id.split('_').last,
  'recipeOwnerId': id.split('_').first,
  'recipeTitle': 'Rätt $id',
  'proposedBy': 'bob',
  'votedInBy': votes,
  'forProfileIds': kids,
  'contributorUserIds': contributors ?? votes,
  'createdAt': Timestamp.fromDate(DateTime(2026, 12, 1)),
  'updatedAt': Timestamp.fromDate(DateTime(2026, 12, 1)),
});

Future<Map<String, dynamic>?> _data(FakeFirebaseFirestore f, String id) async =>
    (await _wishes(f).doc(id).get()).data();

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await _household(firestore);
  });

  group('list', () {
    test('reads the household\'s wishes, at most 30 documents', () async {
      for (var i = 0; i < 31; i++) {
        await _seed(firestore, 'alice_r$i');
      }
      final wishes = await _as(firestore, 'bob').list(_hid);
      expect(wishes, hasLength(30));
      expect(wishes.first.recipeOwnerId, 'alice');
    });

    test('a non-member is refused before anything is read', () async {
      await _seed(firestore, _lasagneId);
      await expectLater(
        _as(firestore, 'mallory').list(_hid),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });

  group('toggleMyHeart', () {
    test(
      'creates the wish in exactly the shape the create rule accepts',
      () async {
        final outcome = await _as(
          firestore,
          'bob',
        ).toggleMyHeart(_hid, _lasagne);
        expect(outcome, DishWishHeartOutcome.created);
        final data = (await _data(firestore, _lasagneId))!;
        expect(data.keys.toSet(), {
          'recipeId',
          'recipeOwnerId',
          'recipeTitle',
          'proposedBy',
          'votedInBy',
          'forProfileIds',
          'contributorUserIds',
          'createdAt',
          'updatedAt',
        });
        expect(data['recipeId'], 'r1');
        expect(data['recipeOwnerId'], 'alice');
        expect(data['recipeTitle'], 'Lasagne');
        expect(data['proposedBy'], 'bob');
        expect(data['votedInBy'], ['bob']);
        expect(data['forProfileIds'], isEmpty);
        expect(data['contributorUserIds'], ['bob']);
        expect(data['createdAt'], isA<Timestamp>());
        expect(data['updatedAt'], isA<Timestamp>());
      },
    );

    test('adds my heart to a stored wish and joins me to the contributors, '
        'touching nothing else', () async {
      await _seed(firestore, _lasagneId, votes: ['bob']);
      final before = (await _data(firestore, _lasagneId))!;
      final outcome = await _as(
        firestore,
        'carol',
      ).toggleMyHeart(_hid, _lasagne);
      expect(outcome, DishWishHeartOutcome.hearted);
      final after = (await _data(firestore, _lasagneId))!;
      expect(after['votedInBy'], ['bob', 'carol']);
      expect(after['contributorUserIds'], ['bob', 'carol']);
      for (final key in [
        'recipeId',
        'recipeOwnerId',
        'recipeTitle',
        'proposedBy',
        'forProfileIds',
        'createdAt',
      ]) {
        expect(after[key], before[key], reason: key);
      }
    });

    test('takes my heart off while others keep the wish; I stay a '
        'contributor', () async {
      await _seed(
        firestore,
        _lasagneId,
        votes: ['bob', 'carol'],
        contributors: ['bob', 'carol'],
      );
      final outcome = await _as(
        firestore,
        'carol',
      ).toggleMyHeart(_hid, _lasagne);
      expect(outcome, DishWishHeartOutcome.unhearted);
      final after = (await _data(firestore, _lasagneId))!;
      expect(after['votedInBy'], ['bob']);
      expect(after['contributorUserIds'], ['bob', 'carol']);
    });

    test('deletes the wish when my heart was its only one', () async {
      await _seed(firestore, _lasagneId, votes: ['bob']);
      final outcome = await _as(firestore, 'bob').toggleMyHeart(_hid, _lasagne);
      expect(outcome, DishWishHeartOutcome.deleted);
      expect(await _data(firestore, _lasagneId), isNull);
    });

    test('keeps the wish when a child\'s heart is left after mine', () async {
      await _seed(firestore, _lasagneId, votes: ['bob'], kids: ['kid1']);
      final outcome = await _as(firestore, 'bob').toggleMyHeart(_hid, _lasagne);
      expect(outcome, DishWishHeartOutcome.unhearted);
      final after = (await _data(firestore, _lasagneId))!;
      expect(after['votedInBy'], isEmpty);
      expect(after['forProfileIds'], ['kid1']);
    });

    test('refuses a new wish when the household holds 30', () async {
      for (var i = 0; i < 30; i++) {
        await _seed(firestore, 'carol_x$i');
      }
      await expectLater(
        _as(firestore, 'bob').toggleMyHeart(_hid, _lasagne),
        throwsA(isA<DishWishCapReachedException>()),
      );
      expect(await _data(firestore, _lasagneId), isNull);
    });

    test('at the cap a heart on an existing wish still goes through', () async {
      for (var i = 0; i < 29; i++) {
        await _seed(firestore, 'carol_x$i');
      }
      await _seed(firestore, _lasagneId, votes: ['bob']);
      final outcome = await _as(
        firestore,
        'carol',
      ).toggleMyHeart(_hid, _lasagne);
      expect(outcome, DishWishHeartOutcome.hearted);
    });

    test('offline it throws the typed exception', () async {
      final offline = _OfflineFirestore();
      await _household(offline);
      await expectLater(
        _as(offline, 'bob').toggleMyHeart(_hid, _lasagne),
        throwsA(isA<DishWishOfflineException>()),
      );
    });

    test('a non-member writes nothing', () async {
      await expectLater(
        _as(firestore, 'mallory').toggleMyHeart(_hid, _lasagne),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(await _data(firestore, _lasagneId), isNull);
    });
  });

  group('addMyHeart', () {
    test('leaves a heart that is already there', () async {
      await _seed(firestore, _lasagneId, votes: ['bob']);
      final outcome = await _as(firestore, 'bob').addMyHeart(_hid, _lasagne);
      expect(outcome, DishWishHeartOutcome.unchanged);
      expect((await _data(firestore, _lasagneId))!['votedInBy'], ['bob']);
    });

    test('creates the wish when there is none', () async {
      final outcome = await _as(firestore, 'bob').addMyHeart(_hid, _lasagne);
      expect(outcome, DishWishHeartOutcome.created);
      expect((await _data(firestore, _lasagneId))!['votedInBy'], ['bob']);
    });
  });

  group('removeMyHeart (BUT-2541)', () {
    test('takes only my heart; a wish left without hearts goes', () async {
      await _seed(firestore, _lasagneId, votes: ['bob', 'carol']);
      expect(
        await _as(firestore, 'bob').removeMyHeart(_hid, _lasagne),
        DishWishHeartOutcome.unhearted,
      );
      expect((await _data(firestore, _lasagneId))!['votedInBy'], ['carol']);
      await _as(firestore, 'carol').removeMyHeart(_hid, _lasagne);
      expect(await _data(firestore, _lasagneId), isNull);
    });

    test('never gives a heart or makes a wish', () async {
      expect(
        await _as(firestore, 'bob').removeMyHeart(_hid, _lasagne),
        DishWishHeartOutcome.unchanged,
      );
      expect(await _data(firestore, _lasagneId), isNull);
      await _seed(firestore, _lasagneId, votes: ['carol']);
      await _as(firestore, 'bob').removeMyHeart(_hid, _lasagne);
      expect((await _data(firestore, _lasagneId))!['votedInBy'], ['carol']);
    });
  });

  test('wishFor reads the one wish, for a member only', () async {
    await _seed(firestore, _lasagneId);
    final bob = _as(firestore, 'bob');
    final wish = await bob.wishFor(
      _hid,
      recipeOwnerId: 'alice',
      recipeId: 'r1',
    );
    expect(wish?.votedInBy, ['bob']);
    expect(
      await bob.wishFor(_hid, recipeOwnerId: 'alice', recipeId: 'r2'),
      isNull,
    );
    await expectLater(
      _as(
        firestore,
        'mallory',
      ).wishFor(_hid, recipeOwnerId: 'alice', recipeId: 'r1'),
      throwsA(isA<PermissionDeniedException>()),
    );
  });

  test(
    'wishFor answers null when only one of the two ids is invalid',
    () async {
      // Stored under the very ids asked for, so a read would find them.
      final long = 'x' * 129;
      await _seed(firestore, 'alice_$long');
      await _seed(firestore, '${long}_r1');
      final bob = _as(firestore, 'bob');

      expect(
        await bob.wishFor(_hid, recipeOwnerId: 'alice', recipeId: long),
        isNull,
      );
      expect(
        await bob.wishFor(_hid, recipeOwnerId: long, recipeId: 'r1'),
        isNull,
      );
    },
  );

  group('addChildHeart', () {
    test(
      'creates a wish with only the child\'s heart, proposed by the adult',
      () async {
        final outcome = await _as(
          firestore,
          'alice',
        ).addChildHeart(_hid, _lasagne, 'kid1');
        expect(outcome, DishWishHeartOutcome.created);
        final data = (await _data(firestore, _lasagneId))!;
        expect(data['votedInBy'], isEmpty);
        expect(data['forProfileIds'], ['kid1']);
        expect(data['proposedBy'], 'alice');
        expect(data['contributorUserIds'], ['alice']);
      },
    );

    test('appends a child at the end and joins the adult', () async {
      await _seed(firestore, _lasagneId, votes: ['bob'], kids: ['kid1']);
      final outcome = await _as(
        firestore,
        'alice',
      ).addChildHeart(_hid, _lasagne, 'kid2');
      expect(outcome, DishWishHeartOutcome.hearted);
      final after = (await _data(firestore, _lasagneId))!;
      expect(after['forProfileIds'], ['kid1', 'kid2']);
      expect(after['votedInBy'], ['bob']);
      expect(after['contributorUserIds'], ['bob', 'alice']);
    });

    test('a child already hearted is left as it is', () async {
      await _seed(firestore, _lasagneId, kids: ['kid1']);
      final outcome = await _as(
        firestore,
        'alice',
      ).addChildHeart(_hid, _lasagne, 'kid1');
      expect(outcome, DishWishHeartOutcome.unchanged);
    });
  });

  test('deleteWishes deletes exactly the named wishes', () async {
    await _seed(firestore, 'alice_r1');
    await _seed(firestore, 'alice_r2');
    await _seed(firestore, 'alice_r3');
    await _as(firestore, 'alice').deleteWishes(_hid, ['alice_r1', 'alice_r3']);
    final left = await _wishes(firestore).get();
    expect(left.docs.map((d) => d.id), ['alice_r2']);
  });

  test('dishesInSavedWeeksFrom names the dishes of this week and later as '
      'wish ids, skipping a dish with no owner', () async {
    Future<void> week(String key, List<Map<String, dynamic>> entries) =>
        firestore
            .collection('households')
            .doc(_hid)
            .collection('weeks')
            .doc(key)
            .set({
              'userId': _hid,
              'householdId': _hid,
              'weekStartDate': Timestamp.fromDate(DateTime(2026, 12, 21)),
              'entries': entries,
            });
    Map<String, dynamic> dish(String recipeId, String? owner) => {
      'id': 'e-$recipeId',
      'day': 'mon',
      'slot': 'middag',
      'recipeId': recipeId,
      'recipeTitle': recipeId,
      'recipeOwnerId': ?owner,
    };
    await week('2026-W51', [dish('past', 'alice')]);
    await week('2026-W52', [dish('r1', 'alice'), dish('ownerless', null)]);
    await week('2027-W01', [dish('r2', 'bob')]);

    final standing = await _as(
      firestore,
      'carol',
    ).dishesInSavedWeeksFrom(_hid, '2026-W52');
    expect(standing.map((d) => d.wishId), ['alice_r1', 'bob_r2']);
    expect(standing.first.weekStart, DateTime(2026, 12, 21));
  });
}
