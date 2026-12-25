/// Hushållet del 8, "Hur gick veckan": the shape each write leaves (the one
/// `firestore.rules` accepts, proved on the emulator by
/// `week-review-rules.test.ts`) and the client-side refusals.
/// FakeFirebaseFirestore ignores `GetOptions(source:)`, so the server-only
/// read is not proved here.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/repositories/firebase/firebase_week_review_repository.dart';

import '../../infrastructure/mocks/production_mocks.dart';

const _hid = 'h1';
const _week = '2026-W51';

FirebaseWeekReviewRepository _as(FakeFirebaseFirestore f, String? uid) {
  final auth = FakeAuthRepository();
  auth.setAuthState(
    user: uid == null ? null : FakeUser(uid: uid),
    userId: uid,
    isAuthenticated: uid != null,
  );
  return FirebaseWeekReviewRepository(firestore: f, authRepository: auth);
}

DocumentReference<Map<String, dynamic>> _weekDoc(FakeFirebaseFirestore f) => f
    .collection(FirestoreCollections.households)
    .doc(_hid)
    .collection(FirestoreCollections.householdWeeks)
    .doc(_week);

CollectionReference<Map<String, dynamic>> _pantry(FakeFirebaseFirestore f) => f
    .collection(FirestoreCollections.households)
    .doc(_hid)
    .collection(FirestoreCollections.householdPantry);

CollectionReference<Map<String, dynamic>> _events(
  FakeFirebaseFirestore f,
  String uid,
) => f
    .collection(FirestoreCollections.recipeCookEvents)
    .doc(uid)
    .collection(FirestoreCollections.recipeCookEventEntries);

DocumentReference<Map<String, dynamic>> _recipe(
  FakeFirebaseFirestore f,
  String uid,
  String id,
) => f
    .collection(FirestoreCollections.users)
    .doc(uid)
    .collection(FirestoreCollections.recipes)
    .doc(id);

const _target = WeekReviewTarget(
  householdId: _hid,
  ownerId: 'alice',
  weekKey: _week,
  storedRevId: 'rev0',
);

WeekReviewCook _cook(String id, DateTime at, {bool bumps = true}) =>
    WeekReviewCook(
      eventId: id,
      recipeId: 'r1',
      cookedAt: at,
      bumpsRecipe: bumps,
      previousLastCookedAt: null,
    );

Future<void> _seed(FakeFirebaseFirestore f) async {
  await _weekDoc(f).set({'revId': 'rev0', 'entries': <Object>[]});
  await _pantry(f).doc('p1').set({
    'ingredientName': 'Mjölk',
    'unit': 'dl',
    'quantity': 10.0,
    'note': 'kvar',
  });
  await _pantry(f).doc('p2').set({'ingredientName': 'Ägg', 'quantity': 2.0});
  await _recipe(f, 'alice', 'r1').set({
    'core': {
      'cookCount': 3,
      'lastCookedAt': Timestamp.fromDate(DateTime.utc(2026, 12, 10, 17)),
    },
  });
}

void main() {
  test('marks go on with the review and Ångra takes off those only', () async {
    final f = FakeFirebaseFirestore();
    await _seed(f);
    final stood = Timestamp.fromDate(DateTime.utc(2026, 12, 14));
    await _weekDoc(f).update({
      'cooked': {'old': stood},
    });
    final repo = _as(f, 'alice');
    await repo.settle(
      userId: 'alice',
      week: _target,
      auto: false,
      pantryHouseholdId: _hid,
      takes: const [],
      cooks: const [],
      marks: const ['e2', 'e3'],
      onLateRefusal: (_) {},
    );
    var week = (await _weekDoc(f).get()).data()!;
    expect((week['cooked'] as Map).keys.toSet(), {'old', 'e2', 'e3'});
    expect(week['review'], isNotNull);

    await repo.undo(
      userId: 'alice',
      week: WeekReviewTarget(
        householdId: _hid,
        ownerId: 'alice',
        weekKey: _week,
        storedRevId: week['revId'] as String,
      ),
      pantryHouseholdId: _hid,
      takes: const [],
      eventIds: const [],
      unbumps: const [],
      marks: const ['e2', 'e3'],
    );
    week = (await _weekDoc(f).get()).data()!;
    expect(week['cooked'], {'old': stood});
  });

  group('settle', () {
    test(
      'stamps the review with no person, deducts, writes events and bumps',
      () async {
        final f = FakeFirebaseFirestore();
        await _seed(f);
        final at = DateTime.utc(2026, 12, 15, 17);
        await _as(f, 'alice').settle(
          userId: 'alice',
          week: _target,
          auto: false,
          pantryHouseholdId: _hid,
          takes: const [
            WeekReviewPantryTake(
              itemId: 'p1',
              amount: 4,
              emptiesRow: false,
              row: {},
            ),
            WeekReviewPantryTake(
              itemId: 'p2',
              amount: 2,
              emptiesRow: true,
              row: {},
            ),
          ],
          cooks: [_cook('e1', at)],
          onLateRefusal: (_) {},
        );

        final week = (await _weekDoc(f).get()).data()!;
        final review = week['review'] as Map<String, dynamic>;
        expect(review.keys.toSet(), {'at', 'auto'});
        expect(review['auto'], isFalse);
        expect(week['baseRevId'], 'rev0');
        expect(week['revId'], isNot('rev0'));

        final p1 = (await _pantry(f).doc('p1').get()).data()!;
        expect(p1['quantity'], 6.0);
        expect(p1['updatedBy'], 'alice');
        expect((await _pantry(f).doc('p2').get()).exists, isFalse);

        final event = (await _events(f, 'alice').doc('e1').get()).data()!;
        expect(event.keys.toSet(), {'recipeId', 'cookedAt'});
        expect((event['cookedAt'] as Timestamp).toDate().toUtc(), at);

        final core =
            (await _recipe(f, 'alice', 'r1').get()).data()!['core']
                as Map<String, dynamic>;
        expect(core['cookCount'], 4);
        expect((core['lastCookedAt'] as Timestamp).toDate().toUtc(), at);
      },
    );

    test('writes at most kMaxWeekReviewCooks events', () async {
      final f = FakeFirebaseFirestore();
      await _seed(f);
      final cooks = [
        for (var i = 0; i < kMaxWeekReviewCooks + 2; i++)
          _cook('e$i', DateTime.utc(2026, 12, 14 + i, 17), bumps: false),
      ];
      await _as(f, 'alice').settle(
        userId: 'alice',
        week: _target,
        auto: true,
        pantryHouseholdId: _hid,
        takes: const [],
        cooks: cooks,
        onLateRefusal: (_) {},
      );
      expect(
        (await _events(f, 'alice').get()).docs.length,
        kMaxWeekReviewCooks,
      );
    });

    test('refuses a writer other than the signed-in user', () async {
      final f = FakeFirebaseFirestore();
      await _seed(f);
      expect(
        () => _as(f, 'bob').settle(
          userId: 'alice',
          week: _target,
          auto: false,
          pantryHouseholdId: _hid,
          takes: const [],
          cooks: const [],
          onLateRefusal: (_) {},
        ),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect((await _weekDoc(f).get()).data()!.containsKey('review'), isFalse);
    });
  });

  group('undo', () {
    test(
      'marks the review undone, gives the pantry back and unbumps',
      () async {
        final f = FakeFirebaseFirestore();
        await _seed(f);
        await _events(f, 'alice').doc('e1').set({'recipeId': 'r1'});
        await _events(f, 'alice').doc('e2').set({'recipeId': 'r2'});

        await _as(f, 'alice').undo(
          userId: 'alice',
          week: _target,
          pantryHouseholdId: _hid,
          takes: const [
            WeekReviewPantryTake(
              itemId: 'p1',
              amount: 4,
              emptiesRow: false,
              row: {'ingredientName': 'Mjölk', 'note': 'gammal', 'unit': 'dl'},
            ),
            WeekReviewPantryTake(
              itemId: 'gone',
              amount: 2,
              emptiesRow: true,
              row: {'ingredientName': 'Ägg', 'unit': 'st', 'addedBy': 'bob'},
            ),
          ],
          eventIds: const ['e1', 'e2'],
          unbumps: const [
            WeekReviewUnbump(recipeId: 'r1', eventId: 'e1', lastCookedAt: null),
          ],
        );

        final undoneWeek = (await _weekDoc(f).get()).data()!;
        expect((undoneWeek['review'] as Map)['undone'], isTrue);
        expect(undoneWeek['baseRevId'], 'rev0');
        expect(undoneWeek['revId'], isNot('rev0'));

        final p1 = (await _pantry(f).doc('p1').get()).data()!;
        expect(p1['quantity'], 14.0);
        // A note a member changed since is not written back.
        expect(p1['note'], 'kvar');
        final remade = (await _pantry(f).doc('gone').get()).data()!;
        expect(remade['quantity'], 2.0);
        expect(remade['ingredientName'], 'Ägg');
        expect(remade.containsKey('addedBy'), isFalse);
        expect(remade['updatedBy'], 'alice');

        expect((await _events(f, 'alice').get()).docs, isEmpty);
        final core =
            (await _recipe(f, 'alice', 'r1').get()).data()!['core']
                as Map<String, dynamic>;
        expect(core['cookCount'], 2);
        expect(core.containsKey('lastCookedAt'), isFalse);
        expect(core['undoneCookEventId'], 'e1');
      },
    );
  });

  group('undo and the pantry dates (BUT-2491)', () {
    final added = DateTime.utc(2026, 12, 1, 8);
    final expiry = DateTime.utc(2027, 1, 1);

    Future<Map<String, dynamic>> undo(
      FakeFirebaseFirestore f,
      WeekReviewPantryTake take,
    ) async {
      await _as(f, 'alice').undo(
        userId: 'alice',
        week: _target,
        pantryHouseholdId: _hid,
        takes: [take],
        eventIds: const [],
        unbumps: const [],
      );
      return (await _pantry(f).doc(take.itemId).get()).data()!;
    }

    Map<String, Object?> row({bool dates = true}) => {
      'ingredientName': 'Mjölk',
      'unit': 'dl',
      'location': 'fridge',
      if (dates) 'addedAtMs': added.millisecondsSinceEpoch,
      if (dates) 'expiryDateMs': expiry.millisecondsSinceEpoch,
    };

    // Through the stored JSON, as Ångra reads the take back from the week.
    WeekReviewPantryTake take({required bool emptied, bool dates = true}) =>
        WeekReviewPantryTake.fromJson(
          WeekReviewPantryTake(
            itemId: 'p1',
            amount: 2,
            emptiesRow: emptied,
            row: row(dates: dates),
          ).toJson(),
        )!;

    test('an emptied row comes back with addedAt and expiryDate', () async {
      final f = FakeFirebaseFirestore();
      await _weekDoc(f).set({'revId': 'rev0', 'entries': <Object>[]});

      final data = await undo(f, take(emptied: true));

      expect(data['addedAt'], Timestamp.fromDate(added));
      expect(data['expiryDate'], Timestamp.fromDate(expiry));
      expect(data['quantity'], 2);
      expect(data.keys, isNot(contains('addedAtMs')));
    });

    test('a row that was not emptied keeps its own dates', () async {
      final f = FakeFirebaseFirestore();
      await _weekDoc(f).set({'revId': 'rev0', 'entries': <Object>[]});
      final own = Timestamp.fromDate(DateTime.utc(2026, 12, 19));
      await _pantry(f).doc('p1').set({
        'ingredientName': 'Mjölk',
        'quantity': 1,
        'addedAt': own,
      });

      final data = await undo(f, take(emptied: false));

      expect(data['addedAt'], own);
      expect(data.containsKey('expiryDate'), isFalse);
      expect(data['quantity'], 3);
    });

    test(
      'a take stored without the date keys still puts the row back',
      () async {
        final f = FakeFirebaseFirestore();
        await _weekDoc(f).set({'revId': 'rev0', 'entries': <Object>[]});

        final data = await undo(f, take(emptied: true, dates: false));

        expect(data['ingredientName'], 'Mjölk');
        expect(data['quantity'], 2);
        expect(data.containsKey('addedAt'), isFalse);
        expect(data.containsKey('expiryDate'), isFalse);
      },
    );
  });

  test('an earlier cook leaves a later lastCookedAt as it is', () async {
    final f = FakeFirebaseFirestore();
    await _seed(f);
    final later = DateTime.utc(2026, 12, 20, 17);
    await _recipe(f, 'alice', 'r1').update({
      'core.lastCookedAt': Timestamp.fromDate(later),
    });
    await _as(f, 'alice').settle(
      userId: 'alice',
      week: _target,
      auto: true,
      pantryHouseholdId: _hid,
      takes: const [],
      cooks: [
        WeekReviewCook(
          eventId: 'e1',
          recipeId: 'r1',
          cookedAt: DateTime.utc(2026, 12, 15, 17),
          bumpsRecipe: true,
          previousLastCookedAt: later,
        ),
      ],
      onLateRefusal: (_) {},
    );
    final core =
        (await _recipe(f, 'alice', 'r1').get()).data()!['core']
            as Map<String, dynamic>;
    expect(core['cookCount'], 4);
    expect((core['lastCookedAt'] as Timestamp).toDate().toUtc(), later);
  });

  test('undo puts back the earlier lastCookedAt', () async {
    final f = FakeFirebaseFirestore();
    await _seed(f);
    final earlier = DateTime.utc(2026, 12, 1, 17);
    await _as(f, 'alice').undo(
      userId: 'alice',
      week: _target,
      pantryHouseholdId: _hid,
      takes: const [],
      eventIds: const ['e1'],
      unbumps: [
        WeekReviewUnbump(recipeId: 'r1', eventId: 'e1', lastCookedAt: earlier),
      ],
    );
    final core =
        (await _recipe(f, 'alice', 'r1').get()).data()!['core']
            as Map<String, dynamic>;
    expect((core['lastCookedAt'] as Timestamp).toDate().toUtc(), earlier);
  });

  test('an own week writes its plan and the own pantry', () async {
    final f = FakeFirebaseFirestore();
    final weekDoc = f
        .collection(FirestoreCollections.weeklyMenuPlans)
        .doc('alice_$_week');
    await weekDoc.set({'entries': <Object>[]});
    final own = f
        .collection(FirestoreCollections.users)
        .doc('alice')
        .collection(FirestoreCollections.pantry);
    await own.doc('p1').set({'ingredientName': 'Mjölk', 'quantity': 5.0});
    await _pantry(
      f,
    ).doc('p1').set({'ingredientName': 'Mjölk', 'quantity': 5.0});
    await _as(f, 'alice').settle(
      userId: 'alice',
      week: const WeekReviewTarget(
        householdId: null,
        ownerId: 'alice',
        weekKey: _week,
        storedRevId: null,
      ),
      auto: true,
      pantryHouseholdId: null,
      takes: const [
        WeekReviewPantryTake(
          itemId: 'p1',
          amount: 2,
          emptiesRow: false,
          row: {},
        ),
      ],
      cooks: const [],
      onLateRefusal: (_) {},
    );
    final week = (await weekDoc.get()).data()!;
    expect((week['review'] as Map)['auto'], isTrue);
    expect(week.containsKey('baseRevId'), isFalse);
    expect((await own.doc('p1').get()).data()!['quantity'], 3.0);
    expect((await _pantry(f).doc('p1').get()).data()!['quantity'], 5.0);
  });

  group('setCookedMark', () {
    test('sets and removes one dish mark on a household week', () async {
      final f = FakeFirebaseFirestore();
      await _seed(f);
      final repo = _as(f, 'teen');
      await repo.setCookedMark(week: _target, entryId: 'd1', cooked: true);
      final marked = (await _weekDoc(f).get()).data()!;
      var cooked = marked['cooked'] as Map;
      expect(cooked.keys, ['d1']);
      expect(marked['baseRevId'], 'rev0');
      expect(marked['revId'], isNot('rev0'));
      expect(cooked['d1'], isA<Timestamp>());

      await repo.setCookedMark(week: _target, entryId: 'd1', cooked: false);
      cooked = (await _weekDoc(f).get()).data()!['cooked'] as Map;
      expect(cooked, isEmpty);
    });

    test('refuses an own week and a signed-out caller', () async {
      final f = FakeFirebaseFirestore();
      await _seed(f);
      expect(
        () => _as(f, 'alice').setCookedMark(
          week: const WeekReviewTarget(
            householdId: null,
            ownerId: 'alice',
            weekKey: _week,
            storedRevId: null,
          ),
          entryId: 'd1',
          cooked: true,
        ),
        throwsArgumentError,
      );
      expect(
        () => _as(f, null).setCookedMark(
          week: _target,
          entryId: 'd1',
          cooked: true,
        ),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });

  test('cookEventsBetween reads only the caller own events in range', () async {
    final f = FakeFirebaseFirestore();
    await _events(f, 'alice').doc('in').set({
      'recipeId': 'r1',
      'cookedAt': Timestamp.fromDate(DateTime.utc(2026, 12, 15)),
    });
    await _events(f, 'alice').doc('out').set({
      'recipeId': 'r1',
      'cookedAt': Timestamp.fromDate(DateTime.utc(2026, 12, 22)),
    });
    final repo = _as(f, 'alice');
    final got = await repo.cookEventsBetween(
      'alice',
      DateTime.utc(2026, 12, 14),
      DateTime.utc(2026, 12, 21),
    );
    expect(got.map((e) => e.recipeId), ['r1']);
    expect(got.single.cookedAt.toUtc(), DateTime.utc(2026, 12, 15));
    expect(
      () => repo.cookEventsBetween(
        'bob',
        DateTime.utc(2026, 12, 14),
        DateTime.utc(2026, 12, 21),
      ),
      throwsA(isA<PermissionDeniedException>()),
    );
  });
}
