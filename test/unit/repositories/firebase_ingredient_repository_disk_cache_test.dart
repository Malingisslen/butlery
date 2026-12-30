/// BUT-2801 (F-01): Cold-start disk cache + delta sync for `/ingredients`.
/// Proves that a second cold start with a warm disk cache reads 0 unchanged
/// documents, fetches only documents with `updatedAt > maxUpdatedAt`, ignores
/// corrupt/outdated schema caches, deletes the disk cache on `clearCache()`,
/// and deduplicates concurrent `loadCache()` calls.
library;

import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';

void main() {
  group('FirebaseIngredientRepository disk cache (BUT-2801)', () {
    late FakeFirebaseFirestore firestore;
    String? diskStore;
    var deleteCalls = 0;

    Future<void> seed(
      String id, {
      required String swedish,
      required DateTime updatedAt,
      String status = 'verified',
      List<String> properties = const [],
    }) async {
      await firestore.collection(FirestoreCollections.ingredients).doc(id).set({
        'id': id,
        'swedish': swedish,
        'english': id,
        'group': 'spice',
        'properties': properties,
        'aliasesSv': <String>[],
        'aliasesEn': <String>[],
        'status': status,
        'updatedAt': Timestamp.fromDate(updatedAt),
      });
    }

    FirebaseIngredientRepository makeRepo({
      FakeFirebaseFirestore? fs,
      DateTime Function()? now,
    }) => FirebaseIngredientRepository(
      firestore: fs ?? firestore,
      cacheTtl: const Duration(hours: 1),
      now: now ?? () => DateTime.utc(2026, 1, 1, 12),
      readDiskCache: () async => diskStore,
      writeDiskCache: (json) async => diskStore = json,
      deleteDiskCache: () async {
        deleteCalls++;
        diskStore = null;
      },
    );

    setUp(() {
      firestore = FakeFirebaseFirestore();
      diskStore = null;
      deleteCalls = 0;
    });

    test(
      'cold start #2 hydrates from disk and reads only delta (0 unchanged docs)',
      () async {
        final t0 = DateTime.utc(2026, 1, 1, 12);
        await seed('cinnamon', swedish: 'kanel', updatedAt: t0);
        await seed('cardamom', swedish: 'kardemumma', updatedAt: t0);

        // Cold start #1: full load populates disk cache.
        final repo1 = makeRepo();
        await repo1.loadCache();
        expect(await repo1.count(), 2);
        // Persistence runs unawaited; drain microtasks/event queue.
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(diskStore, isNotNull);

        // Seed an older-than-baseline doc AND a newer delta doc on server.
        // A full reload would pull 'olddoc' in; a delta-only cold start must
        // skip 'olddoc' and only pull 'saffron'.
        await seed(
          'olddoc',
          swedish: 'gammalkrydda',
          updatedAt: DateTime.utc(2026, 1, 1, 11),
        );
        await seed(
          'saffron',
          swedish: 'saffran',
          updatedAt: DateTime.utc(2026, 1, 1, 13),
        );

        // Cold start #2: brand new repository instance, warm disk cache.
        final repo2 = makeRepo();
        await repo2.loadCache();

        expect(await repo2.count(), 3);
        expect((await repo2.findByName('kanel'))!.id, 'cinnamon');
        expect((await repo2.findByName('kardemumma'))!.id, 'cardamom');
        expect((await repo2.findByName('saffran'))!.id, 'saffron');
        // Proves unchanged/older docs were NOT downloaded by a full `.get()`.
        expect(await repo2.findByName('gammalkrydda'), isNull);
      },
    );

    test(
      'cold start #2 with no server changes serves all cached items and fetches 0 docs',
      () async {
        final t0 = DateTime.utc(2026, 1, 1, 12);
        await seed('pepper', swedish: 'peppar', updatedAt: t0);

        final repo1 = makeRepo();
        await repo1.loadCache();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(diskStore, isNotNull);

        // Replace Firestore with an empty instance representing 0 delta hits.
        final emptyFirestore = FakeFirebaseFirestore();
        final repo2 = makeRepo(fs: emptyFirestore);
        await repo2.loadCache();

        expect(await repo2.count(), 1);
        expect((await repo2.findByName('peppar'))!.id, 'pepper');
      },
    );

    test(
      'falls back to full Firestore load on corrupt or outdated cache',
      () async {
        final t0 = DateTime.utc(2026, 1, 1, 12);
        await seed('salt', swedish: 'salt', updatedAt: t0);

        // Corrupt JSON
        diskStore = '{not valid json';
        final repoCorrupt = makeRepo();
        await repoCorrupt.loadCache();
        expect(await repoCorrupt.count(), 1);
        expect((await repoCorrupt.findByName('salt'))!.id, 'salt');

        // Wrong schema version
        diskStore = jsonEncode({
          'version': 999,
          'maxUpdatedAtSeconds': 0,
          'maxUpdatedAtNanoseconds': 0,
          'items': [
            {
              'id': 'stale',
              'swedish': 'gammal',
              'english': 'stale',
              'group': 'x',
            },
          ],
        });
        final repoOldSchema = makeRepo();
        await repoOldSchema.loadCache();
        expect(await repoOldSchema.count(), 1);
        expect((await repoOldSchema.findByName('salt'))!.id, 'salt');
        expect(await repoOldSchema.findByName('gammal'), isNull);
      },
    );

    test('clearCache deletes persisted disk cache', () async {
      final t0 = DateTime.utc(2026, 1, 1, 12);
      await seed('basil', swedish: 'basilika', updatedAt: t0);

      final repo = makeRepo();
      await repo.loadCache();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(diskStore, isNotNull);

      repo.clearCache();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(deleteCalls, 1);
      expect(diskStore, isNull);
    });

    test('concurrent loadCache calls coalesce to a single disk read', () async {
      final t0 = DateTime.utc(2026, 1, 1, 12);
      await seed('thyme', swedish: 'timjan', updatedAt: t0);
      final repo1 = makeRepo();
      await repo1.loadCache();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      var diskReads = 0;
      final gate = Completer<String?>();
      final repo2 = FirebaseIngredientRepository(
        firestore: firestore,
        readDiskCache: () {
          diskReads++;
          return gate.future;
        },
        writeDiskCache: (json) async => diskStore = json,
      );

      final f1 = repo2.loadCache();
      final f2 = repo2.loadCache();
      gate.complete(diskStore);
      await Future.wait([f1, f2]);

      expect(diskReads, 1);
      expect(await repo2.count(), 1);
    });
  });
}
