/// BUT-2615: what the household repositories say about cache and server.
/// Firestore answers from the cache first, and when the server then confirms
/// the same rows only the metadata changes.
library;
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/firebase/household_shopping_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';

typedef _Json = Map<String, dynamic>;

class _Firestore extends Mock implements FirebaseFirestore {}

class _Collection extends Mock implements CollectionReference<_Json> {}

class _Doc extends Mock implements DocumentReference<_Json> {}

class _Query extends Mock implements Query<_Json> {}

class _Row extends Fake implements QueryDocumentSnapshot<_Json> {
  _Row(this.id, this._data);

  @override
  final String id;
  final _Json _data;

  @override
  _Json data() => {..._data};
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata({required this.isFromCache});

  @override
  final bool isFromCache;
}

class _Snapshot extends Fake implements QuerySnapshot<_Json> {
  _Snapshot(Map<String, _Json> rows, {required bool fromCache})
    : docs = [for (final e in rows.entries) _Row(e.key, e.value)],
      metadata = _Metadata(isFromCache: fromCache);

  @override
  final List<QueryDocumentSnapshot<_Json>> docs;

  @override
  final SnapshotMetadata metadata;
}

/// Answers `snapshots` as Firestore does: a change of metadata alone is sent
/// only to a listener that asked for it.
StreamController<_Snapshot> _answer(Query<_Json> query) {
  final all = StreamController<_Snapshot>.broadcast();
  when(
    () => query.snapshots(includeMetadataChanges: true),
  ).thenAnswer((_) => all.stream);
  when(query.snapshots).thenAnswer(
    (_) => all.stream.distinct(
      (a, b) =>
          a.docs.map((d) => '${d.id}${d.data()}').join() ==
          b.docs.map((d) => '${d.id}${d.data()}').join(),
    ),
  );
  addTearDown(all.close);
  return all;
}

void main() {
  late _Firestore firestore;
  late _Collection collection;

  setUp(() {
    firestore = _Firestore();
    collection = _Collection();
    final doc = _Doc();
    when(() => firestore.collection(any())).thenReturn(collection);
    when(() => collection.doc(any())).thenReturn(doc);
    when(() => doc.collection(any())).thenReturn(collection);
  });

  group('the household list', () {
    const milk = {
      'r1': {'name': 'Mjölk', 'amount': 1, 'bought': false},
    };
    late StreamController<_Snapshot> open;
    late StreamController<_Snapshot> recent;
    late FirebaseHouseholdShoppingRepository repository;
    late List<List<String>> seen;

    setUp(() async {
      final openQuery = _Query();
      final recentQuery = _Query();
      when(
        () => collection.where('bought', isEqualTo: false),
      ).thenReturn(openQuery);
      when(
        () => collection.where(
          'purchasedAt',
          isGreaterThanOrEqualTo: any(named: 'isGreaterThanOrEqualTo'),
        ),
      ).thenReturn(recentQuery);
      open = _answer(openQuery);
      recent = _answer(recentQuery);
      repository = FirebaseHouseholdShoppingRepository(
        'h1',
        currentUserId: () => 'u1',
        currentUserDisplayName: () => 'Namn',
        firestore: firestore,
      );
      seen = [];
      final sub = repository.watch().listen(
        (rows) => seen.add([for (final r in rows) r.name]),
      );
      addTearDown(sub.cancel);
    });

    test('is answered by the server only once the server confirms both '
        'queries, which is no change to the reader', () async {
      open.add(_Snapshot(milk, fromCache: true));
      recent.add(_Snapshot(const {}, fromCache: true));
      await pumpEventQueue();
      expect(seen, [
        ['Mjölk'],
      ]);
      expect(repository.answeredByServer, isFalse);

      open.add(_Snapshot(milk, fromCache: false));
      await pumpEventQueue();
      expect(repository.answeredByServer, isFalse);

      recent.add(_Snapshot(const {}, fromCache: false));
      await pumpEventQueue();
      expect(repository.answeredByServer, isTrue);
      expect(seen, hasLength(1));
    });

    test(
      'still sends a changed row, and asks anew at the next watch',
      () async {
        for (final fromCache in [true, false]) {
          open.add(_Snapshot(milk, fromCache: fromCache));
          recent.add(_Snapshot(const {}, fromCache: fromCache));
        }
        await pumpEventQueue();
        expect(repository.answeredByServer, isTrue);

        open.add(
          _Snapshot(const {
            'r1': {'name': 'Fil', 'amount': 1, 'bought': false},
          }, fromCache: false),
        );
        await pumpEventQueue();
        expect(seen.last, ['Fil']);

        final again = repository.watch().listen((_) {});
        expect(repository.answeredByServer, isFalse);
        recent.add(_Snapshot(const {}, fromCache: false));
        await pumpEventQueue();
        expect(repository.answeredByServer, isFalse);
        await again.cancel();
      },
    );
  });

  test('the pantry sends the server confirming the cached rows with the same '
      'list, and a changed row with a new one', () async {
    _Json row(String name) => {
      'ingredientName': name,
      'quantity': 1,
      'unit': 'st',
      'addedAt': Timestamp.fromDate(DateTime(2026, 12, 16)),
    };
    final rows = _answer(collection);
    final seen = <PantrySnapshot>[];
    final sub = FirebasePantryRepository.household(
      'h1',
      currentUserId: () => 'u1',
      firestore: firestore,
    ).watchAllWithSource('u1').listen(seen.add);

    rows
      ..add(_Snapshot({'p1': row('Mjölk')}, fromCache: true))
      ..add(_Snapshot({'p1': row('Mjölk')}, fromCache: false))
      ..add(_Snapshot({'p1': row('Fil')}, fromCache: false));
    await pumpEventQueue();

    expect([for (final s in seen) s.fromCache], [true, false, false]);
    expect(seen[1].items, same(seen[0].items));
    expect(seen[2].items.single.ingredientName, 'Fil');

    rows.add(
      _Snapshot({'p1': row('Fil'), 'p2': row('Salt')}, fromCache: false),
    );
    await pumpEventQueue();
    expect(
      [for (final i in seen.last.items) i.ingredientName],
      ['Fil', 'Salt'],
    );
    await sub.cancel();
  });
}
