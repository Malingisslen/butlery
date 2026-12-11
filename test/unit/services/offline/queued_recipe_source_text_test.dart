// Källtext: the offline queue's row is the device JSON
// (`Recipe.toDeviceJson`), so a link import saved before it reaches the
// server still carries its page text when it is sent. Every other reader of
// the row (`Recipe.fromJson`) gets none, and once the server has confirmed a
// write, an edit read back from the device does not send the text again.
// When the owner deletes the stored text, the row loses it, so a write still
// waiting in the queue sends none.
//
// A real in-memory queue; the repository is the mock.

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/storage/drift/app_database.dart';
import 'package:butlery/core/storage/drift/tables/sync_queue.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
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

const _page = 'Laxpudding\n600 g potatis\nSkiva potatisen.';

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
    final uploads = Directory.systemTemp.createTempSync('source_text_test');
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

  Recipe recipe({String title = 'Laxpudding', String? text}) {
    final built = RecipeFactory.build(id: 'r1', title: title, createdBy: uid);
    return Recipe(
      core: built.core.copyWith(sourceText: text),
      type: built.type,
    );
  }

  List<Recipe> sentCreates() => verify(
    () => repository.createOnce(captureAny()),
  ).captured.cast<Recipe>();

  List<Recipe> sentUpdates() => verify(
    () => repository.updateAtRevision(
      captureAny(),
      expectedRev: any(named: 'expectedRev'),
    ),
  ).captured.cast<Recipe>();

  test(
    'an import queued offline sends its page text with the create',
    () async {
      await storage.saveRecipeForUser(
        recipe(text: _page),
        uid,
        operation: SyncOperation.create,
      );

      await pass();

      expect(sentCreates().single.sourceText, _page);
    },
  );

  test('an edit saved over the unsent import, read back without the text, '
      'still sends it', () async {
    await storage.saveRecipeForUser(
      recipe(text: _page),
      uid,
      operation: SyncOperation.create,
    );
    // The edit starts from the device copy, which reads back without text.
    final readBack = await storage.getRecipeForUser('r1', uid);
    expect(readBack!.sourceText, isNull);
    await storage.saveRecipeForUser(
      readBack.copyWith(title: 'Laxpudding med dill'),
      uid,
    );

    await pass();

    final sent = sentCreates().single;
    expect(sent.title, 'Laxpudding med dill');
    expect(sent.sourceText, _page);
  });

  test('once the server has the write, a later edit sends no text', () async {
    await storage.saveRecipeForUser(
      recipe(text: _page),
      uid,
      operation: SyncOperation.create,
    );
    await pass();
    final readBack = await storage.getRecipeForUser('r1', uid);
    await storage.saveRecipeForUser(readBack!.copyWith(title: 'Ny'), uid);

    await pass();

    expect(sentUpdates().single.sourceText, isNull);
    final row = await db.recipeDao.getRecipe('r1', uid);
    expect(
      (jsonDecode(row!.recipeJson) as Map).containsKey(
        RecipeSerialization.deviceSourceTextKey,
      ),
      isFalse,
    );
  });

  test('a recipe without page text puts no text on the row', () async {
    await storage.saveRecipeForUser(
      recipe(),
      uid,
      operation: SyncOperation.create,
    );
    final row = await db.recipeDao.getRecipe('r1', uid);
    expect(row!.recipeJson, isNot(contains('sourceText')));
  });

  test('the readers of the device copy get no text', () async {
    await storage.saveRecipeForUser(
      recipe(text: _page),
      uid,
      operation: SyncOperation.create,
    );
    expect((await storage.getRecipeForUser('r1', uid))!.sourceText, isNull);
    expect(
      (await storage.getRecipesForUser(uid)).single.sourceText,
      isNull,
    );
    expect(
      (await storage.watchRecipesForUser(uid).first).single.sourceText,
      isNull,
    );
  });

  group('the owner deletes the stored text', () {
    Future<Map<String, dynamic>> rowJson(
      String id, {
      String user = uid,
    }) async =>
        jsonDecode((await db.recipeDao.getRecipe(id, user))!.recipeJson)
            as Map<String, dynamic>;

    test('the unsent row loses the text and nothing else', () async {
      await storage.saveRecipeForUser(
        recipe(text: _page),
        uid,
        operation: SyncOperation.create,
      );
      final before = await rowJson('r1');
      expect(before[RecipeSerialization.deviceSourceTextKey], _page);

      await storage.clearQueuedSourceText('r1', uid);

      final after = await rowJson('r1');
      expect(
        after.containsKey(RecipeSerialization.deviceSourceTextKey),
        isFalse,
      );
      expect(
        after,
        Map.of(before)..remove(RecipeSerialization.deviceSourceTextKey),
      );
      expect((await db.recipeDao.getRecipe('r1', uid))!.needsSync, isTrue);
      expect(await storage.hasUnsentWrite('r1', uid), isTrue);
    });

    test('another recipe\'s row and another user\'s row keep theirs', () async {
      final other = RecipeFactory.build(id: 'r2', title: 'Kåldolmar');
      for (final (r, user) in [
        (recipe(text: _page), uid),
        (
          Recipe(
            core: other.core.copyWith(sourceText: _page),
            type: other.type,
          ),
          uid,
        ),
        (recipe(text: _page), 'other_user'),
      ]) {
        await storage.saveRecipeForUser(
          r,
          user,
          operation: SyncOperation.create,
        );
      }
      final r2Before = (await db.recipeDao.getRecipe('r2', uid))!.recipeJson;
      final otherBefore = (await db.recipeDao.getRecipe(
        'r1',
        'other_user',
      ))!.recipeJson;
      expect(r2Before, contains('Skiva potatisen'));
      expect(otherBefore, contains('Skiva potatisen'));

      await storage.clearQueuedSourceText('r1', uid);

      expect(
        (await rowJson('r1')).containsKey(
          RecipeSerialization.deviceSourceTextKey,
        ),
        isFalse,
      );
      expect((await db.recipeDao.getRecipe('r2', uid))!.recipeJson, r2Before);
      expect(
        (await db.recipeDao.getRecipe('r1', 'other_user'))!.recipeJson,
        otherBefore,
      );
    });

    test('no row, or a row without text, is left as it is', () async {
      await storage.clearQueuedSourceText('r1', uid);
      expect(await db.recipeDao.getRecipe('r1', uid), isNull);

      await storage.saveRecipeForUser(
        recipe(),
        uid,
        operation: SyncOperation.create,
      );
      final before = await db.recipeDao.getRecipe('r1', uid);

      await storage.clearQueuedSourceText('r1', uid);

      final after = await db.recipeDao.getRecipe('r1', uid);
      expect(after!.recipeJson, before!.recipeJson);
    });

    test('a queued import sends no text after the delete', () async {
      await storage.saveRecipeForUser(
        recipe(text: _page),
        uid,
        operation: SyncOperation.create,
      );

      await storage.clearQueuedSourceText('r1', uid);
      await pass();

      final sent = sentCreates().single;
      expect(sent.title, 'Laxpudding');
      expect(sent.sourceText, isNull);
    });

    test(
      'an edit saved over it after the delete brings no text back',
      () async {
        await storage.saveRecipeForUser(
          recipe(text: _page),
          uid,
          operation: SyncOperation.create,
        );
        await storage.clearQueuedSourceText('r1', uid);
        final readBack = await storage.getRecipeForUser('r1', uid);
        await storage.saveRecipeForUser(
          readBack!.copyWith(title: 'Laxpudding med dill'),
          uid,
        );

        await pass();

        final sent = sentCreates().single;
        expect(sent.title, 'Laxpudding med dill');
        expect(sent.sourceText, isNull);
      },
    );
  });

  test('clearing the user\'s data (sign-out, account deletion) removes the '
      'queued text', () async {
    await storage.saveRecipeForUser(
      recipe(text: _page),
      uid,
      operation: SyncOperation.create,
    );
    expect(
      (await db.recipeDao.getRecipe('r1', uid))!.recipeJson,
      contains('Skiva potatisen'),
    );

    await storage.clearUserData(uid);

    final rows = await db.select(db.offlineRecipes).get();
    expect(
      rows.where((r) => r.recipeJson.contains('Skiva potatisen')),
      isEmpty,
    );
  });
}
