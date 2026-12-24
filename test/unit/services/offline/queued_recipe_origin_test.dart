// BUT-2660: a kept copy edited, conflicted or created offline still knows
// where it came from when the device sends it and after the next start.
//
// A real in-memory queue; the repository is the mock.

import 'dart:io';

import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/core/storage/drift/app_database.dart';
import 'package:butlery/core/storage/drift/tables/sync_queue.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/trash_repository.dart';
import 'package:butlery/services/offline/offline_sync_manager.dart';
import 'package:butlery/services/offline/offline_user_storage.dart';
import 'package:butlery/services/unified/modules/service_adapters/recipe_service_adapter.dart';
import 'package:clock/clock.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'queue_harness.dart';

class _MockTrashRepository extends Mock implements TrashRepository {}

const _origin = {
  'invitedFromId': 'malins-recipe',
  'copiedFromUserId': 'malin-uid',
  'copiedFromRecipeId': 'malins-public-recipe',
};

void main() {
  const uid = QueueHarness.uid;
  late AppDatabase db;
  late MockRecipeRepository repository;
  late OfflineUserStorage storage;
  late OfflineSyncManager manager;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    QueueHarness.registerFallbacks();
    registerFallbackValue(RecipeFactory.build());
  });

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = MockRecipeRepository();
    when(() => repository.createOnce(any())).thenAnswer((_) async => 0);
    when(
      () => repository.updateAtRevision(
        any(),
        expectedRev: any(named: 'expectedRev'),
      ),
    ).thenAnswer((_) async => 1);
    final trash = _MockTrashRepository();
    // Uploads live outside the documents folder a unit test cannot reach.
    final uploads = Directory.systemTemp.createTempSync('recipe_origin_test');
    addTearDown(() => uploads.deleteSync(recursive: true));
    storage = OfflineUserStorage(
      database: db,
      uploadsRoot: () async => uploads,
    );
    manager = OfflineSyncManager(
      database: db,
      authRepository: FakeAuthRepository()
        ..setAuthState(user: FakeUser(), userId: uid, isAuthenticated: true),
      isOnlineNow: () => false,
      random: MidRandom(),
      onTagRecipe: (id, userId) async {},
      recipeWriter: RecipeServiceAdapter(
        recipeRepository: repository,
        trashRepository: trash,
      ),
      sendTimeout: const Duration(milliseconds: 50),
    );
  });

  tearDown(() async {
    manager.dispose();
    await db.close();
  });

  Future<void> pass() => withClock(
    Clock.fixed(QueueHarness.t0),
    () => manager.syncPendingChanges(isOnline: true),
  );

  Recipe kept({String title = 'Laxpudding', int? rev = 0}) =>
      Recipe.fromMap('r1', {
        ...RecipeFactory.build(
          id: 'r1',
          title: title,
          createdBy: uid,
        ).toFirestore(),
        'rev': rev,
        ..._origin,
      });

  Future<Map<String, dynamic>?> onDevice() async =>
      (await storage.getRecipeForUser('r1', uid))?.core.origin?.toMap();

  test('an offline edit keeps it on the device and through the send', () async {
    await storage.saveRecipeForUser(kept(), uid);
    final readBack = await storage.getRecipeForUser('r1', uid);
    await storage.saveRecipeForUser(readBack!.copyWith(title: 'Ny'), uid);

    await pass();

    final sent =
        verify(
              () => repository.updateAtRevision(
                captureAny(),
                expectedRev: any(named: 'expectedRev'),
              ),
            ).captured.single
            as Recipe;
    expect(sent.title, 'Ny');
    expect(sent.core.origin?.toMap(), _origin);
    expect(await onDevice(), _origin);
  });

  test('a copy created offline is sent with it, also when a later save was '
      'made without', () async {
    await storage.saveRecipeForUser(
      kept(),
      uid,
      operation: SyncOperation.create,
    );
    final without = kept(title: 'Ny')..core.origin = null;
    await storage.saveRecipeForUser(without, uid);

    await pass();

    final sent =
        verify(() => repository.createOnce(captureAny())).captured.single
            as Recipe;
    expect(sent.title, 'Ny');
    expect(sent.core.origin?.toMap(), _origin);
  });

  test('a conflict leaves the server\'s on the device', () async {
    when(
      () => repository.updateAtRevision(
        any(),
        expectedRev: any(named: 'expectedRev'),
      ),
    ).thenThrow(RecipeRevisionConflictException(kept(title: 'Nyare', rev: 5)));
    await storage.saveRecipeForUser(kept()..core.origin = null, uid);

    await pass();

    expect((await storage.getRecipeForUser('r1', uid))?.title, 'Nyare');
    expect(await onDevice(), _origin);
  });
}
