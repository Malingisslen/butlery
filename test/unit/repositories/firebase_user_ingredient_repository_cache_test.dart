// BUT-2483 0c: a user's own ingredients are read from Firestore once per
// session, and a recipe's parallel lookups share that one read.

// Wrapping the fake store to count reads means implementing its sealed types.
// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/firebase/firebase_user_ingredient_repository.dart';

import '../../infrastructure/factories/mock_factory.dart';

/// Counts every query `get()` that reaches the store, the billed read the
/// cache exists to avoid. Only the members the repository calls are wrapped.
class _CountingFirestore extends Fake implements FirebaseFirestore {
  _CountingFirestore(this.inner);
  final FakeFirebaseFirestore inner;
  int queryGets = 0;
  bool failNext = false;
  bool offlineNext = false;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _CountingCollection(this, inner.collection(path));
}

class _CountingCollection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _CountingCollection(this.store, this.inner);
  final _CountingFirestore store;
  final CollectionReference<Map<String, dynamic>> inner;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _CountingDoc(store, inner.doc(path));

  @override
  Query<Map<String, dynamic>> orderBy(
    Object field, {
    bool descending = false,
  }) => _CountingQuery(store, inner.orderBy(field, descending: descending));
}

class _CountingDoc extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _CountingDoc(this.store, this.inner);
  final _CountingFirestore store;
  final DocumentReference<Map<String, dynamic>> inner;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _CountingCollection(store, inner.collection(path));

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) =>
      inner.set(data, options);
}

class _CountingQuery extends Fake implements Query<Map<String, dynamic>> {
  _CountingQuery(this.store, this.inner);
  final _CountingFirestore store;
  final Query<Map<String, dynamic>> inner;

  @override
  Query<Map<String, dynamic>> limit(int limit) =>
      _CountingQuery(store, inner.limit(limit));

  @override
  Query<Map<String, dynamic>> startAfterDocument(DocumentSnapshot snapshot) =>
      _CountingQuery(store, inner.startAfterDocument(snapshot));

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    store.queryGets++;
    // The server answers with what it held when asked; the answer arrives a
    // tick later, so parallel callers and writes can happen in between.
    final snapshot = await inner.get(options);
    await Future<void>.delayed(Duration.zero);
    if (store.failNext) {
      store.failNext = false;
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    if (store.offlineNext) {
      store.offlineNext = false;
      return _DeviceCacheSnapshot(snapshot);
    }
    return snapshot;
  }
}

/// What an offline get() returns: no error, the documents the device holds,
/// and metadata saying they came from the device cache.
class _DeviceCacheSnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _DeviceCacheSnapshot(this.inner);
  final QuerySnapshot<Map<String, dynamic>> inner;

  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => inner.docs;

  @override
  SnapshotMetadata get metadata => _FromCache();
}

class _FromCache extends Fake implements SnapshotMetadata {
  @override
  bool get isFromCache => true;

  @override
  bool get hasPendingWrites => false;
}

void main() {
  late FakeFirebaseFirestore inner;
  late _CountingFirestore store;
  late FirebaseUserIngredientRepository repo;

  Future<void> seed(String id, String swedish) => inner
      .collection('users')
      .doc('u1')
      .collection('ingredients')
      .doc(id)
      .set(
        IngredientData(
          id: id,
          swedish: swedish,
          english: swedish,
          group: 'other/unknown',
          properties: const {},
          status: 'user-defined',
        ).toFirestore(),
      );

  setUp(() async {
    inner = FakeFirebaseFirestore();
    store = _CountingFirestore(inner);
    repo = FirebaseUserIngredientRepository(
      firestore: store,
      authRepository: MockFactory.createAuthRepository(),
    );
    await seed('user-havredryck', 'havredryck');
  });

  test('a session reads the collection once across many lookups', () async {
    expect(await repo.findByName('u1', 'havredryck'), isNotNull);
    expect(await repo.findByName('u1', 'mjölk'), isNull);
    expect(await repo.findByName('u1', 'smör'), isNull);

    expect(store.queryGets, 1);
  });

  test('parallel lookups of one recipe share a single read', () async {
    final results = await Future.wait([
      for (final name in ['havredryck', 'mjölk', 'smör', 'lök'])
        repo.findByName('u1', name),
    ]);

    expect(results.first?.swedish, 'havredryck');
    expect(store.queryGets, 1);
  });

  test(
    'a failed read is not remembered and the next lookup tries again',
    () async {
      store.failNext = true;
      expect(await repo.findByName('u1', 'havredryck'), isNull);

      expect(await repo.findByName('u1', 'havredryck'), isNotNull);
      expect(store.queryGets, 2);
    },
  );

  test(
    'an answer from the device cache offline is not kept for the session',
    () async {
      store.offlineNext = true;
      expect(await repo.findByName('u1', 'havredryck'), isNotNull);

      expect(await repo.findByName('u1', 'havredryck'), isNotNull);
      expect(store.queryGets, 2);
    },
  );

  test('a created ingredient is found without another read', () async {
    await repo.getAll('u1');
    await repo.create(
      'u1',
      const IngredientData(
        id: 'user-sojagradde',
        swedish: 'sojagrädde',
        english: 'soy cream',
        group: 'other/unknown',
        properties: {},
        status: 'user-defined',
      ),
    );

    expect(await repo.findByName('u1', 'sojagrädde'), isNotNull);
    expect(store.queryGets, 1);
  });

  test(
    'an entry cached by create alone does not count as the whole set',
    () async {
      await repo.create(
        'u1',
        const IngredientData(
          id: 'user-sojagradde',
          swedish: 'sojagrädde',
          english: 'soy cream',
          group: 'other/unknown',
          properties: {},
          status: 'user-defined',
        ),
      );

      expect(await repo.findByName('u1', 'havredryck'), isNotNull);
      expect(store.queryGets, 1);
    },
  );

  test('a write during the first read is not lost from the session', () async {
    final reading = repo.getAll('u1');
    await repo.create(
      'u1',
      const IngredientData(
        id: 'user-sojagradde',
        swedish: 'sojagrädde',
        english: 'soy cream',
        group: 'other/unknown',
        properties: {},
        status: 'user-defined',
      ),
    );
    await reading;

    expect(await repo.findByName('u1', 'sojagrädde'), isNotNull);
    expect(await repo.findByName('u1', 'havredryck'), isNotNull);
  });

  test('clearCache makes the next lookup read again', () async {
    await repo.getAll('u1');
    repo.clearCache('u1');
    await seed('user-ostersas', 'ostronsås');

    expect(await repo.findByName('u1', 'ostronsås'), isNotNull);
    expect(store.queryGets, 2);
  });
}
