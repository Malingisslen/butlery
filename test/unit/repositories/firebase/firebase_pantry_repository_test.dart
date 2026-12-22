/// Unit tests for FirebasePantryRepository.
///
/// Pure-Dart; uses FakeFirebaseFirestore.
library;

import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/services/account/export/export_pagination_helper.dart'
    show sanitizeForJson;
import 'package:mocktail/mocktail.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';

const _alice = 'user-alice';

FirebasePantryRepository _repo(FakeFirebaseFirestore firestore) {
  return FirebasePantryRepository(firestore: firestore);
}

PantryItem _item({
  String id = '',
  String? ingredientId,
  String name = 'Mjölk',
  double qty = 1.0,
  String unit = 'l',
  PantryLocation location = PantryLocation.fridge,
  DateTime? expiry,
  DateTime? addedAt,
}) {
  return PantryItem(
    id: id,
    ingredientId: ingredientId,
    ingredientName: name,
    quantity: qty,
    unit: unit,
    location: location,
    expiryDate: expiry,
    addedAt: addedAt ?? DateTime.utc(2026, 1, 1),
  );
}

void main() {
  group('add', () {
    test('auto-assigns id when empty', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      final id = await repo.add(_alice, _item(name: 'Bröd'));

      expect(id, isNotEmpty);
      final doc = await firestore
          .collection('users')
          .doc(_alice)
          .collection('pantry')
          .doc(id)
          .get();
      expect(doc.data()?['ingredientName'], 'Bröd');
    });

    test('uses provided id when set', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);

      final id = await repo.add(_alice, _item(id: 'my-id', name: 'Smör'));

      expect(id, 'my-id');
    });
  });

  // P5-U28: per field, the latest change wins.
  group('updateFields', () {
    Future<Map<String, dynamic>?> read(
      FakeFirebaseFirestore f,
      String id,
    ) async =>
        (await f
                .collection('users')
                .doc(_alice)
                .collection('pantry')
                .doc(id)
                .get())
            .data();

    test(
      'writes only the changed fields plus updatedAt and updatedBy',
      () async {
        final firestore = FakeFirebaseFirestore();
        final repo = _repo(firestore);
        final base = _item(id: 'i1', name: 'Original', qty: 3);
        await repo.add(_alice, base);

        await repo.updateFields(
          _alice,
          'i1',
          base.copyWith(ingredientName: 'Updated').changesFrom(base),
        );

        final data = await read(firestore, 'i1');
        expect(data?['ingredientName'], 'Updated');
        expect(data?['quantity'], 3);
        expect(data?['updatedBy'], _alice);
        expect(data?['updatedAt'], isNotNull);
      },
    );

    test(
      'two devices changing different fields of one row keep both',
      () async {
        final firestore = FakeFirebaseFirestore();
        final repo = _repo(firestore);
        final base = _item(id: 'i1', name: 'Mjölk', qty: 2);
        await repo.add(_alice, base);

        // Both devices start from the same row.
        final phone = base.copyWith(note: 'laktosfri');
        final tablet = base.copyWith(location: PantryLocation.freezer);
        await repo.updateFields(_alice, 'i1', phone.changesFrom(base));
        await repo.updateFields(_alice, 'i1', tablet.changesFrom(base));

        final data = await read(firestore, 'i1');
        expect(data?['note'], 'laktosfri');
        expect(data?['location'], 'freezer');
        expect(data?['ingredientName'], 'Mjölk');
      },
    );

    test('an unknown amount never wipes a known one', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      final base = _item(id: 'i1', qty: 3);
      await repo.add(_alice, base);

      final hasSome = base.copyWith(clearQuantity: true, note: 'har hemma');
      await repo.updateFields(_alice, 'i1', hasSome.changesFrom(base));

      expect((await read(firestore, 'i1'))?['quantity'], 3);
    });

    test('no change writes nothing, not even a timestamp', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      final base = _item(id: 'i1');
      await repo.add(_alice, base);

      await repo.updateFields(_alice, 'i1', base.changesFrom(base));

      expect((await read(firestore, 'i1'))?.containsKey('updatedAt'), isFalse);
    });
  });

  group('adjustQuantity', () {
    test('two partial tick-offs of 2 from 6 leave 2, not 4', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await repo.add(_alice, _item(id: 'i1', qty: 6));

      // "Bocka av 2 av 6" from two devices.
      await repo.adjustQuantity(_alice, 'i1', -2);
      await repo.adjustQuantity(_alice, 'i1', -2);

      final data =
          (await firestore
                  .collection('users')
                  .doc(_alice)
                  .collection('pantry')
                  .doc('i1')
                  .get())
              .data();
      expect(data?['quantity'], 2);
      expect(data?['updatedBy'], _alice);
    });
  });

  // BUT-2140: the edit-sheet save keeps what it replaced, for Återställ.
  group('previous version', () {
    DocumentReference<Map<String, dynamic>> doc(
      FakeFirebaseFirestore f,
      String id,
    ) => f.collection('users').doc(_alice).collection('pantry').doc(id);

    test('is written in the same update as the change', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      final base = _item(id: 'i1', name: 'Mjölk', qty: 2);
      await repo.add(_alice, base);
      final snapshots = <Map<String, dynamic>?>[];
      final sub = doc(
        firestore,
        'i1',
      ).snapshots().listen((s) => snapshots.add(s.data()));
      await pumpEventQueue();
      snapshots.clear();

      final edited = base.copyWith(ingredientName: 'Havremjölk', note: 'ny');
      await repo.updateFields(
        _alice,
        'i1',
        edited.changesFrom(base),
        before: base,
      );
      await pumpEventQueue();
      await sub.cancel();

      // One write: the first snapshot after it already holds both halves.
      expect(snapshots, hasLength(1));
      final data = snapshots.single!;
      expect(data['ingredientName'], 'Havremjölk');
      final previous = data['previous'] as Map<String, dynamic>;
      expect(previous['fields'], {'ingredientName': 'Mjölk', 'note': null});
      expect(previous['at'], isA<Timestamp>());
    });

    test('a missing field is kept as a null marker and read back', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      final base = _item(id: 'i1');
      await repo.add(_alice, base);

      final edited = base.copyWith(note: 'öppnad');
      await repo.updateFields(
        _alice,
        'i1',
        edited.changesFrom(base),
        before: base,
      );

      final read = (await repo.getAll(_alice)).single;
      expect(read.note, 'öppnad');
      expect(read.previous?.fields, {'note': null});
      expect(read.previous!.fields.containsKey('note'), isTrue);
    });

    test('+/− does not touch it', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      final base = _item(id: 'i1', qty: 6);
      await repo.add(_alice, base);
      await repo.updateFields(
        _alice,
        'i1',
        base.copyWith(unit: 'dl').changesFrom(base),
        before: base,
      );
      final kept = (await doc(firestore, 'i1').get()).data()?['previous'];

      await repo.adjustQuantity(_alice, 'i1', -2);
      await repo.adjustQuantity(_alice, 'i1', 1);

      final data = (await doc(firestore, 'i1').get()).data();
      expect(data?['quantity'], 5);
      expect(data?['previous'], kept);
      expect((data?['previous'] as Map)['fields'], {'unit': 'l'});
    });

    test('an update without before leaves it as it is', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      final base = _item(id: 'i1');
      await repo.add(_alice, base);
      await repo.updateFields(
        _alice,
        'i1',
        base.copyWith(note: 'a').changesFrom(base),
        before: base,
      );

      await repo.updateFields(_alice, 'i1', {'unit': 'st'});

      final read = (await repo.getAll(_alice)).single;
      expect(read.unit, 'st');
      expect(read.previous?.fields, {'note': null});
    });

    // Art. 15: the pantry section exports the whole document through
    // sanitizeForJson (content_export_manager.dart), so the version goes with
    // it; it must survive JSON and name nobody.
    test('is in the Art. 15 export as JSON, without a uid', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      final base = _item(id: 'i1', expiry: DateTime.utc(2026, 11, 1));
      await repo.add(_alice, base);
      await repo.updateFields(
        _alice,
        'i1',
        base.copyWith(clearExpiryDate: true).changesFrom(base),
        before: base,
      );

      final exported = await repo.exportAllByUser(_alice);
      final json = sanitizeForJson(exported.single['data']) as Map;
      final previous = json['previous'] as Map;

      expect(previous['at'], isA<String>());
      expect((previous['fields'] as Map)['expiryDate'], isA<String>());
      expect(jsonEncode(previous), isNot(contains(_alice)));
      expect(jsonEncode(json), contains(_alice)); // updatedBy, the control
    });

    test('a timestamp still pending locally reads as now', () async {
      final now = DateTime.utc(2026, 10, 8, 12);
      final item = withClock(
        Clock.fixed(now),
        () => PantryItem.fromMap({
          'ingredientName': 'Mjölk',
          'unit': 'l',
          'location': 'fridge',
          'addedAt': Timestamp.fromDate(DateTime.utc(2026)),
          'previous': const {
            'fields': {'note': null},
            'at': null,
          },
        }, 'i1'),
      );

      expect(item.previous?.at, now);
      expect(item.previous!.isRestorableAt(now), isTrue);
    });
  });

  group('nullable quantity', () {
    test('an item without an amount is stored, read back and exported as '
        'null', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await repo.add(
        _alice,
        _item(id: 'i1', name: 'Salt').copyWith(clearQuantity: true),
      );

      final item = (await repo.getAll(_alice)).single;
      expect(item.quantity, isNull);
      expect(item.formattedQuantity, isEmpty);

      final exported = await repo.exportAllByUser(_alice);
      final data = exported.single['data'] as Map<String, dynamic>;
      expect(data.containsKey('quantity'), isTrue);
      expect(data['quantity'], isNull);
    });
  });

  group('remove', () {
    test('deletes the doc', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await repo.add(_alice, _item(id: 'i1'));

      await repo.remove(_alice, 'i1');

      final doc = await firestore
          .collection('users')
          .doc(_alice)
          .collection('pantry')
          .doc('i1')
          .get();
      expect(doc.exists, isFalse);
    });
  });

  // H-39: Ångra after a check-off may only delete a household row the caller
  // wrote last. The fake's transaction is a passthrough, so nothing here
  // proves atomicity.
  group('household remove with requireOwnLastChange', () {
    late FakeFirebaseFirestore db;
    late FirebasePantryRepository repo;
    const path = 'households/h1/household_pantry/p1';

    setUp(() async {
      db = FakeFirebaseFirestore();
      repo = FirebasePantryRepository.household(
        'h1',
        currentUserId: () => _alice,
        firestore: db,
      );
      await repo.add(_alice, _item(id: 'p1'));
    });

    test('deletes a row the caller wrote last', () async {
      await repo.remove(_alice, 'p1', requireOwnLastChange: true);

      expect((await db.doc(path).get()).exists, isFalse);
    });

    test('refuses a row another member wrote last and leaves it', () async {
      await db.doc(path).update({'updatedBy': 'user-bob'});

      await expectLater(
        repo.remove(_alice, 'p1', requireOwnLastChange: true),
        throwsA(isA<PantryRowChangedByOtherException>()),
      );
      expect((await db.doc(path).get()).exists, isTrue);
    });

    test('refuses a row that is already gone', () async {
      await db.doc(path).delete();

      await expectLater(
        repo.remove(_alice, 'p1', requireOwnLastChange: true),
        throwsA(isA<PantryRowChangedByOtherException>()),
      );
    });

    test('a plain remove still deletes another member\'s row', () async {
      await db.doc(path).update({'updatedBy': 'user-bob'});

      await repo.remove(_alice, 'p1');

      expect((await db.doc(path).get()).exists, isFalse);
    });

    test('in an own pantry the flag changes nothing: a gone row is no '
        'refusal', () async {
      final own = _repo(db);

      await expectLater(
        own.remove(_alice, 'missing', requireOwnLastChange: true),
        completes,
      );
    });
  });

  group('getAll', () {
    test('returns all items for user', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await repo.add(_alice, _item(id: 'i1', name: 'A'));
      await repo.add(_alice, _item(id: 'i2', name: 'B'));

      final items = await repo.getAll(_alice);

      expect(items.map((i) => i.id).toSet(), {'i1', 'i2'});
    });

    test('returns empty when no items', () async {
      final repo = _repo(FakeFirebaseFirestore());
      expect(await repo.getAll(_alice), isEmpty);
    });
  });

  group('watchAll', () {
    test('emits current items as stream', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await repo.add(_alice, _item(id: 'i1', name: 'A'));

      final first = await repo.watchAll(_alice).first;
      expect(first.length, 1);
      expect(first.first.id, 'i1');
    });
  });

  group('watchAllWithSource', () {
    test('emits the current items together with a fromCache flag', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await repo.add(_alice, _item(id: 'i1', name: 'A'));

      final first = await repo.watchAllWithSource(_alice).first;

      expect(first.items.map((i) => i.id), ['i1']);
      expect(first.fromCache, isA<bool>());
    });

    test('a row added later arrives in a later snapshot', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await repo.add(_alice, _item(id: 'i1', name: 'A'));

      final seen = <Set<String>>[];
      final sub = repo
          .watchAllWithSource(_alice)
          .listen((s) => seen.add(s.items.map((i) => i.id).toSet()));
      await Future<void>.delayed(Duration.zero);
      await repo.add(_alice, _item(id: 'i2', name: 'B'));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(seen.first, {'i1'});
      expect(seen.last, {'i1', 'i2'});
    });
  });

  group('exportAllByUser', () {
    test('returns items as id+data maps', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      await repo.add(_alice, _item(id: 'i1', name: 'Mjölk'));
      await repo.add(_alice, _item(id: 'i2', name: 'Bröd'));

      final export = await repo.exportAllByUser(_alice);
      expect(export.length, 2);
      expect(export.first.containsKey('id'), isTrue);
      expect(export.first.containsKey('data'), isTrue);
    });

    test('respects maxDocuments limit', () async {
      final firestore = FakeFirebaseFirestore();
      final repo = _repo(firestore);
      for (var i = 0; i < 5; i++) {
        await repo.add(_alice, _item(id: 'i$i', name: 'Item$i'));
      }

      final export = await repo.exportAllByUser(_alice, maxDocuments: 3);
      expect(export.length, 3);
    });
  });

  group('household write the server refuses', () {
    Future<bool> refusalIsAudited(String code) async {
      final audit = _MockAudit();
      when(
        () => audit.logPermissionCheck(
          userId: any(named: 'userId'),
          operation: any(named: 'operation'),
          resourceType: any(named: 'resourceType'),
          resourceId: any(named: 'resourceId'),
          granted: any(named: 'granted'),
          metadata: any(named: 'metadata'),
        ),
      ).thenAnswer((_) async {});
      final repo = FirebasePantryRepository.household(
        'h1',
        currentUserId: () => _alice,
        auditRepository: audit,
        firestore: _RefusingFirestore(code),
      );

      await expectLater(
        repo.add(_alice, _item()),
        throwsA(isA<FirebaseException>()),
      );

      return verify(
            () => audit.logPermissionCheck(
              userId: _alice,
              operation: 'add',
              resourceType: any(named: 'resourceType'),
              resourceId: any(named: 'resourceId'),
              granted: false,
              metadata: any(named: 'metadata'),
            ),
          ).callCount ==
          1;
    }

    test('a permission refusal leaves an audit row', () async {
      expect(await refusalIsAudited('permission-denied'), isTrue);
    });
  });

  test('a failure that is no refusal leaves no audit row', () async {
    final audit = _MockAudit();
    final repo = FirebasePantryRepository.household(
      'h1',
      currentUserId: () => _alice,
      auditRepository: audit,
      firestore: _RefusingFirestore('unavailable'),
    );

    await expectLater(
      repo.add(_alice, _item()),
      throwsA(isA<FirebaseException>()),
    );

    verifyNever(
      () => audit.logPermissionCheck(
        userId: any(named: 'userId'),
        operation: any(named: 'operation'),
        resourceType: any(named: 'resourceType'),
        resourceId: any(named: 'resourceId'),
        granted: any(named: 'granted'),
        metadata: any(named: 'metadata'),
      ),
    );
  });
}

class _MockAudit extends Mock implements FirebaseAuditRepository {}

class _RefusingFirestore extends Fake implements FirebaseFirestore {
  _RefusingFirestore(this.code);

  final String code;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      throw FirebaseException(plugin: 'cloud_firestore', code: code);
}
