import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/repositories/pantry_router.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';

void main() {
  late FakeFirebaseFirestore db;
  late bool weekOn;
  late bool listOn;
  late HouseholdShareStanding? standing;
  late int lookups;
  late Object? lookupError;
  late HouseholdPantryScope scope;
  late String me;
  late PantryRouter router;

  PantryItem item(String name) => PantryItem(
    id: '',
    ingredientName: name,
    quantity: 1,
    unit: 'st',
    location: PantryLocation.pantry,
    addedAt: DateTime(2026, 12, 16),
  );

  setUp(() {
    db = FakeFirebaseFirestore();
    me = 'u1';
    weekOn = true;
    listOn = true;
    standing = (
      householdId: 'h1',
      shared: true,
      pantryMerged: false,
      mealBoxesMerged: false,
    );
    lookups = 0;
    lookupError = null;
    scope = HouseholdPantryScope(
      weekEnabled: () => weekOn,
      listEnabled: () => listOn,
      standing: (_) async {
        lookups++;
        if (lookupError != null) throw lookupError!;
        return standing;
      },
    );
    router = PantryRouter(
      personal: FirebasePantryRepository(firestore: db),
      scope: () => scope,
      household: (hid) => FirebasePantryRepository.household(
        hid,
        currentUserId: () => me,
        firestore: db,
      ),
    );
  });

  test(
    'one pantry read per session, including concurrent reads, until a write',
    () async {
      weekOn = false;
      final counted = _CountingPantry(db);
      final routed = PantryRouter(
        personal: counted,
        scope: () => scope,
        household: (_) => throw StateError('unexpected household'),
      );
      await Future.wait([for (var i = 0; i < 5; i++) routed.getAll(me)]);
      expect(counted.reads, 1);
      final id = await routed.add(me, item('Ris'));
      final rows = await routed.getAll(me);
      expect(rows.single.ingredientName, 'Ris');
      rows.clear();
      expect(await routed.getAll(me), hasLength(1));
      expect(counted.reads, 2);
      await routed.remove(me, id);
      expect(await routed.getAll(me), isEmpty);
      expect(counted.reads, 3);
      await routed.getAll('u2');
      expect(counted.reads, 4);
      scope.invalidate();
      await routed.getAll('u2');
      expect(counted.reads, 5);
      scope = HouseholdPantryScope(
        weekEnabled: () => false,
        listEnabled: () => false,
        standing: (_) async => null,
      );
      await routed.getAll('u2');
      expect(counted.reads, 6);
    },
  );

  test(
    'five recipe openings share the read, visits and writes refresh it',
    () async {
      weekOn = false;
      final counted = _CountingPantry(db);
      final routed = PantryRouter(
        personal: counted,
        scope: () => scope,
        household: (_) => throw StateError('unexpected household'),
      );
      for (var i = 0; i < 5; i++) {
        expect(await routed.watchPreview(me).first, isEmpty);
      }
      expect(counted.reads, 1);
      final updates = StreamIterator(routed.watchPreview(me));
      addTearDown(updates.cancel);
      expect(await updates.moveNext(), isTrue);
      await routed.add(me, item('Ris'));
      expect(await updates.moveNext(), isTrue);
      expect(updates.current.single.ingredientName, 'Ris');
      expect(counted.reads, 2);
      await FirebasePantryRepository(firestore: db).add(me, item('Lök'));
      routed.refreshPantry();
      expect(await updates.moveNext(), isTrue);
      expect(updates.current, hasLength(2));
      expect(await routed.getAll(me), hasLength(2));
      expect(counted.reads, 3);
    },
  );

  Future<int> ownRows() async =>
      (await db.collection('users/u1/pantry').get()).docs.length;
  Future<List<Map<String, dynamic>>> householdRows() async => [
    for (final d
        in (await db.collection('households/h1/household_pantry').get()).docs)
      d.data(),
  ];

  test(
    'a shared household with both flags on uses its pantry, stamped',
    () async {
      await router.add('u1', item('Mjölk'));
      expect(await ownRows(), 0);
      final rows = await householdRows();
      expect(rows, hasLength(1));
      expect(rows.single['ingredientName'], 'Mjölk');
      expect(rows.single['updatedBy'], 'u1');
      expect(rows.single.containsKey('updatedAt'), isTrue);
    },
  );

  test(
    "Återställ in the household pantry leaves another member's change",
    () async {
      final id = await router.add('u1', item('Mjölk'));
      me = 'u2';
      await router.updateFields('u2', id, {'note': 'öppnad'});
      me = 'u1';
      await expectLater(
        router.updateFields('u1', id, {'note': ''}, requireOwnLastChange: true),
        throwsA(isA<PantryRowChangedByOtherException>()),
      );
      expect((await householdRows()).single['note'], 'öppnad');
      me = 'u2';
      await router.updateFields('u2', id, {
        'note': '',
      }, requireOwnLastChange: true);
      expect((await householdRows()).single['note'], '');
    },
  );

  test(
    "a household row another member changed last survives Ångra's delete",
    () async {
      final id = await router.add('u1', item('Mjölk'));
      final added = (await router.getAll('u1')).single;
      final rows = [PantryRowChange.created(added)];
      me = 'u2';
      await router.updateFields('u2', id, {'note': 'öppnad'});
      me = 'u1';

      await expectLater(
        router.takeBack('u1', rows),
        throwsA(isA<PantryRowChangedByOtherException>()),
      );
      expect(await householdRows(), hasLength(1));

      me = 'u2';
      await router.takeBack('u2', rows);
      expect(await householdRows(), isEmpty);
    },
  );

  test('isHousehold, updateRows and removeRows follow the pantry in '
      'use', () async {
    expect(await router.isHousehold('u1'), isTrue);
    final id = await router.add('u1', item('Mjölk'));
    await router.updateRows('u1', {
      id: {'note': 'öppnad'},
    });
    expect((await householdRows()).single['note'], 'öppnad');
    expect((await householdRows()).single['updatedBy'], 'u1');
    await router.removeRows('u1', await router.getAll('u1'));
    expect(await householdRows(), isEmpty);

    weekOn = false;
    listOn = false;
    expect(await router.isHousehold('u1'), isFalse);
  });

  test('a refused preview reports an error without a read loop', () async {
    final denying = PantryRouter(
      personal: FirebasePantryRepository(firestore: db),
      scope: () => scope,
      household: (hid) => _Denying(hid, db),
    );
    final errors = <Object>[];
    final rows = <List<PantryItem>>[];
    final sub = denying.watchPreview(me).listen(rows.add, onError: errors.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    expect(errors.single, isA<FirebaseException>());
    expect(rows, isEmpty);
    expect(lookups, 1);
    expect(scope.drops, 1);
    scope.invalidate();
    await pumpEventQueue();
    expect(errors, hasLength(2));
    expect(lookups, 2);
  });

  test('an expired preview never reports an empty pantry', () async {
    weekOn = false;
    final old = scope;
    final updates = StreamIterator(router.watchPreview(me));
    addTearDown(updates.cancel);
    expect(await updates.moveNext(), isTrue);
    scope = HouseholdPantryScope(
      weekEnabled: () => false,
      listEnabled: () => false,
      standing: (_) async => null,
    );
    old.invalidate();
    await expectLater(updates.moveNext(), throwsStateError);
  });

  test('a refused household write drops the kept standing', () async {
    final denying = PantryRouter(
      personal: FirebasePantryRepository(firestore: db),
      scope: () => scope,
      household: (hid) => _Denying(hid, db),
    );
    var changes = 0;
    scope.changes.listen((_) => changes++);
    await expectLater(
      denying.add('u1', item('Mjölk')),
      throwsA(isA<FirebaseException>()),
    );
    await pumpEventQueue();
    expect(changes, 1);
    await expectLater(denying.getAll('u1'), throwsA(isA<FirebaseException>()));
    expect(lookups, 2);
  });

  test('a household write naming another account is refused', () async {
    await expectLater(
      router.add('u2', item('Mjölk')),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(await householdRows(), isEmpty);
  });

  test('every write path to the household pantry names the writer', () async {
    final id = await router.add('u1', item('Mjölk'));
    me = 'u2';
    await router.adjustQuantity('u2', id, 1);
    me = 'u1';
    expect((await householdRows()).single['updatedBy'], 'u2');
    await router.updateFields('u1', id, {'note': 'öppnad'});
    expect((await householdRows()).single['updatedBy'], 'u1');
  });

  test(
    'the list flag off keeps an unmerged person on their own pantry',
    () async {
      listOn = false;
      await router.add('u1', item('Mjölk'));
      expect(await ownRows(), 1);
      expect(await householdRows(), isEmpty);
    },
  );

  test(
    'after a merge the household pantry stays with the list flag off',
    () async {
      listOn = false;
      standing = (
        householdId: 'h1',
        shared: false,
        pantryMerged: true,
        mealBoxesMerged: false,
      );
      await router.add('u1', item('Mjölk'));
      expect(await householdRows(), hasLength(1));
    },
  );

  test('a household of one that is not merged uses the own pantry', () async {
    standing = (
      householdId: 'h1',
      shared: false,
      pantryMerged: false,
      mealBoxesMerged: false,
    );
    await router.add('u1', item('Mjölk'));
    expect(await ownRows(), 1);
  });

  test(
    'the household week off reads nothing and uses the own pantry',
    () async {
      weekOn = false;
      standing = (
        householdId: 'h1',
        shared: true,
        pantryMerged: true,
        mealBoxesMerged: false,
      );
      await router.add('u1', item('Mjölk'));
      expect(await ownRows(), 1);
      expect(lookups, 0);
    },
  );

  test('the standing is read once per session', () async {
    await router.add('u1', item('Mjölk'));
    await router.getAll('u1');
    await router.getAll('u1');
    expect(lookups, 1);
  });

  test('an unknown standing fails with the list flag on', () async {
    lookupError = const HouseholdShareStandingUnknownException();
    await expectLater(
      router.getAll('u1'),
      throwsA(isA<HouseholdShareStandingUnknownException>()),
    );
  });

  test(
    'an unknown standing falls back to the own pantry with the flag off',
    () async {
      listOn = false;
      lookupError = const HouseholdShareStandingUnknownException();
      await router.add('u1', item('Mjölk'));
      expect(await ownRows(), 1);
    },
  );

  test('a failed standing is not kept', () async {
    lookupError = StateError('offline');
    await expectLater(router.getAll('u1'), throwsStateError);
    lookupError = null;
    await router.getAll('u1');
    expect(lookups, 2);
  });

  test('the export stays the own pantry', () async {
    await db.collection('users/u1/pantry').add({'ingredientName': 'Salt'});
    final exported = await router.exportAllByUser('u1');
    expect(exported, hasLength(1));
  });

  test('a listener moves to the household pantry after invalidate', () async {
    standing = (
      householdId: 'h1',
      shared: false,
      pantryMerged: false,
      mealBoxesMerged: false,
    );
    await db.collection('users/u1/pantry').add({
      'ingredientName': 'Salt',
      'addedAt': DateTime(2026),
    });
    await db.collection('households/h1/household_pantry').add({
      'ingredientName': 'Mjölk',
      'addedAt': DateTime(2026),
    });
    final seen = <List<String>>[];
    final sub = router
        .watchAll('u1')
        .listen((items) => seen.add([for (final i in items) i.ingredientName]));
    await pumpEventQueue();
    expect(seen.last, ['Salt']);
    standing = (
      householdId: 'h1',
      shared: true,
      pantryMerged: true,
      mealBoxesMerged: false,
    );
    scope.invalidate();
    await pumpEventQueue();
    expect(seen.last, ['Mjölk']);
    await sub.cancel();
  });

  test('signed out (no scope) uses the own pantry', () async {
    final signedOut = PantryRouter(
      personal: FirebasePantryRepository(firestore: db),
      scope: () => null,
      household: (hid) => FirebasePantryRepository.household(
        hid,
        currentUserId: () => me,
        firestore: db,
      ),
    );
    await signedOut.add('u1', item('Mjölk'));
    expect(await ownRows(), 1);
    unawaited(Future<void>.value());
  });

  test('a refused household listener drops the kept standing', () async {
    final refusing = _Denying('h1', db);
    final denying = PantryRouter(
      personal: FirebasePantryRepository(firestore: db),
      scope: () => scope,
      household: (hid) => refusing,
    );
    var changes = 0;
    scope.changes.listen((_) => changes++);
    final errors = <Object>[];
    final sub = denying.watchAll('u1').listen((_) {}, onError: errors.add);
    await pumpEventQueue();

    expect(errors, isNotEmpty);
    expect(changes, 1);
    await sub.cancel();
  });
}

class _CountingPantry extends FirebasePantryRepository {
  _CountingPantry(FakeFirebaseFirestore db) : super(firestore: db);
  int reads = 0;
  @override
  Future<List<PantryItem>> getAll(String userId) {
    reads++;
    return super.getAll(userId);
  }
}

class _Denying extends FirebasePantryRepository {
  _Denying(super.householdId, FirebaseFirestore db)
    : super.household(currentUserId: () => 'u1', firestore: db);

  static Never _deny() => throw FirebaseException(
    plugin: 'cloud_firestore',
    code: 'permission-denied',
  );

  @override
  Future<String> add(String userId, PantryItem item) async => _deny();

  @override
  Future<List<PantryItem>> getAll(String userId) async => _deny();

  // Refuses once: a listener that was dropped is started again at once.
  var _listenerRefused = false;

  @override
  Stream<PantrySnapshot> watchAllWithSource(String userId) {
    if (_listenerRefused) return const Stream.empty();
    _listenerRefused = true;
    return Stream.error(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
  }
}
