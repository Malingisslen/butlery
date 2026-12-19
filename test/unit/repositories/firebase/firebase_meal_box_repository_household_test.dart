/// BUT-2561: the household's boxes under
/// `households/{hid}/household_meal_boxes`. FakeFirebaseFirestore's
/// `runTransaction` is a passthrough with no isolation, so what is proved here
/// is that the transactional writes act on the STORED state and stamp the
/// writer; two concurrent writers are the emulator lane's to prove.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/firebase/firebase_meal_box_repository.dart';
import 'package:butlery/repositories/interfaces/meal_box_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _hid = 'h1';
final _today = DateTime(2026, 1, 10, 12);

FirebaseMealBoxRepository _as(FakeFirebaseFirestore firestore, String uid) {
  final auth = FakeAuthRepository();
  auth.setAuthState(
    user: FakeUser(uid: uid),
    userId: uid,
    isAuthenticated: true,
  );
  return FirebaseMealBoxRepository.household(
    _hid,
    firestore: firestore,
    authRepository: auth,
  );
}

CollectionReference<Map<String, dynamic>> _boxes(FakeFirebaseFirestore f) =>
    f.collection('households').doc(_hid).collection('household_meal_boxes');

final _seededAt = Timestamp.fromDate(DateTime(2025, 11, 1));

Future<MealBox> _seed(
  FakeFirebaseFirestore f,
  String id, {
  int count = 5,
  Map<String, int> takes = const {},
  String by = 'u-other',
  DateTime? updatedAt,
}) async {
  final data = {
    'recipeTitle': 'Köttbullar',
    'location': 'fridge',
    'storedOn': Timestamp.fromDate(DateTime(2025, 12, 1)),
    'count': count,
    if (takes.isNotEmpty) 'takes': takes,
    'updatedAt': updatedAt == null ? _seededAt : Timestamp.fromDate(updatedAt),
    'updatedBy': by,
  };
  await _boxes(f).doc(id).set(data);
  return MealBox.fromMap(id, data);
}

Future<Map<String, dynamic>?> _data(FakeFirebaseFirestore f, String id) async =>
    (await _boxes(f).doc(id).get()).data();

MealBox _newBox() => MealBox(
  id: '',
  recipeId: 'r1',
  recipeTitle: 'Gryta',
  location: MealBoxLocation.freezer,
  storedOn: DateTime(2026, 1, 2),
  count: 3,
);

void main() {
  late FakeFirebaseFirestore firestore;
  late FirebaseMealBoxRepository alice;
  late FirebaseMealBoxRepository bob;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    alice = _as(firestore, 'alice');
    bob = _as(firestore, 'bob');
  });

  group('writes carry the writer', () {
    test('add goes to the household and stamps updatedBy', () async {
      final id = await alice.add(_newBox());

      final data = (await _data(firestore, id))!;
      expect(data['updatedBy'], 'alice');
      expect(data.containsKey('updatedAt'), isTrue);
      expect(data['recipeTitle'], 'Gryta');
      final own = await firestore
          .collection('users')
          .doc('alice')
          .collection('meal_boxes')
          .get();
      expect(own.docs, isEmpty);
    });

    test('the stepper adds to the stored count and names the writer', () async {
      await _seed(firestore, 'b1', count: 5);

      await alice.adjustCount('b1', 1);
      await bob.adjustCount('b1', 1);

      final data = (await _data(firestore, 'b1'))!;
      expect(data['count'], 7);
      expect(data['updatedBy'], 'bob');
    });

    test('setCount and setStoredOn name the writer, delete removes', () async {
      await _seed(firestore, 'b1');
      await alice.setCount('b1', 2);
      expect((await _data(firestore, 'b1'))!['updatedBy'], 'alice');
      await bob.setStoredOn('b1', DateTime(2026, 1, 3));
      expect((await _data(firestore, 'b1'))!['updatedBy'], 'bob');
      await bob.delete('b1');
      expect(await _data(firestore, 'b1'), isNull);
    });

    test('a move stamps the new box and the kept source', () async {
      final box = await _seed(
        firestore,
        'b1',
        count: 4,
        takes: {'2026-01-20': 1},
      );

      final id = await alice.move(box, MealBoxLocation.freezer, _today);

      expect((await _data(firestore, id))!['updatedBy'], 'alice');
      expect((await _data(firestore, 'b1'))!['updatedBy'], 'alice');
    });

    test('the list reads up to 300 boxes, not the own 200', () async {
      for (var i = 0; i < 305; i++) {
        await _boxes(firestore).doc('b$i').set({
          'recipeTitle': 'x',
          'location': 'fridge',
          'storedOn': _seededAt,
          'count': 1,
        });
      }

      expect(await alice.list(), hasLength(300));
    });

    test('the take map and ref name the household and the writer', () {
      final take = MealBoxTake(
        boxId: 'b1',
        key: '2026-01-12',
        portions: 1,
        recipeId: 'r',
        recipeTitle: 'T',
        location: MealBoxLocation.fridge,
        storedOn: DateTime(2026),
      );
      final ref = FirebaseMealBoxRepository.takeRef(
        firestore,
        'alice',
        take,
        householdId: _hid,
      );
      expect(ref.path, 'households/h1/household_meal_boxes/b1');
      expect(
        FirebaseMealBoxRepository.takeWriteMap(
          take,
          writerId: 'alice',
        )['updatedBy'],
        'alice',
      );
      expect(
        FirebaseMealBoxRepository.takeWriteMap(take).containsKey('updatedBy'),
        isFalse,
      );
      expect(
        FirebaseMealBoxRepository.takeRef(firestore, 'alice', take).path,
        'users/alice/meal_boxes/b1',
      );
    });
  });

  group('tidy', () {
    const grace = Duration(days: 30);

    test('folds on the stored state and leaves updatedAt as stored', () async {
      final shown = await _seed(
        firestore,
        'b1',
        count: 5,
        takes: {'2026-01-05': 2, '2026-01-20': 1},
      );

      final tidied = await alice.tidy(shown, today: _today, emptyGrace: grace);

      expect(tidied!.count, 3);
      expect(tidied.takes, {'2026-01-20': 1});
      final data = (await _data(firestore, 'b1'))!;
      expect(data['count'], 3);
      expect(data['takes'], {'2026-01-20': 1});
      expect(data['updatedBy'], 'alice');
      expect(data['updatedAt'], _seededAt);
    });

    test(
      'a tidy from a stale copy folds the take onto what another member stored',
      () async {
        final stale = await _seed(
          firestore,
          'b1',
          count: 5,
          takes: {'2026-01-05': 2},
        );
        // Another member adds a box after the screen showed `stale`.
        await bob.adjustCount('b1', 1);
        expect((await _data(firestore, 'b1'))!['count'], 6);

        final tidied = await alice.tidy(
          stale,
          today: _today,
          emptyGrace: grace,
        );

        expect((await _data(firestore, 'b1'))!['count'], 4);
        expect(tidied!.count, 4);
      },
    );

    test('a box with nothing to do is not written', () async {
      final box = await _seed(
        firestore,
        'b1',
        count: 2,
        takes: {'2026-01-20': 1},
      );

      final tidied = await alice.tidy(box, today: _today, emptyGrace: grace);

      expect(tidied, same(box));
      expect((await _data(firestore, 'b1'))!['updatedBy'], 'u-other');
    });

    test(
      'a box empty for the grace is deleted, one emptied now is kept',
      () async {
        final old = await _seed(firestore, 'old', count: 0);
        expect(await alice.tidy(old, today: _today, emptyGrace: grace), isNull);
        expect(await _data(firestore, 'old'), isNull);

        final folded = await _seed(
          firestore,
          'folded',
          count: 1,
          takes: {'2026-01-05': 1},
        );
        final kept = await alice.tidy(folded, today: _today, emptyGrace: grace);
        expect(kept!.count, 0);
        expect(await _data(firestore, 'folded'), isNotNull);
      },
    );

    test('an empty box is deleted at 31 days and kept at 29', () async {
      final stale = await _seed(
        firestore,
        'stale',
        count: 0,
        updatedAt: _today.subtract(const Duration(days: 31)),
      );
      final recent = await _seed(
        firestore,
        'recent',
        count: 0,
        updatedAt: _today.subtract(const Duration(days: 29)),
      );

      expect(await alice.tidy(stale, today: _today, emptyGrace: grace), isNull);
      expect(await _data(firestore, 'stale'), isNull);
      expect(
        await alice.tidy(recent, today: _today, emptyGrace: grace),
        recent,
      );
      expect(await _data(firestore, 'recent'), isNotNull);
    });

    test('a box another phone deleted meanwhile comes back as gone', () async {
      final box = await _seed(
        firestore,
        'b1',
        count: 5,
        takes: {'2026-01-05': 1},
      );
      await _boxes(firestore).doc('b1').delete();

      expect(await alice.tidy(box, today: _today, emptyGrace: grace), isNull);
      expect(await _data(firestore, 'b1'), isNull);
    });
  });

  group('Ångra', () {
    test(
      'restore is refused when another member wrote the box since',
      () async {
        final box = await _seed(firestore, 'b1', by: 'bob');

        await expectLater(
          alice.restore(box),
          throwsA(isA<MealBoxChangedByOtherException>()),
        );
        expect((await _data(firestore, 'b1'))!['updatedBy'], 'bob');
      },
    );

    test('restore puts a deleted box back, stamped, takes included', () async {
      final box = await _seed(firestore, 'b1', takes: {'2026-01-20': 1});
      await _boxes(firestore).doc('b1').delete();

      await alice.restore(box);

      final data = (await _data(firestore, 'b1'))!;
      expect(data['updatedBy'], 'alice');
      expect(data['takes'], {'2026-01-20': 1});

      // Written by the same person since: still theirs to put back.
      await alice.restore(box);
      expect((await _data(firestore, 'b1'))!['updatedBy'], 'alice');
    });

    test('undoMove restores the original and removes the moved box', () async {
      final box = await _seed(
        firestore,
        'b1',
        count: 4,
        takes: {'2026-01-20': 1},
      );
      final movedId = await alice.move(box, MealBoxLocation.freezer, _today);

      await alice.undoMove(box, movedId);

      expect(await _data(firestore, movedId), isNull);
      final back = (await _data(firestore, 'b1'))!;
      expect(back['count'], 4);
      expect(back['takes'], {'2026-01-20': 1});
    });

    test(
      'undoMove is refused when another member changed the moved box',
      () async {
        final box = await _seed(firestore, 'b1', count: 4);
        final movedId = await alice.move(box, MealBoxLocation.freezer, _today);
        await bob.adjustCount(movedId, 1);

        await expectLater(
          alice.undoMove(box, movedId),
          throwsA(isA<MealBoxChangedByOtherException>()),
        );
        expect(await _data(firestore, movedId), isNotNull);
      },
    );

    test('undoMove is refused when the moved box is gone', () async {
      final box = await _seed(firestore, 'b1', count: 4);
      final movedId = await alice.move(box, MealBoxLocation.freezer, _today);
      await bob.delete(movedId);

      await expectLater(
        alice.undoMove(box, movedId),
        throwsA(isA<MealBoxChangedByOtherException>()),
      );
    });
  });
}
