library;

// SnapshotMetadata and the Firestore types are faked for a cache-only read.
// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _MockSnapshot extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

class _MockMetadata extends Mock implements SnapshotMetadata {}

final _t0 = DateTime.utc(2026, 1, 1, 12);
final _t1 = DateTime.utc(2026, 1, 1, 13);
final _t2 = DateTime.utc(2026, 1, 1, 14);

void main() {
  late FakeFirebaseFirestore firestore;
  late DateTime now;
  late FirebaseIngredientRepository repo;
  late int told;

  Future<void> seed(
    String id,
    String swedish,
    DateTime updatedAt, {
    String? status,
    List<String> aliases = const [],
  }) => firestore.collection(FirestoreCollections.ingredients).doc(id).set({
    'id': id,
    'swedish': swedish,
    'english': id,
    'group': 'spice',
    'properties': <String>[],
    'aliasesSv': aliases,
    'aliasesEn': <String>[],
    'updatedAt': Timestamp.fromDate(updatedAt),
    'status': ?status,
  });

  /// Past the TTL, the next read starts a delta refresh in the background.
  Future<void> refreshByAge() async {
    now = now.add(const Duration(hours: 2));
    await repo.count();
    await pumpEventQueue();
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    now = _t0;
    repo = FirebaseIngredientRepository(firestore: firestore, now: () => now);
    told = 0;
    repo.addCacheInvalidationListener(() => told++);
  });

  test('readAt is the newest server time among the ingredients', () async {
    await seed('a', 'kanel', _t1);
    await seed('b', 'salt', _t0);

    expect((await repo.readAt())!.isAtSameMomentAs(_t1), isTrue);
  });

  test('a removed ingredient is not loaded', () async {
    await seed('a', 'kanel', _t0);
    await seed('b', 'saffran', _t1, status: 'deleted', aliases: ['krokus']);

    expect(await repo.count(), 1);
    expect(await repo.findByName('saffran'), isNull);
    expect(await repo.findByAlias('krokus'), isEmpty);
    expect(await repo.getById('b'), isNull);
    // Its removal is a change these foods are newer than.
    expect((await repo.readAt())!.isAtSameMomentAs(_t1), isTrue);
  });

  test('an ingredient removed since the load leaves every lookup', () async {
    await seed('a', 'kanel', _t0);
    await seed('b', 'saffran', _t0, aliases: ['krokus']);
    expect((await repo.findByName('saffran'))!.id, 'b');

    await seed('b', 'saffran', _t1, status: 'deleted', aliases: ['krokus']);
    await refreshByAge();

    expect(await repo.count(), 1);
    expect(await repo.findByName('saffran'), isNull);
    expect(await repo.findByAlias('krokus'), isEmpty);
    expect(await repo.getById('b'), isNull);
  });

  test('listeners are told once of a delta that changed something, not of an '
      'empty one', () async {
    await seed('a', 'kanel', _t0);
    await repo.count();
    expect(told, 0);

    await refreshByAge();
    expect(told, 0);

    await seed('b', 'saffran', _t1);
    await refreshByAge();
    expect(told, 1);
  });

  test('forceRefresh tells them once, loaded or not', () async {
    await seed('a', 'kanel', _t0);

    await repo.forceRefresh();
    expect(told, 1);

    await repo.forceRefresh();
    expect(told, 2);
  });

  test('refreshTo answers true and raises readAt to the asked time', () async {
    await seed('a', 'kanel', _t0);
    await repo.readAt();

    expect(await repo.refreshTo(_t2), isTrue);
    expect((await repo.readAt())!.isAtSameMomentAs(_t2), isTrue);
  });

  test('readAt does not go back when the newest ingredient is gone', () async {
    await seed('a', 'kanel', _t0);
    await seed('b', 'saffran', _t1);
    await repo.readAt();

    await firestore
        .collection(FirestoreCollections.ingredients)
        .doc('b')
        .delete();
    await repo.forceRefresh();

    expect(await repo.count(), 1);
    expect((await repo.readAt())!.isAtSameMomentAs(_t1), isTrue);
  });

  test('a registry read from the device cache has no time, and refreshTo says '
      'the server did not answer', () async {
    await seed('a', 'kanel', _t1);
    final real = firestore.collection(FirestoreCollections.ingredients);
    final metadata = _MockMetadata();
    when(() => metadata.isFromCache).thenReturn(true);
    final collection = _MockCollection();
    when(() => collection.get()).thenAnswer((_) async {
      final snapshot = _MockSnapshot();
      final docs = (await real.get()).docs;
      when(() => snapshot.docs).thenReturn(docs);
      when(() => snapshot.metadata).thenReturn(metadata);
      return snapshot;
    });
    final offline = _MockFirestore();
    when(
      () => offline.collection(FirestoreCollections.ingredients),
    ).thenReturn(collection);
    final cached = FirebaseIngredientRepository(firestore: offline);

    expect(await cached.count(), 1);
    expect(await cached.readAt(), isNull);
    expect(await cached.refreshTo(_t2), isFalse);
    expect(await cached.readAt(), isNull);
  });
}
