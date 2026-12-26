/// BUT-2486 part 5: the fridge and freezer boxes under
/// `users/{uid}/meal_boxes`. FakeFirebaseFirestore; `serverTimestamp` and
/// `FieldValue.delete` inside `update` are what the fake models, atomicity is
/// not claimed here.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/firebase/firebase_meal_box_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _uid = 'user-alice';

FirebaseMealBoxRepository _repo(FakeFirebaseFirestore firestore) {
  final auth = FakeAuthRepository();
  auth.setAuthState(
    user: FakeUser(uid: _uid),
    userId: _uid,
    isAuthenticated: true,
  );
  return FirebaseMealBoxRepository(firestore: firestore, authRepository: auth);
}

CollectionReference<Map<String, dynamic>> _boxes(FakeFirebaseFirestore f) =>
    f.collection('users').doc(_uid).collection('meal_boxes');

MealBox _box({
  String id = 'ignored',
  int count = 4,
  Map<String, int> takes = const {},
  String? recipeId = 'r1',
}) => MealBox(
  id: id,
  recipeId: recipeId,
  recipeTitle: 'Köttbullar',
  location: MealBoxLocation.freezer,
  storedOn: DateTime(2026, 1, 2),
  count: count,
  takes: takes,
);

void main() {
  late FakeFirebaseFirestore firestore;
  late FirebaseMealBoxRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = _repo(firestore);
  });

  group('add and list', () {
    test(
      'add writes the box under the user\'s meal_boxes and returns its id',
      () async {
        final id = await repo.add(_box());

        final doc = await _boxes(firestore).doc(id).get();
        expect(doc.exists, isTrue);
        final data = doc.data()!;
        expect(data['recipeId'], 'r1');
        expect(data['recipeTitle'], 'Köttbullar');
        expect(data['location'], 'freezer');
        expect(data['count'], 4);
        expect((data['storedOn'] as Timestamp).toDate(), DateTime(2026, 1, 2));
        expect(data.containsKey('updatedAt'), isTrue);
        expect(data.containsKey('takes'), isFalse);
      },
    );

    test('add clamps a count above the ceiling', () async {
      final id = await repo.add(_box(count: 500));

      expect((await _boxes(firestore).doc(id).get()).data()!['count'], 99);
    });

    test('a box with no recipe stores no recipeId', () async {
      final id = await repo.add(_box(recipeId: null));

      expect(
        (await _boxes(firestore).doc(id).get()).data()!.containsKey('recipeId'),
        isFalse,
      );
    });

    test('list returns the boxes that were added, with their ids', () async {
      final a = await repo.add(_box(count: 2));
      final b = await repo.add(_box(count: 3));

      final boxes = await repo.list();

      expect({for (final box in boxes) box.id: box.count}, {a: 2, b: 3});
    });

    test('list does not return another user\'s boxes', () async {
      await firestore
          .collection('users')
          .doc('user-bob')
          .collection('meal_boxes')
          .doc('bobs')
          .set({'recipeTitle': 'x', 'storedOn': Timestamp.now(), 'count': 1});
      final mine = await repo.add(_box());

      expect((await repo.list()).map((b) => b.id), [mine]);
    });
  });

  group('setCount', () {
    test('clamps to 0..99', () async {
      final id = await repo.add(_box());

      await repo.setCount(id, 150);
      expect((await _boxes(firestore).doc(id).get()).data()!['count'], 99);

      await repo.setCount(id, -4);
      expect((await _boxes(firestore).doc(id).get()).data()!['count'], 0);

      await repo.setCount(id, 7);
      expect((await _boxes(firestore).doc(id).get()).data()!['count'], 7);
    });
  });

  group('foldTakes', () {
    Future<String> seed() async {
      final doc = _boxes(firestore).doc('box1');
      await doc.set({
        'recipeTitle': 'Köttbullar',
        'location': 'fridge',
        'storedOn': Timestamp.fromDate(DateTime(2026, 1, 2)),
        'count': 5,
        'takes': {'2026-01-05': 2, '2026-01-06': 1, '2026-01-20': 1},
      });
      return 'box1';
    }

    test(
      'subtracts the eaten portions and removes exactly those keys',
      () async {
        final id = await seed();
        final box = MealBox.fromMap(
          id,
          (await _boxes(firestore).doc(id).get()).data()!,
        );

        await repo.foldTakes(box, ['2026-01-05', '2026-01-06']);

        final data = (await _boxes(firestore).doc(id).get()).data()!;
        expect(data['count'], 2);
        expect(data['takes'], {'2026-01-20': 1});
      },
    );

    test('a key the box does not hold is ignored and writes nothing', () async {
      final id = await seed();
      final box = MealBox.fromMap(
        id,
        (await _boxes(firestore).doc(id).get()).data()!,
      );
      final before = (await _boxes(firestore).doc(id).get()).data()!;

      await repo.foldTakes(box, ['2026-02-01']);

      expect((await _boxes(firestore).doc(id).get()).data(), before);
    });

    test('the count never goes below 0', () async {
      final id = await seed();
      final box = MealBox.fromMap(id, {
        'recipeTitle': 'x',
        'storedOn': Timestamp.now(),
        'count': 1,
        'takes': {'2026-01-05': 2},
      });

      await repo.foldTakes(box, ['2026-01-05']);

      expect((await _boxes(firestore).doc(id).get()).data()!['count'], 0);
    });
  });

  test('delete removes the box', () async {
    final id = await repo.add(_box());

    await repo.delete(id);

    expect((await _boxes(firestore).doc(id).get()).exists, isFalse);
  });

  test(
    'an id that is not a plain document id is refused',
    () async {
      await expectLater(
        () async => repo.setCount('a/b', 1),
        throwsArgumentError,
      );
      await expectLater(() async => repo.delete(''), throwsArgumentError);
      await expectLater(
        () async => repo.foldTakes(
          _box(id: 'a/b', takes: {'2026-01-05': 1}),
          ['2026-01-05'],
        ),
        throwsArgumentError,
      );
    },
  );

  group('takeWriteMap', () {
    final take = MealBoxTake(
      boxId: 'box1',
      key: '2026-01-07',
      portions: 2,
      recipeId: 'r1',
      recipeTitle: 'Köttbullar',
      location: MealBoxLocation.freezer,
      storedOn: DateTime(2026, 1, 2),
    );

    test('names the box in full but never writes a count', () {
      final map = FirebaseMealBoxRepository.takeWriteMap(take);

      expect(map.keys.toSet(), {
        'recipeId',
        'recipeTitle',
        'location',
        'storedOn',
        'takes',
        'updatedAt',
      });
      expect(map['takes'], {'2026-01-07': 2});
    });

    test('leaves recipeId out for a box with no recipe', () {
      final map = FirebaseMealBoxRepository.takeWriteMap(
        MealBoxTake(
          boxId: 'box1',
          key: '2026-01-07',
          portions: 1,
          recipeId: null,
          recipeTitle: 'x',
          location: MealBoxLocation.fridge,
          storedOn: DateTime(2026, 1, 2),
        ),
      );

      expect(map.containsKey('recipeId'), isFalse);
      expect(map.containsKey('count'), isFalse);
    });

    test('a give-back carries the delete sentinel under its key', () {
      final map = FirebaseMealBoxRepository.takeWriteMap(
        MealBoxTake(
          boxId: 'box1',
          key: '2026-01-07',
          portions: null,
          recipeId: 'r1',
          recipeTitle: 'x',
          location: MealBoxLocation.fridge,
          storedOn: DateTime(2026, 1, 2),
        ),
      );

      expect((map['takes'] as Map)['2026-01-07'], isA<FieldValue>());
    });

    test('takeRef refuses an unsafe box id', () {
      expect(
        () => FirebaseMealBoxRepository.takeRef(
          firestore,
          _uid,
          MealBoxTake(
            boxId: 'a/b',
            key: '2026-01-07',
            portions: 1,
            recipeId: null,
            recipeTitle: 'x',
            location: MealBoxLocation.fridge,
            storedOn: DateTime(2026, 1, 2),
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('restore, date and move (part 5b)', () {
    Future<MealBox> stored(MealBox box) async {
      final id = await repo.add(box);
      if (box.takes.isNotEmpty) {
        await _boxes(firestore).doc(id).update({'takes': box.takes});
      }
      final doc = await _boxes(firestore).doc(id).get();
      return MealBox.fromMap(id, doc.data()!);
    }

    test(
      'restore writes a deleted box back under its id, takes included',
      () async {
        final box = await stored(_box(count: 3, takes: {'2026-01-07': 1}));
        await repo.delete(box.id);

        await repo.restore(box);

        final data = (await _boxes(firestore).doc(box.id).get()).data()!;
        expect(data['count'], 3);
        expect(data['takes'], {'2026-01-07': 1});
        expect(data['location'], 'freezer');
      },
    );

    test('restore of a box with no lunches writes no takes key', () {
      final map = FirebaseMealBoxRepository.restoreWriteMap(_box(id: 'a'));
      expect(map.containsKey('takes'), isFalse);
      expect(map.keys.toSet(), {
        'recipeId',
        'recipeTitle',
        'location',
        'storedOn',
        'count',
        'updatedAt',
      });
    });

    test('setStoredOn changes only the date', () async {
      final box = await stored(_box());

      await repo.setStoredOn(box.id, DateTime(2026, 1, 5));

      final data = (await _boxes(firestore).doc(box.id).get()).data()!;
      expect((data['storedOn'] as Timestamp).toDate(), DateTime(2026, 1, 5));
      expect(data['count'], 4);
    });

    test(
      'moving a box with no lunches makes a new box and deletes the old',
      () async {
        final box = await stored(_box(count: 3));

        final movedId = await repo.move(
          box,
          MealBoxLocation.fridge,
          DateTime(2026, 1, 9),
        );

        expect((await _boxes(firestore).doc(box.id).get()).exists, isFalse);
        final moved = (await _boxes(firestore).doc(movedId).get()).data()!;
        expect(moved['location'], 'fridge');
        expect(moved['count'], 3);
        expect((moved['storedOn'] as Timestamp).toDate(), DateTime(2026, 1, 9));
        expect(moved.containsKey('takes'), isFalse);
      },
    );

    test('moving keeps planned lunches on the old box', () async {
      final box = await stored(_box(count: 5, takes: {'2026-01-12': 2}));

      final movedId = await repo.move(
        box,
        MealBoxLocation.fridge,
        DateTime(2026, 1, 9),
      );

      final old = (await _boxes(firestore).doc(box.id).get()).data()!;
      expect(old['count'], 2);
      expect(old['takes'], {'2026-01-12': 2});
      expect(old['location'], 'freezer');
      final moved = (await _boxes(firestore).doc(movedId).get()).data()!;
      expect(moved['count'], 3);
    });

    test('undoMove deletes the new box and restores the old one', () async {
      final box = await stored(_box(count: 3));
      final movedId = await repo.move(
        box,
        MealBoxLocation.fridge,
        DateTime(2026, 1, 9),
      );

      await repo.undoMove(box, movedId);

      expect((await _boxes(firestore).doc(movedId).get()).exists, isFalse);
      final back = (await _boxes(firestore).doc(box.id).get()).data()!;
      expect(back['count'], 3);
      expect(back['location'], 'freezer');
    });

    test(
      'undoMove after a move with lunches gives the old box its count back',
      () async {
        final box = await stored(_box(count: 5, takes: {'2026-01-12': 2}));
        final movedId = await repo.move(
          box,
          MealBoxLocation.fridge,
          DateTime(2026, 1, 9),
        );

        await repo.undoMove(box, movedId);

        expect((await _boxes(firestore).doc(movedId).get()).exists, isFalse);
        final back = (await _boxes(firestore).doc(box.id).get()).data()!;
        expect(back['count'], 5);
        expect(back['takes'], {'2026-01-12': 2});
        expect((await _boxes(firestore).get()).docs, hasLength(1));
      },
    );

    test('the new methods refuse an unsafe id and write nothing', () async {
      final box = await stored(_box(count: 3));
      final unsafe = _box(id: 'a/b', count: 3);

      await expectLater(() async => repo.restore(unsafe), throwsArgumentError);
      await expectLater(
        () async => repo.setStoredOn('a/b', DateTime(2026, 1, 5)),
        throwsArgumentError,
      );
      await expectLater(
        () async =>
            repo.move(unsafe, MealBoxLocation.fridge, DateTime(2026, 1, 9)),
        throwsArgumentError,
      );
      await expectLater(
        () async => repo.undoMove(box, 'a/b'),
        throwsArgumentError,
      );

      final docs = (await _boxes(firestore).get()).docs;
      expect(docs.map((d) => d.id), [box.id]);
      expect(docs.single.data()['count'], 3);
    });
  });

  // BUT-2488: a write that drops `swaps` makes the box read as the recipe is
  // written, which can call food with gluten in it free of gluten.
  group('every write path keeps the swaps the food was cooked with', () {
    const swaps = [
      EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: '0123456789abcdef',
        chosen: '2 dl havregrädde',
      ),
    ];
    const stored = [
      {
        'ingredientIndex': 0,
        'lineHash': '0123456789abcdef',
        'chosen': '2 dl havregrädde',
      },
    ];

    Future<MealBox> added({Map<String, int> takes = const {}}) async {
      final id = await repo.add(
        MealBox(
          id: '',
          recipeId: 'r1',
          recipeTitle: 'Sås',
          location: MealBoxLocation.freezer,
          storedOn: DateTime(2026, 1, 2),
          count: 4,
          swaps: swaps,
        ),
      );
      if (takes.isNotEmpty) {
        await _boxes(firestore).doc(id).update({'takes': takes});
      }
      return (await repo.list()).single;
    }

    Future<Object?> swapsAt(String id) async =>
        (await _boxes(firestore).doc(id).get()).data()!['swaps'];

    test('add, and the box read back', () async {
      final box = await added();

      expect(await swapsAt(box.id), stored);
      expect(box.swaps, swaps);
    });

    test('the take of a lunch, when it writes the box', () async {
      final box = await added();
      final take = MealBoxTake(
        boxId: 'taken',
        recipeId: 'r1',
        key: '2026-01-07',
        portions: 1,
        recipeTitle: 'Sås',
        location: MealBoxLocation.fridge,
        storedOn: DateTime(2026, 1, 2),
        swaps: box.swaps,
      );

      await FirebaseMealBoxRepository.takeRef(
        firestore,
        _uid,
        take,
      ).set(
        FirebaseMealBoxRepository.takeWriteMap(take),
        SetOptions(merge: true),
      );

      expect(await swapsAt('taken'), stored);
    });

    test('a move, with the box emptied or kept, and its Ångra', () async {
      for (final takes in [
        <String, int>{},
        {'2026-01-12': 2},
      ]) {
        final box = await added(takes: takes);

        final movedId = await repo.move(
          box,
          MealBoxLocation.fridge,
          DateTime(2026, 1, 9),
        );
        expect(await swapsAt(movedId), stored);
        if (takes.isNotEmpty) expect(await swapsAt(box.id), stored);

        await repo.undoMove(box, movedId);
        expect(await swapsAt(box.id), stored);
        await repo.delete(box.id);
      }
    });

    test('Ångra of a removal', () async {
      final box = await added();
      await repo.delete(box.id);

      await repo.restore(box);

      expect(await swapsAt(box.id), stored);
    });

    test('tidy, in what it stores and what it hands back', () async {
      final box = await added(takes: {'2026-01-05': 1});

      final tidied = await repo.tidy(
        box,
        today: DateTime(2026, 1, 10),
        emptyGrace: const Duration(days: 30),
      );

      expect(tidied!.count, 3, reason: 'premise: the lunch was folded');
      expect(tidied.swaps, swaps);
      expect(await swapsAt(box.id), stored);
    });
  });

  group('adjustCount and tidy (own boxes)', () {
    final today = DateTime(2026, 1, 10, 12);
    const grace = Duration(days: 30);

    Future<MealBox> seed(
      String id, {
      int count = 5,
      Map<String, int> takes = const {},
      DateTime? updatedAt,
    }) async {
      final data = {
        'recipeTitle': 'Köttbullar',
        'location': 'fridge',
        'storedOn': Timestamp.fromDate(DateTime(2025, 12, 1)),
        'count': count,
        if (takes.isNotEmpty) 'takes': takes,
        if (updatedAt != null) 'updatedAt': Timestamp.fromDate(updatedAt),
      };
      await _boxes(firestore).doc(id).set(data);
      return MealBox.fromMap(id, data);
    }

    test('adjustCount adds the delta to the stored count', () async {
      await seed('b1', count: 5);

      await repo.adjustCount('b1', -2);
      await repo.adjustCount('b1', 1);

      final data = (await _boxes(firestore).doc('b1').get()).data()!;
      expect(data['count'], 4);
      expect(data.containsKey('updatedBy'), isFalse);
    });

    test('tidy folds past lunches and keeps the box for a new grace', () async {
      final box = await seed(
        'b1',
        count: 1,
        takes: {'2026-01-05': 1},
        updatedAt: DateTime(2025, 10, 1),
      );

      final tidied = await repo.tidy(box, today: today, emptyGrace: grace);

      expect(tidied!.count, 0);
      expect(tidied.updatedAt, today);
      expect(
        (await _boxes(firestore).doc('b1').get()).data()!['count'],
        0,
      );
    });

    test('tidy deletes a box empty for longer than the grace', () async {
      final box = await seed('b1', count: 0, updatedAt: DateTime(2025, 11, 1));

      expect(await repo.tidy(box, today: today, emptyGrace: grace), isNull);
      expect((await _boxes(firestore).doc('b1').get()).exists, isFalse);
    });

    test(
      'tidy deletes an empty box 31 days old, keeps one 29 days old',
      () async {
        final stale = await seed(
          'stale',
          count: 0,
          updatedAt: today.subtract(const Duration(days: 31)),
        );
        final recent = await seed(
          'recent',
          count: 0,
          updatedAt: today.subtract(const Duration(days: 29)),
        );

        expect(await repo.tidy(stale, today: today, emptyGrace: grace), isNull);
        expect(
          await repo.tidy(recent, today: today, emptyGrace: grace),
          recent,
        );
        expect((await _boxes(firestore).doc('stale').get()).exists, isFalse);
        expect((await _boxes(firestore).doc('recent').get()).exists, isTrue);
      },
    );

    test('tidy keeps a recently emptied box and a box with food', () async {
      final recent = await seed(
        'r',
        count: 0,
        updatedAt: today.subtract(const Duration(days: 29)),
      );
      final full = await seed(
        'f',
        count: 1,
        updatedAt: today.subtract(const Duration(days: 90)),
      );

      expect(await repo.tidy(recent, today: today, emptyGrace: grace), recent);
      expect(await repo.tidy(full, today: today, emptyGrace: grace), full);
      expect((await _boxes(firestore).get()).docs, hasLength(2));
    });
  });
}
