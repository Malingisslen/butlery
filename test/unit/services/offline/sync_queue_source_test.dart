// P4-U19: the real queue source finds the signed-in user the way the sync
// manager does (AuthRepository.currentUserId), not through
// OfflineService.currentUserId, which the app never sets. Otherwise the view
// would say "Allt är sparat" while changes wait.

import 'dart:convert';

import 'package:butlery/core/storage/drift/app_database.dart';
import 'package:butlery/core/storage/drift/tables/sync_queue.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/offline/sync_queue_source.dart';
import 'package:butlery/services/offline/unsent_writes.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/repositories/mock_storage_repository.dart';

class _MockOffline extends Mock implements OfflineService {}

class _MockAuth extends Mock implements AuthRepository {}

void main() {
  late AppDatabase db;
  late _MockOffline offline;
  late _MockAuth auth;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    offline = _MockOffline();
    auth = _MockAuth();
    when(() => offline.isInitialized).thenReturn(true);
    when(() => offline.isOnline).thenReturn(true);
    // As in the shipped app: nothing ever sets it.
    when(() => offline.currentUserId).thenReturn(null);
    when(() => offline.database).thenReturn(db);
    when(() => offline.refreshSyncState()).thenAnswer((_) async {});
    await db.syncQueueDao.enqueue(
      userId: 'u1',
      recipeId: 'r1',
      operation: SyncOperation.update,
      opId: 'op-1',
    );
  });

  tearDown(() => db.close());

  test('counts and changes come from the signed-in user', () async {
    when(() => auth.currentUserId).thenReturn('u1');
    final source = OfflineSyncQueueSource(
      offlineService: () => offline,
      authRepository: () => auth,
      messaging: () => throw StateError('no messaging repository in this test'),
    );

    final counts = await source.watchCounts().first;
    expect(counts.waiting, 1);
    final queue = await source.watchChanges().first;
    expect(queue.total, 1);
    expect(queue.draining.single.id, 'op-1');
  });

  test('nobody signed in reads as nothing waiting', () async {
    when(() => auth.currentUserId).thenReturn(null);
    final source = OfflineSyncQueueSource(
      offlineService: () => offline,
      authRepository: () => auth,
      messaging: () => throw StateError('no messaging repository in this test'),
    );

    expect(await source.watchCounts().first, QueueCounts.empty);
    expect((await source.watchChanges().first).isEmpty, isTrue);
  });

  test('discard acts on the signed-in user', () async {
    when(() => auth.currentUserId).thenReturn('u1');
    final source = OfflineSyncQueueSource(
      offlineService: () => offline,
      authRepository: () => auth,
      messaging: () => throw StateError('no messaging repository in this test'),
    );
    final change = (await source.watchChanges().first).draining.single;

    await source.discard(change);

    expect((await source.watchChanges().first).isEmpty, isTrue);
    verify(() => offline.refreshSyncState()).called(1);
    // BUT-2295: the recipe screens drop the thrown-away local version.
    verify(() => offline.announceRecipeLeftQueue('r1')).called(1);
    verifyNever(() => offline.announceRecipeDropped(any()));
  });

  test('a phone-only recipe thrown away is announced as dropped', () async {
    when(() => auth.currentUserId).thenReturn('u1');
    await db.syncQueueDao.enqueue(
      userId: 'u1',
      recipeId: 'r2',
      operation: SyncOperation.create,
      opId: 'op-2',
    );
    final source = OfflineSyncQueueSource(
      offlineService: () => offline,
      authRepository: () => auth,
      messaging: () => throw StateError('no messaging repository in this test'),
    );
    final change = (await source.watchChanges().first).draining.firstWhere(
      (c) => c.id == 'op-2',
    );
    expect(change.isNeverSyncedRecipe, isTrue);

    await source.discard(change);

    verify(() => offline.announceRecipeDropped('r2')).called(1);
    verifyNever(() => offline.announceRecipeLeftQueue(any()));
  });

  group('Spara som kopia, BUT-2618', () {
    String photo(String name) =>
        'https://firebasestorage.googleapis.com/v0/b/'
        'butlery-prod.firebasestorage.app/o/users%2Fu1%2Frecipes%2F$name'
        '?alt=media&token=t';

    late MockStorageRepository storage;
    late OfflineSyncQueueSource source;

    setUp(() async {
      registerFallbackValue(Uint8List(0));
      when(() => auth.currentUserId).thenReturn('u1');
      when(() => offline.isOnline).thenReturn(false);
      storage = MockStorageRepository();
      when(
        () => storage.uploadImageData(
          imageData: any(named: 'imageData'),
          userId: any(named: 'userId'),
          path: any(named: 'path'),
        ),
      ).thenAnswer((_) async => photo('copied.jpg'));
      when(() => storage.deleteImage(any())).thenAnswer((_) async => true);
      source = OfflineSyncQueueSource(
        offlineService: () => offline,
        authRepository: () => auth,
        messaging: () =>
            throw StateError('no messaging repository in this test'),
        photoCopier: () => RecipePhotoCopier(
          storage: storage,
          client: MockClient(
            (_) async => http.Response.bytes([0xFF, 0xD8, 0xFF, 1], 200),
          ),
          isOnline: () => true,
        ),
      );
      await db.recipeDao.upsertRecipe(
        id: 'r1',
        userId: 'u1',
        recipeJson: jsonEncode(
          RecipeFactory.build(
            id: 'r1',
            createdBy: 'u1',
          ).copyWith(imageUrls: [photo('original.jpg')]).toJson(),
        ),
        needsSync: true,
      );
      await db.syncQueueDao.markPermanentlyFailed('op-1', reason: 'not-found');
    });

    Future<Map<String, List<String>>> storedImages() async => {
      for (final row in await db.select(db.offlineRecipes).get())
        row.id: Recipe.fromJson(
          jsonDecode(row.recipeJson) as Map<String, dynamic>,
        ).imageUrls,
    };

    test('the copy gets its own photo and the original keeps its', () async {
      final change = (await source.watchChanges().first).needsUser.single;

      await source.saveAsCopy(change, copyTitle: (t) => '$t (kopia)');

      final images = await storedImages();
      expect(images.remove('r1'), [photo('original.jpg')]);
      expect(images.values.single, [photo('copied.jpg')]);
    });

    test('another account signing in during the photo copy stops the save, and '
        'the failure stays', () async {
      final change = (await source.watchChanges().first).needsUser.single;
      when(
        () => storage.uploadImageData(
          imageData: any(named: 'imageData'),
          userId: any(named: 'userId'),
          path: any(named: 'path'),
        ),
      ).thenAnswer((_) async {
        when(() => auth.currentUserId).thenReturn('u2');
        return photo('copied.jpg');
      });

      await expectLater(
        source.saveAsCopy(change, copyTitle: (t) => t),
        throwsStateError,
      );

      expect((await storedImages()).keys, ['r1']);
      final queued = await db.select(db.syncQueueEntries).get();
      expect(queued.single.opId, 'op-1');
      expect(queued.single.userId, 'u1');
    });

    test('a copy that could not be saved leaves no file behind', () async {
      final change = (await source.watchChanges().first).needsUser.single;

      await expectLater(
        source.saveAsCopy(change, copyTitle: (_) => throw StateError('no')),
        throwsStateError,
      );

      verify(() => storage.deleteImage(photo('copied.jpg'))).called(1);
      expect((await storedImages()).keys, ['r1']);
    });
  });

  settledTests();
  test(
    'Försök igen on a cook-snap album puts its photos back in the queue',
    () async {
      // Proves: the source hands the signed-in user to the album retry.
      when(() => auth.currentUserId).thenReturn('u1');
      when(() => offline.isOnline).thenReturn(false);
      for (var i = 0; i < 2; i++) {
        await db.uploadQueueDao.queueUpload(
          id: 'photo-$i',
          userId: 'u1',
          localPath: '/p$i.jpg',
          targetPath: 'users/u1/recipes',
          fileSizeBytes: 1,
          entityId: 'snap-1',
          entityType: SyncQueueEntityType.cookSnap,
        );
        await db.uploadQueueDao.markPermanentlyFailed(
          'photo-$i',
          reason: 'retries-exhausted',
        );
      }
      final source = OfflineSyncQueueSource(
        offlineService: () => offline,
        authRepository: () => auth,
        messaging: () =>
            throw StateError('no messaging repository in this test'),
      );
      final album = (await source.watchChanges().first).needsUser.single;

      await source.retry(album);

      final rows = await db.select(db.uploadQueueEntries).get();
      expect(rows.every((r) => !r.permanentlyFailed), isTrue);
      expect((await source.watchChanges().first).needsUser, isEmpty);
    },
  );
}

/// An offline service that can go on- and offline, for watchSettled.
class _Connectivity extends ChangeNotifier implements OfflineService {
  _Connectivity(this._db);

  final AppDatabase _db;
  bool online = false;

  void go(bool value) {
    online = value;
    notifyListeners();
  }

  @override
  bool get isOnline => online;

  @override
  bool get isInitialized => true;

  @override
  AppDatabase get database => _db;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void settledTests() {
  // P6-U08b: conflict notices wait for this.
  group('watchSettled', () {
    late AppDatabase db;
    late _Connectivity connectivity;
    late _MockAuth auth;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      connectivity = _Connectivity(db);
      auth = _MockAuth();
      when(() => auth.currentUserId).thenReturn('u1');
    });
    tearDown(() => db.close());

    test('offline is never settled; online with an empty queue is, even '
        'when nothing in the queue changed', () async {
      final source = OfflineSyncQueueSource(
        offlineService: () => connectivity,
        authRepository: () => auth,
        messaging: () =>
            throw StateError('no messaging repository in this test'),
      );
      final seen = <bool>[];
      final sub = source.watchSettled().listen(seen.add);
      await pumpEventQueue();
      expect(seen, [false]);

      connectivity.go(true);
      await pumpEventQueue();
      expect(seen, [false, true]);
      await sub.cancel();
    });

    test('online with changes waiting is not settled until they are gone; '
        'a permanent failure does not hold it', () async {
      connectivity.online = true;
      await db.syncQueueDao.enqueue(
        userId: 'u1',
        recipeId: 'r1',
        operation: SyncOperation.update,
        opId: 'op-1',
      );
      final source = OfflineSyncQueueSource(
        offlineService: () => connectivity,
        authRepository: () => auth,
        messaging: () =>
            throw StateError('no messaging repository in this test'),
      );
      final seen = <bool>[];
      final sub = source.watchSettled().listen(seen.add);
      await pumpEventQueue();
      expect(seen, [false]);

      await db.syncQueueDao.markPermanentlyFailed('op-1');
      await pumpEventQueue();
      expect(seen, [false, true]);
      await sub.cancel();
    });
  });

  test('unsent writes are asked about again when the connection changes and '
      'when the app\'s own queue changes', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final connectivity = _Connectivity(db);
    final auth = _MockAuth();
    when(() => auth.currentUserId).thenReturn('u1');
    var asked = 0;
    final source = OfflineSyncQueueSource(
      offlineService: () => connectivity,
      authRepository: () => auth,
      messaging: () => throw StateError('no messaging repository in this test'),
      unsentWrites: UnsentWritesProbe(() async => asked++),
    );
    final sub = source.watchUnsentWrites().listen((_) {});
    addTearDown(sub.cancel);
    await pumpEventQueue();
    expect(asked, 1, reason: 'what is already queued is not a change');

    connectivity.go(true);
    await pumpEventQueue();
    expect(asked, 2);

    await db.syncQueueDao.enqueue(
      userId: 'u1',
      recipeId: 'r1',
      operation: SyncOperation.update,
      opId: 'op-1',
    );
    await pumpEventQueue();
    expect(asked, 3);
  });
}
