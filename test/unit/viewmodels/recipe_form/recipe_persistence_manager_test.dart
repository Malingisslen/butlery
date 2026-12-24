// BUT-1033: RecipePersistenceManager save-flow integration test for
// commitPendingStorageDeletes wiring (BUT-932 follow-up).
//
// The save flow at lib/viewmodels/recipe_form/recipe_persistence_manager.dart:229
// calls `_imageManager.commitPendingStorageDeletes()` *after* the
// addUnifiedRecipe/updateUnifiedRecipe succeeds. Two regression risks:
//
//   1. If the commit fired on save FAILURE, abandoned uploads would get
//      deleted incorrectly (data loss).
//   2. If it didn't fire on save SUCCESS, Storage would accumulate orphan
//      bytes per image-delete-then-save cycle (cost leak).
//
// This file covers both directions through the persistence-manager save
// path; the no-op-on-empty-queue case is already covered at unit level in
// test/unit/viewmodels/recipe_form/recipe_image_deletion_undo_test.dart.

import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'dart:async';
import 'dart:io';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_image_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_permission_manager.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_persistence_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _MockRecipeFormState extends Mock implements RecipeFormState {}

class _MockRecipeImageManager extends Mock implements RecipeImageManager {}

class _MockRecipePermissionManager extends Mock
    implements RecipePermissionManager {}

class _MockOfflineService extends Mock implements OfflineService {}

class _MockUserService extends Mock implements UserService {}

class _MockPersonalRecipeOperations extends Mock
    implements PersonalRecipeOperations {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(RecipeFactory.build());
  });

  late _MockRecipeFormState mockState;
  late _MockRecipeImageManager mockImageManager;
  late _MockRecipePermissionManager mockPermissionManager;
  late MockUnifiedRecipeService mockRecipeService;
  late _MockPersonalRecipeOperations mockPersonalOps;
  late RecipePersistenceManager manager;

  setUp(() {
    mockState = _MockRecipeFormState();
    mockImageManager = _MockRecipeImageManager();
    mockPermissionManager = _MockRecipePermissionManager();
    mockRecipeService = MockUnifiedRecipeService();
    mockPersonalOps = _MockPersonalRecipeOperations();

    mockRecipeService.setRecipeState(
      isInitialized: true,
      personalOperations: mockPersonalOps,
    );

    // Pre-save guards (lines 103-122 in recipe_persistence_manager.dart).
    when(() => mockState.isAutoSaving).thenReturn(false);
    when(() => mockState.isValid).thenReturn(true);
    when(() => mockPermissionManager.canEdit).thenReturn(true);

    // Save-flow state mutators that always fire.
    when(() => mockState.setSaving(any())).thenAnswer((_) {});
    when(() => mockState.setError(any())).thenAnswer((_) {});
    when(() => mockState.clearError()).thenAnswer((_) {});
    when(() => mockState.clearCurrentDraft()).thenAnswer((_) async {});

    // Create-new-recipe branch (isEditing = false → uuid-generated id).
    when(() => mockState.isEditing).thenReturn(false);
    when(() => mockState.startedFromTemplate).thenReturn(false);
    when(
      () => mockState.createRecipe(
        saving: any(named: 'saving'),
        recipeId: any(named: 'recipeId'),
        imageUrls: any(named: 'imageUrls'),
        thumbnailUrl: any(named: 'thumbnailUrl'),
      ),
    ).thenAnswer((invocation) {
      final id = invocation.namedArguments[#recipeId] as String;
      return RecipeFactory.build(id: id, title: 'BUT-1033 fixture');
    });

    // Image manager: nothing pending, no images, no thumbnail. The save
    // path skips the upload block and lands straight on the
    // commitPendingStorageDeletes line.
    when(() => mockImageManager.setActualRecipeId(any())).thenAnswer((_) {});
    when(() => mockImageManager.pendingImages).thenReturn(const []);
    when(() => mockImageManager.validImageUrls).thenReturn(const []);
    when(() => mockImageManager.firstThumbnailUrl).thenReturn(null);
    when(() => mockImageManager.beginSave(any())).thenReturn(const []);
    when(
      () => mockImageManager.commitPendingStorageDeletes(),
    ).thenAnswer((_) async {});

    manager = RecipePersistenceManager(
      recipeService: mockRecipeService,
      state: mockState,
      imageManager: mockImageManager,
      permissionManager: mockPermissionManager,
    );
  });

  group('saveRecipe → commitPendingStorageDeletes (BUT-1033 / BUT-932)', () {
    test(
      'success: commits pending Storage deletes after recipe write',
      () async {
        when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
          (_) async => RecipeOperationResult.success('Recipe saved'),
        );

        final result = await manager.saveRecipe(
          onNotify: () {},
        );

        expect(
          result,
          isNotNull,
          reason: 'happy-path save should return the saved recipe',
        );
        verify(() => mockImageManager.commitPendingStorageDeletes()).called(1);
      },
    );

    test('failure: does NOT commit deletes when recipe write fails', () async {
      // addUnifiedRecipe returns failure → recipe_persistence_manager
      // throws inside safeExecute, which catches and returns null. Line 229
      // (commit) is *past* the throw site, so it must never run — otherwise
      // the user loses Storage bytes they didn't intend to delete.
      when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
        (_) async => RecipeOperationResult.failure('simulated firestore error'),
      );

      final result = await manager.saveRecipe(
        onNotify: () {},
      );

      expect(result, isNull, reason: 'failed save returns null');
      verifyNever(() => mockImageManager.commitPendingStorageDeletes());
    });
  });

  group('a removed photo is named to the server (BUT-2640)', () {
    String own(String path) =>
        'https://firebasestorage.googleapis.com/v0/b/'
        'butlery-prod.firebasestorage.app/o/'
        '${Uri.encodeComponent('users/u1/recipes/$path')}?alt=media&token=t';

    Future<RecipeCore> saveWith({
      required String? thumbnail,
      required List<String> removed,
    }) async {
      final updatedAt = DateTime(2026, 12, 20);
      when(
        () => mockState.createRecipe(
          saving: any(named: 'saving'),
          recipeId: any(named: 'recipeId'),
          imageUrls: any(named: 'imageUrls'),
          thumbnailUrl: any(named: 'thumbnailUrl'),
        ),
      ).thenAnswer((invocation) {
        final built = RecipeFactory.build(
          id: invocation.namedArguments[#recipeId] as String,
        );
        return Recipe(
          core: built.core.copyWith(
            thumbnailUrl: thumbnail,
            updatedAt: updatedAt,
          ),
          type: built.type,
          rev: 7,
        );
      });
      when(() => mockImageManager.validImageUrls).thenReturn([own('b.jpg')]);
      when(() => mockImageManager.beginSave(any())).thenReturn(removed);
      when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
        (_) async => RecipeOperationResult.success('Recipe saved'),
      );

      await manager.saveRecipe(onNotify: () {});

      // Named before the write: afterwards the photos may be on the server.
      final saved =
          verifyInOrder([
                () => mockImageManager.beginSave([own('b.jpg')]),
                () => mockPersonalOps.addUnifiedRecipe(captureAny()),
                () => mockImageManager.commitPendingStorageDeletes(),
              ])[1].captured.single
              as Recipe;
      expect(saved.rev, 7);
      expect(saved.core.updatedAt, updatedAt);
      return saved.core;
    }

    test('the save carries it, and drops its thumbnail', () async {
      final core = await saveWith(
        thumbnail: own('thumbnails/a_thumb.jpg'),
        removed: [own('a.jpg')],
      );

      expect(core.removedPhotoUrls, [own('a.jpg')]);
      expect(core.thumbnailUrl, isNull);
    });

    test('a thumbnail that is the removed photo itself goes too', () async {
      final core = await saveWith(
        thumbnail: own('a.jpg'),
        removed: [own('a.jpg')],
      );

      expect(core.thumbnailUrl, isNull);
    });

    test('the thumbnail of a photo still there stays', () async {
      final core = await saveWith(
        thumbnail: own('thumbnails/b_thumb.jpg'),
        removed: [own('a.jpg')],
      );

      expect(core.thumbnailUrl, own('thumbnails/b_thumb.jpg'));
    });

    test('a save that removes nothing names nothing', () async {
      final core = await saveWith(
        thumbnail: own('thumbnails/a_thumb.jpg'),
        removed: const [],
      );

      expect(core.removedPhotoUrls, isNull);
      expect(core.thumbnailUrl, own('thumbnails/a_thumb.jpg'));
    });
  });

  // BUT-1667. Intent: a save that is still uploading images when the form is
  // disposed must not write a recipe with the user's ingredients stripped.
  //
  // RecipeFormState.dispose() tears down the three FormFieldsManagers, and
  // FormFieldsManager.dispose() clears the field VALUES, not just the
  // controllers. So a save resuming after its image upload would build a
  // recipe with empty ingredient/instruction lists and overwrite the stored
  // one. The `if (_disposed)` bail-outs in saveRecipe exist for exactly this,
  // but were dead until RecipeFormViewModel.dispose() started disposing the
  // persistence manager.
  group('dispose during an in-flight save (BUT-1667)', () {
    test('a save disposed mid-upload writes nothing', () async {
      final uploadGate = Completer<void>();
      var pending = <File>[File('pending.jpg')];

      when(() => mockImageManager.pendingImages).thenAnswer((_) => pending);
      when(
        () => mockImageManager.uploadPendingImagesInBackground(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async {
        await uploadGate.future;
        pending = <File>[];
        return const <String>[];
      });
      when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
        (_) async => RecipeOperationResult.success('Recipe saved'),
      );

      final saving = manager.saveRecipe(
        onNotify: () {},
      );
      // Let the save reach the upload await.
      await Future<void>.delayed(Duration.zero);

      // The user pops the edit route while the upload is still running.
      manager.dispose();
      uploadGate.complete();

      expect(await saving, isNull);
      // Control: the save must have got PAST the top-of-method disposal guard
      // and actually reached the upload. Without this the test also passes when
      // the save bails at the first `if (_disposed)` — a different branch than
      // the post-upload one this test exists to pin.
      verify(
        () => mockImageManager.uploadPendingImagesInBackground(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).called(1);
      // Neither the recipe build nor the write may happen — building from a
      // disposed state is what produced the empty recipe.
      verifyNever(
        () => mockState.createRecipe(
          saving: any(named: 'saving'),
          recipeId: any(named: 'recipeId'),
          imageUrls: any(named: 'imageUrls'),
          thumbnailUrl: any(named: 'thumbnailUrl'),
        ),
      );
      verifyNever(() => mockPersonalOps.addUnifiedRecipe(any()));
      verifyNever(() => mockPersonalOps.updateUnifiedRecipe(any()));
    });
  });

  // BUT-1669 AC2. Two saves overlap when the user double-taps "Spara", or taps
  // it while an auto-save-triggered manual save is still writing. The second
  // call parks on its own Completer, which the in-flight save settles.
  //
  // The pre-fix code polled `_isSaveInProgress` every 100 ms, then completed
  // the same completer a SECOND time (StateError out of saveRecipe), and on the
  // disposed exit handed back a `_lastSaveResult` field holding a PREVIOUS
  // save's recipe — so the UI reported success for a save that never ran.
  group('overlapping saves (BUT-1669)', () {
    // Parks the recipe write on [gate] so a second saveRecipe call arrives
    // while the first is still in flight.
    Completer<RecipeOperationResult> gateTheWrite() {
      final gate = Completer<RecipeOperationResult>();
      when(
        () => mockPersonalOps.addUnifiedRecipe(any()),
      ).thenAnswer((_) => gate.future);
      return gate;
    }

    test(
      'the queued save returns the in-flight save result, and neither throws',
      () async {
        // A completed save first, so a stale-result regression has something
        // wrong to hand back instead of the recipe the queued call waited for.
        when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
          (_) async => RecipeOperationResult.success('Recipe saved'),
        );
        final previous = await manager.saveRecipe(
          onNotify: () {},
        );
        expect(previous, isNotNull);

        final gate = gateTheWrite();

        // saveRecipe runs synchronously up to the gated write, so the flag is
        // already set when the second call lands; the yields only make that
        // explicit.
        final inFlight = manager.saveRecipe(
          onNotify: () {},
        );
        await Future<void>.delayed(Duration.zero);
        final queued = manager.saveRecipe(
          onNotify: () {},
        );
        await Future<void>.delayed(Duration.zero);

        gate.complete(RecipeOperationResult.success('Recipe saved'));

        // Both must SETTLE. Re-inserting `completer.complete(result)` after the
        // `await completer.future` completes the completer twice, which throws
        // StateError('Future already completed') out of the queued call.
        await expectLater(inFlight, completes);
        await expectLater(queued, completes);

        final inFlightResult = await inFlight;
        final queuedResult = await queued;

        // The queued caller gets the recipe the save it waited on produced…
        expect(queuedResult, same(inFlightResult));
        // …and provably not the earlier cycle's recipe.
        expect(queuedResult!.id, isNot(previous!.id));

        // The domain invariant behind AC2: a double-tap on "Spara" must leave
        // ONE new recipe in the cookbook, and the id both callers hand back to
        // the UI must be the id that was actually persisted — the detail route
        // the form pushes on success is keyed on it.
        final written = verify(
          () => mockPersonalOps.addUnifiedRecipe(captureAny()),
        ).captured.cast<Recipe>();
        expect(
          written.map((r) => r.id),
          [previous.id, queuedResult.id],
          reason: 'the overlapping pair wrote exactly one recipe, not two',
        );
      },
    );

    test(
      'a save queued behind an in-flight one resolves to null on dispose',
      () async {
        // Same stale-result trap: a previous successful save exists, so "null"
        // is provably the dispose answer rather than an empty fixture.
        when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
          (_) async => RecipeOperationResult.success('Recipe saved'),
        );
        final previous = await manager.saveRecipe(
          onNotify: () {},
        );
        expect(previous, isNotNull);

        final gate = gateTheWrite();

        final inFlight = manager.saveRecipe(
          onNotify: () {},
        );
        await Future<void>.delayed(Duration.zero);
        final queued = manager.saveRecipe(
          onNotify: () {},
        );
        await Future<void>.delayed(Duration.zero);

        // The user pops the form while the first save is still writing.
        manager.dispose();

        // Must settle rather than hang: dispose() settles every queued waiter.
        // Dropping the map without completing it strands this caller forever and
        // the test times out.
        final queuedResult = await queued;

        // null is the honest answer — this save never ran. Reporting `previous`
        // here is the shipped-success-for-nothing bug the deleted _lastSaveResult
        // field caused.
        expect(queuedResult, isNull);
        expect(queuedResult, isNot(same(previous)));

        gate.complete(RecipeOperationResult.success('Recipe saved'));
        await inFlight;
      },
    );
  });

  // BUT-2161: the recipe is written before the draft is cleared. A cleanup
  // that throws must not report the save as failed: the user would press
  // "Försök igen" and could create a duplicate.
  group('draft cleanup after a save (BUT-2161)', () {
    test('a cleanup that throws still returns the saved recipe', () async {
      when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer(
        (_) async => RecipeOperationResult.success('Recipe saved'),
      );
      when(
        () => mockState.clearCurrentDraft(),
      ).thenAnswer((_) async => throw StateError('prefs unavailable'));

      final result = await manager.saveRecipe(
        onNotify: () {},
      );

      expect(result, isNotNull);
      verify(() => mockState.clearCurrentDraft()).called(1);
      verifyNever(() => mockState.setError(any()));
      verify(() => mockPersonalOps.addUnifiedRecipe(any())).called(1);
    });
  });

  // BUT-2162: an image the network failed while the recipe is saved goes
  // to the offline queue, after the recipe it belongs to. Offline, every
  // upload fails that way.
  group('images the offline queue takes (BUT-2162)', () {
    late _MockOfflineService offline;
    final picked = File('/picked/a.jpg');

    setUp(() {
      offline = _MockOfflineService();
      when(() => offline.isQueueReady).thenReturn(true);
      when(
        () => offline.queueRecipeImage(any(), any(), any()),
      ).thenAnswer((_) async {});
      GetIt.instance.registerSingleton<OfflineService>(offline);
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(DIContainer());
      mockRecipeService.setRecipeState(
        isInitialized: true,
        personalOperations: mockPersonalOps,
        currentUserId: 'u1',
      );
      when(() => mockImageManager.networkFailedImages).thenReturn([picked]);
      when(() => mockImageManager.hasTooLargeImage).thenReturn(false);
      when(
        () => mockImageManager.releaseToOfflineQueue(any()),
      ).thenAnswer((_) {});
      when(
        () => mockPersonalOps.addUnifiedRecipe(any()),
      ).thenAnswer((_) async => RecipeOperationResult.success('Recipe saved'));
    });

    tearDown(() {
      app_provider.ServiceLocator.reset();
      GetIt.instance.unregister<OfflineService>();
    });

    Future<Recipe?> save() => manager.saveRecipe(onNotify: () {});

    test('an image the network failed is queued after the recipe is saved, '
        'and only then leaves the form', () async {
      final result = await save();

      expect(result, isNotNull);
      verifyInOrder([
        () => mockPersonalOps.addUnifiedRecipe(any()),
        () => offline.queueRecipeImage(picked.path, result!.id, 'u1'),
        () => mockImageManager.releaseToOfflineQueue([picked]),
      ]);
      verifyNever(() => mockState.setError(any()));
    });

    // The recipe page opened after the save reads this object: without an
    // owner it treats the maker as a visitor.
    test(
      'a new recipe comes back with the one who saved it as owner',
      () async {
        final result = await save();

        expect(result!.core.createdBy, 'u1');
        expect(result.ownerUid, 'u1');
      },
    );

    test(
      'a failed save keeps the image in the form and queues nothing',
      () async {
        when(
          () => mockPersonalOps.addUnifiedRecipe(any()),
        ).thenAnswer((_) async => RecipeOperationResult.failure('nope'));

        expect(await save(), isNull);
        verifyNever(() => offline.queueRecipeImage(any(), any(), any()));
        verifyNever(() => mockImageManager.releaseToOfflineQueue(any()));
      },
    );

    test(
      'a form closed while the recipe was saved still queues the image',
      () async {
        when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer((
          _,
        ) async {
          manager.dispose();
          return RecipeOperationResult.success('Recipe saved');
        });

        final result = await save();

        verify(
          () => offline.queueRecipeImage(picked.path, result!.id, 'u1'),
        ).called(1);
        verifyNever(() => mockImageManager.releaseToOfflineQueue(any()));
      },
    );

    test('an image the queue cannot take stays in the form, and the recipe '
        'stays saved', () async {
      when(
        () => offline.queueRecipeImage(any(), any(), any()),
      ).thenThrow(const FileSystemException('gone'));

      expect(await save(), isNotNull);
      verifyNever(() => mockState.setError(any()));
      verify(() => mockImageManager.releaseToOfflineQueue(const [])).called(1);
    });

    test('a too-large image stops the save and says why', () async {
      var round = 0;
      when(
        () => mockImageManager.pendingImages,
      ).thenAnswer((_) => round++ < 2 ? [picked] : const []);
      when(
        () => mockImageManager.uploadPendingImagesInBackground(
          any(),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async => const []);
      when(() => mockImageManager.hasTooLargeImage).thenReturn(true);

      expect(await save(), isNull);
      verify(
        () => mockState.setError(AppLocale.current.imageUploadTooLarge('10')),
      ).called(1);
      verifyNever(() => mockPersonalOps.addUnifiedRecipe(any()));
      verifyNever(() => offline.queueRecipeImage(any(), any(), any()));
    });
  });

  // BUT-2293: the queue adds a finished image to the recipe on the device.
  // A form opened before that must not save it away.
  group('an image the queue added while the form was open (BUT-2293)', () {
    late _MockOfflineService offline;
    final opened = RecipeFactory.build(id: 'r1', imageUrls: ['a', 'b']);

    setUp(() {
      offline = _MockOfflineService();
      when(() => offline.isQueueReady).thenReturn(true);
      GetIt.instance.registerSingleton<OfflineService>(offline);
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(DIContainer());
      mockRecipeService.setRecipeState(
        isInitialized: true,
        personalOperations: mockPersonalOps,
        currentUserId: 'u1',
      );
      when(() => mockState.isEditing).thenReturn(true);
      when(() => mockState.originalRecipe).thenReturn(opened);
      when(() => mockImageManager.networkFailedImages).thenReturn(const []);
      when(() => mockImageManager.hasTooLargeImage).thenReturn(false);
      when(
        () => mockImageManager.releaseToOfflineQueue(any()),
      ).thenAnswer((_) {});
      when(
        () => mockPersonalOps.updateUnifiedRecipe(any()),
      ).thenAnswer((_) async => RecipeOperationResult.success('Recipe saved'));
    });

    tearDown(() {
      app_provider.ServiceLocator.reset();
      GetIt.instance.unregister<OfflineService>();
    });

    void onDevice(List<String> imageUrls) {
      when(() => offline.getOfflineRecipeForUser('r1', 'u1')).thenAnswer(
        (_) async => RecipeFactory.build(id: 'r1', imageUrls: imageUrls),
      );
    }

    List<String> savedImages() =>
        verify(
              () => mockState.createRecipe(
                saving: any(named: 'saving'),
                recipeId: 'r1',
                imageUrls: captureAny(named: 'imageUrls'),
                thumbnailUrl: any(named: 'thumbnailUrl'),
              ),
            ).captured.last
            as List<String>;

    Future<Recipe?> save() => manager.saveRecipe(onNotify: () {});

    test(
      'saving an opened shared recipe keeps its members (BUT-2654)',
      () async {
        final shared = RecipeFactory.buildCollaborative(id: 'r1');
        final form = RecipeFormState(initialRecipe: shared);
        addTearDown(form.dispose);
        when(() => offline.getOfflineRecipeForUser('r1', 'u1')).thenAnswer(
          (_) async => null,
        );
        when(() => mockImageManager.validImageUrls).thenReturn(const []);
        final real = RecipePersistenceManager(
          recipeService: mockRecipeService,
          state: form,
          imageManager: mockImageManager,
          permissionManager: mockPermissionManager,
        );

        expect(await real.saveRecipe(onNotify: () {}), isNotNull);

        final written =
            verify(
                  () => mockPersonalOps.updateUnifiedRecipe(captureAny()),
                ).captured.single
                as Recipe;
        expect(written.type, RecipeType.collaborative);
        expect(written.socialData?.memberPermissions?.keys, ['user1', 'user2']);
      },
    );

    test('is kept beside the images the form saves', () async {
      when(() => mockImageManager.validImageUrls).thenReturn(['a']);
      onDevice(['a', 'b', 'queued']);

      expect(await save(), isNotNull);

      expect(savedImages(), ['a', 'queued']);
    });

    test(
      'the device copy gives the thumbnail when the form has none',
      () async {
        when(() => mockImageManager.validImageUrls).thenReturn(['a']);
        when(() => offline.getOfflineRecipeForUser('r1', 'u1')).thenAnswer(
          (_) async =>
              RecipeFactory.build(id: 'r1', imageUrls: ['a', 'queued'])
                ..core.thumbnailUrl = 'queued-thumb',
        );

        await save();

        verify(
          () => mockState.createRecipe(
            saving: any(named: 'saving'),
            recipeId: 'r1',
            imageUrls: any(named: 'imageUrls'),
            thumbnailUrl: 'queued-thumb',
          ),
        ).called(1);
      },
    );

    test('a device copy that cannot be read saves the form as it is', () async {
      when(() => mockImageManager.validImageUrls).thenReturn(['a']);
      when(
        () => offline.getOfflineRecipeForUser('r1', 'u1'),
      ).thenThrow(StateError('closed'));

      expect(await save(), isNotNull);

      expect(savedImages(), ['a']);
    });

    test('an image removed in the form stays removed', () async {
      when(() => mockImageManager.validImageUrls).thenReturn(['a']);
      onDevice(['a', 'b']);

      await save();

      expect(savedImages(), ['a']);
    });

    test('a second save does not bring back what the first removed', () async {
      when(() => mockImageManager.validImageUrls).thenReturn(['a', 'c']);
      onDevice(['a', 'b']);
      await save();
      when(() => mockImageManager.validImageUrls).thenReturn(['a']);
      onDevice(['a', 'c']);

      await save();

      expect(savedImages(), ['a']);
    });
  });

  group('deleteRecipe keeps the photos for the trash (BUT-2409)', () {
    test('moves the recipe to the trash without deleting its photos', () async {
      when(
        () => mockRecipeService.deleteRecipe('r1'),
      ).thenAnswer((_) async => true);
      when(() => mockState.originalRecipe).thenReturn(
        RecipeFactory.build(id: 'r1', imageUrls: ['a', 'b']),
      );
      when(() => mockPermissionManager.canDelete).thenReturn(true);

      final deleted = await manager.deleteRecipe();

      expect(deleted, isTrue);
      verifyNever(() => mockImageManager.beginSave(any()));
      verifyNever(() => mockImageManager.commitPendingStorageDeletes());
    });
  });

  group('new recipe goes on the profile (steg 10E)', () {
    late _MockUserService userService;

    void setProfile(UserProfile? profile) {
      when(() => userService.currentUserProfile).thenReturn(profile);
    }

    UserProfile profileWith({bool on = true}) => MockFactory.createUserProfile(
      userId: 'u1',
    ).copyWith(newRecipesShowOnProfile: on);

    setUp(() {
      userService = _MockUserService();
      GetIt.instance.registerSingleton<UserService>(userService);
      if (!GetIt.instance.isRegistered<OwnProfileReader>()) {
        registerUserServiceRoles(GetIt.instance);
      }
      app_provider.ServiceLocator.reset();
      app_provider.ServiceLocator.initialize(DIContainer());
      when(
        () => mockPersonalOps.addUnifiedRecipe(any()),
      ).thenAnswer((_) async => RecipeOperationResult.success('Recipe saved'));
      when(
        () => mockPersonalOps.updateUnifiedRecipe(any()),
      ).thenAnswer((_) async => RecipeOperationResult.success('Recipe saved'));
    });

    tearDown(() {
      app_provider.ServiceLocator.reset();
      GetIt.instance.unregister<UserService>();
    });

    test('setting on: a second write sets showOnProfile and the shown recipe '
        'is returned', () async {
      setProfile(profileWith());

      final result = await manager.saveRecipe(onNotify: () {});

      final written =
          verify(
                () => mockPersonalOps.updateUnifiedRecipe(captureAny()),
              ).captured.single
              as Recipe;
      expect(written.showOnProfile, isTrue);
      expect(written.core.showOnProfileChangedAt, isNotNull);
      verify(() => mockPersonalOps.addUnifiedRecipe(any())).called(1);
      expect(result, isNotNull);
      expect(result!.showOnProfile, isTrue);
      expect(result.id, written.id);
    });

    // The create copies another user's photo into the saver's own folder. A
    // second write of the draft would put the other user's link back, on a
    // recipe that is now shown on the profile.
    test('the second write and the shown recipe are the stored copy, not the '
        'draft', () async {
      setProfile(profileWith());
      const stored = 'https://example.com/own/shared_photo.jpg';
      when(() => mockPersonalOps.addUnifiedRecipe(any())).thenAnswer((i) async {
        final draft = i.positionalArguments.single as Recipe;
        mockRecipeService.applyRecipeWriteToState(
          draft.copyWith(imageUrls: [stored]),
        );
        return RecipeOperationResult.success('Recipe saved');
      });

      final result = await manager.saveRecipe(onNotify: () {});

      final written =
          verify(
                () => mockPersonalOps.updateUnifiedRecipe(captureAny()),
              ).captured.single
              as Recipe;
      expect(written.imageUrls, [stored]);
      expect(result!.imageUrls, [stored]);
    });

    test('setting off: no second write, recipe stays private', () async {
      setProfile(profileWith(on: false));

      final result = await manager.saveRecipe(onNotify: () {});

      verifyNever(() => mockPersonalOps.updateUnifiedRecipe(any()));
      expect(result!.showOnProfile, isFalse);
    });

    test('no profile: no second write', () async {
      setProfile(null);

      final result = await manager.saveRecipe(onNotify: () {});

      verifyNever(() => mockPersonalOps.updateUnifiedRecipe(any()));
      expect(result, isNotNull);
    });

    test('a template start: no second write', () async {
      setProfile(profileWith());
      when(() => mockState.startedFromTemplate).thenReturn(true);

      await manager.saveRecipe(onNotify: () {});

      verifyNever(() => mockPersonalOps.updateUnifiedRecipe(any()));
    });

    test(
      'an edit issues exactly one update and no profile-default write',
      () async {
        setProfile(profileWith());
        when(() => mockState.isEditing).thenReturn(true);
        when(
          () => mockState.originalRecipe,
        ).thenReturn(RecipeFactory.build(id: 'r1'));
        when(() => mockImageManager.networkFailedImages).thenReturn(const []);
        when(() => mockImageManager.hasTooLargeImage).thenReturn(false);

        final result = await manager.saveRecipe(onNotify: () {});

        expect(result, isNotNull);
        verify(() => mockPersonalOps.updateUnifiedRecipe(any())).called(1);
        verifyNever(() => mockPersonalOps.addUnifiedRecipe(any()));
      },
    );

    test(
      'a fork is added once and never put on the profile afterwards',
      () async {
        setProfile(profileWith());
        when(
          () => mockState.originalRecipe,
        ).thenReturn(RecipeFactory.build(id: 'original'));
        when(() => mockState.setForking(any())).thenAnswer((_) {});
        when(
          () => mockState.createRecipe(recipeId: any(named: 'recipeId')),
        ).thenAnswer((invocation) {
          final id = invocation.namedArguments[#recipeId] as String;
          return RecipeFactory.build(id: id, title: 'Fork');
        });

        final result = await manager.forkRecipe();

        expect(result, isNotNull);
        verify(() => mockPersonalOps.addUnifiedRecipe(any())).called(1);
        verifyNever(() => mockPersonalOps.updateUnifiedRecipe(any()));
      },
    );

    test('a refused second write keeps the created recipe and the save '
        'succeeds', () async {
      setProfile(profileWith());
      when(() => mockPersonalOps.updateUnifiedRecipe(any())).thenAnswer(
        (_) async => RecipeOperationResult.failure('permission-denied'),
      );

      final result = await manager.saveRecipe(onNotify: () {});

      expect(result, isNotNull);
      expect(result!.showOnProfile, isFalse);
      verifyNever(() => mockState.setError(any()));
      verify(() => mockImageManager.commitPendingStorageDeletes()).called(1);
    });

    test('a throwing second write keeps the created recipe and the save '
        'succeeds', () async {
      setProfile(profileWith());
      when(
        () => mockPersonalOps.updateUnifiedRecipe(any()),
      ).thenThrow(StateError('boom'));

      final result = await manager.saveRecipe(onNotify: () {});

      expect(result, isNotNull);
      expect(result!.showOnProfile, isFalse);
      verifyNever(() => mockState.setError(any()));
    });
  });
}
