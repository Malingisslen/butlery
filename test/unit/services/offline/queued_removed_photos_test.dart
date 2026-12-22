// BUT-2640: a photo removed offline is named to the server when the queued
// save is sent, so the server can delete the file.
//
// A real in-memory queue; the repository is the mock.

import 'dart:io';

import 'package:butlery/core/storage/drift/app_database.dart';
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

const _a = 'https://example.com/a.jpg';
const _b = 'https://example.com/b.jpg';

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
    final uploads = Directory.systemTemp.createTempSync('removed_photos_test');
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

  Recipe recipe({String title = 'Laxpudding', List<String>? removed}) {
    final built = RecipeFactory.build(id: 'r1', title: title, createdBy: uid);
    return Recipe(
      core: built.core.copyWith(removedPhotoUrls: removed),
      type: built.type,
    );
  }

  List<Recipe> sentUpdates() => verify(
    () => repository.updateAtRevision(
      captureAny(),
      expectedRev: any(named: 'expectedRev'),
    ),
  ).captured.cast<Recipe>();

  test('a photo removed offline is named when the save is sent', () async {
    await storage.saveRecipeForUser(recipe(removed: [_a]), uid);

    await pass();

    expect(sentUpdates().single.core.removedPhotoUrls, [_a]);
  });

  test('an edit saved over the unsent one, read back without the photo, '
      'still names it', () async {
    await storage.saveRecipeForUser(recipe(removed: [_a]), uid);
    final readBack = await storage.getRecipeForUser('r1', uid);
    expect(readBack!.core.removedPhotoUrls, isNull);
    await storage.saveRecipeForUser(readBack.copyWith(title: 'Ny'), uid);

    await pass();

    final sent = sentUpdates().single;
    expect(sent.title, 'Ny');
    expect(sent.core.removedPhotoUrls, [_a]);
  });

  test('two offline removals in a row are both named', () async {
    await storage.saveRecipeForUser(recipe(removed: [_a]), uid);
    await storage.saveRecipeForUser(recipe(removed: [_b]), uid);

    await pass();

    expect(sentUpdates().single.core.removedPhotoUrls, [_a, _b]);
  });

  test('once the server has the write, a later edit names nothing', () async {
    await storage.saveRecipeForUser(recipe(removed: [_a]), uid);
    await pass();
    expect(sentUpdates().single.core.removedPhotoUrls, [_a], reason: 'premise');
    final readBack = await storage.getRecipeForUser('r1', uid);
    await storage.saveRecipeForUser(readBack!.copyWith(title: 'Ny'), uid);

    await pass();

    expect(sentUpdates().single.core.removedPhotoUrls, isNull);
  });
}
