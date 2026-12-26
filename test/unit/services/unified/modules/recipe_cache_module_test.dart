/// Unit tests for RecipeCacheModule
///
/// Tests cache initialization, CRUD, sync scheduling, auth state,
/// and diagnostics. Uses FakeJsonCacheHelper's concrete behavior
/// (not when() stubs) since that mock has @override implementations.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/services/unified/modules/recipe_cache_module.dart';
import 'package:butlery/models/recipe_change.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe_window.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';

import '../../../../test_support/base_unit_test.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../infrastructure/di/test_service_locator.dart';

void main() {
  group('RecipeCacheModule', () {
    late RecipeCacheModule module;
    late FakeJsonCacheHelper mockCacheHelper;
    late Recipe testRecipe;

    String? currentUserId;
    int notifyListenersCalled = 0;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      mockCacheHelper = FakeJsonCacheHelper();

      currentUserId = 'test-user-123';
      notifyListenersCalled = 0;

      testRecipe = RecipeFactory.build(
        id: 'test-recipe-1',
        title: 'Köttbullar',
        createdBy: 'test-user-123',
      );

      module = RecipeCacheModule(
        cacheHelper: mockCacheHelper,
        getCurrentUserId: () => currentUserId,
        setError: (error) {},
        notifyListeners: () => notifyListenersCalled++,
      );
    });

    tearDown(() async {
      await module.dispose();
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Cache Operations', () {
      test('should save and load recipe from cache', () async {
        await module.saveRecipeToCache(testRecipe);

        final loaded = await module.loadRecipeFromCache('test-recipe-1');
        expect(loaded, isNotNull);
        expect(loaded!.id, equals('test-recipe-1'));
        expect(loaded.title, equals('Köttbullar'));
      });

      test('should return null for missing recipe', () async {
        final loaded = await module.loadRecipeFromCache('nonexistent');
        expect(loaded, isNull);
      });

      test('should remove recipe from cache', () async {
        await module.saveRecipeToCache(testRecipe);
        await module.removeRecipeFromCache('test-recipe-1');

        final loaded = await module.loadRecipeFromCache('test-recipe-1');
        expect(loaded, isNull);
      });

      test('should clear all cached recipes', () async {
        await module.saveRecipeToCache(testRecipe);
        final recipe2 = RecipeFactory.build(id: 'recipe-2', title: 'Pannkakor');
        await module.saveRecipeToCache(recipe2);

        await module.clearCache();

        final count = await module.getCachedRecipeCount();
        expect(count, equals(0));
      });

      test('should count cached recipes', () async {
        await module.saveRecipeToCache(testRecipe);
        final recipe2 = RecipeFactory.build(id: 'recipe-2', title: 'Pannkakor');
        await module.saveRecipeToCache(recipe2);

        final count = await module.getCachedRecipeCount();
        expect(count, equals(2));
      });
    });

    group('Cache Initialization', () {
      test('should initialize and load cached recipes', () async {
        // Pre-populate cache via the mock's concrete saveJson
        mockCacheHelper.setCacheState(
          cache: {
            'test-recipe-1': testRecipe.toJson(),
          },
        );

        final recipes = await module.initializeCache();
        expect(recipes, isA<List<Recipe>>());
      });

      test('should return empty list when cache is empty', () async {
        final recipes = await module.initializeCache();
        expect(recipes, isEmpty);
      });
    });

    group('Firebase Synchronization', () {
      test('should start Firebase sync for authenticated user', () async {
        await module.startFirebaseSync();
        // Should complete without error
      });

      test('should not start sync when user not authenticated', () async {
        currentUserId = null;
        await module.startFirebaseSync();
        expect(module.isSyncing, isFalse);
      });

      test('should stop Firebase sync', () async {
        await module.startFirebaseSync();
        await module.stopFirebaseSync();
        expect(module.isSyncing, isFalse);
      });
    });

    group('Debounced Sync Operations', () {
      test('should schedule recipe for sync', () {
        module.scheduleSyncForRecipe('recipe-1');
        expect(module.hasPendingSync, isTrue);
        expect(module.pendingSyncCount, equals(1));
      });

      test('should batch multiple sync requests', () {
        module.scheduleSyncForRecipe('recipe-1');
        module.scheduleSyncForRecipe('recipe-2');
        module.scheduleSyncForRecipe('recipe-3');
        expect(module.pendingSyncCount, equals(3));
      });

      test('should deduplicate sync requests for same recipe', () {
        module.scheduleSyncForRecipe('recipe-1');
        module.scheduleSyncForRecipe('recipe-1');
        module.scheduleSyncForRecipe('recipe-1');
        expect(module.pendingSyncCount, equals(1));
      });
    });

    group('Auth State Handling', () {
      test('should handle user login', () {
        module.onAuthStateChanged('new-user-456');
        // Should complete without error
      });

      test('should handle user logout and clear cache', () {
        module.onAuthStateChanged(null);
        // Should clear cache and stop sync without error
      });
    });

    // BUT-2707: the module runs the fetch of the recipes the listener does not
    // cover. Each test holds an older page back and acts before it lands.
    group('a page of older recipes on its way', () {
      const uid = 'test-user-123';
      late _Listener server;
      late _GatedCache cache;
      late Map<String, String> onScreen;
      late Set<String> unsent;
      late Completer<void> page;
      late int asked;
      late RecipeCacheModule syncing;

      Recipe copy(String id, String title) =>
          RecipeFactory.build(id: id, title: title, createdBy: uid);

      /// A full window whose older recipes are `a` and `b`, once [page] is let
      /// through.
      RecipeWindow window() => RecipeWindow(
        updatedAt: const {'x': 9},
        isFull: true,
        older: ({downTo}) async* {
          asked++;
          await page.future;
          yield [copy('a', 'old'), copy('b', 'old')];
        },
      );

      RecipeCacheModule build({void Function(List<Recipe>)? onLoaded}) =>
          RecipeCacheModule(
            cacheHelper: cache,
            getCurrentUserId: () => currentUserId,
            setError: (error) {},
            notifyListeners: () => notifyListenersCalled++,
            onRecipeUpdated: (r) => onScreen[r.id] = r.title,
            onRecipesLoaded: onLoaded,
            onRecipeRemoved: onScreen.remove,
            hasUnsentWrite: (id) async => unsent.contains(id),
          );

      void load(List<Recipe> recipes) =>
          onScreen.addAll({for (final r in recipes) r.id: r.title});

      Future<Map<String, String>> onDevice() async => {
        for (final id in await cache.getAllKeys())
          id: (await syncing.loadRecipeFromCache(id))!.title,
      };

      Future<void> startWithPageHeld() async {
        await syncing.startFirebaseSync();
        server.onWindow!(window());
        await pumpEventQueue();
        expect(asked, 1);
      }

      Future<void> letThePageLand() async {
        page.complete();
        await pumpEventQueue();
      }

      setUp(() {
        server = _Listener();
        TestServiceLocator.registerSingleton<RecipeRepository>(server);
        cache = _GatedCache();
        onScreen = {};
        unsent = {};
        page = Completer<void>();
        asked = 0;
        syncing = build(onLoaded: load);
      });

      tearDown(() => syncing.dispose());

      test('left alone, the page reaches the device and the screen', () async {
        await startWithPageHeld();
        await letThePageLand();

        expect(await onDevice(), {'a': 'old', 'b': 'old'});
        expect(onScreen, {'a': 'old', 'b': 'old'});
        expect(await cache.loadNote(), isNotNull);
      });

      test('signed out and in again as the same account, the old page is '
          'dropped', () async {
        await startWithPageHeld();

        syncing.onAuthStateChanged(null);
        await pumpEventQueue();
        syncing.onAuthStateChanged(uid);
        await pumpEventQueue();
        await letThePageLand();

        expect(await onDevice(), isEmpty);
        expect(onScreen, isEmpty);
      });

      test('two starts at once read the older recipes once', () async {
        await Future.wait([
          syncing.startFirebaseSync(),
          syncing.startFirebaseSync(),
        ]);
        expect(server.windows, hasLength(2));

        for (final listener in server.windows) {
          listener(window());
        }
        await letThePageLand();

        expect(asked, 1);
      });

      test('a recipe changed meanwhile keeps the change', () async {
        await startWithPageHeld();

        server.deliver(RecipeChangeType.modified, copy('a', 'new'));
        await pumpEventQueue();
        await letThePageLand();

        expect(await onDevice(), {'a': 'new', 'b': 'old'});
        expect(onScreen, {'a': 'new', 'b': 'old'});
      });

      test('a recipe deleted meanwhile is not put back', () async {
        await startWithPageHeld();

        server.deliver(RecipeChangeType.removed, copy('a', 'old'));
        await pumpEventQueue();
        await letThePageLand();

        expect(await onDevice(), {'b': 'old'});
        expect(onScreen, {'b': 'old'});
      });

      test('a recipe changed while the page is being saved is not drawn '
          'over', () async {
        final save = cache.batch = Completer<void>();
        await startWithPageHeld();
        await letThePageLand();

        server.deliver(RecipeChangeType.modified, copy('a', 'new'));
        await pumpEventQueue();
        save.complete();
        await pumpEventQueue();

        expect(onScreen, {'a': 'new', 'b': 'old'});
      });

      test('a recipe with an unsent write keeps the device\'s copy', () async {
        await syncing.saveRecipeToCache(copy('a', 'mine'));
        unsent.add('a');
        await startWithPageHeld();
        await letThePageLand();

        expect(await onDevice(), {'a': 'mine', 'b': 'old'});
        expect(onScreen, {'b': 'old'});
      });

      test('a synced change the device could not save leaves the older '
          'recipes for the next start', () async {
        cache.full = true;
        await syncing.startFirebaseSync();

        server.deliver(RecipeChangeType.added, copy('x', 'new'));
        server.onWindow!(window());
        await letThePageLand();

        expect(asked, 0);
        expect(await cache.loadNote(), isNull);
      });

      test('with nobody to hand the page to, the listeners are told', () async {
        await syncing.dispose();
        syncing = build();
        await startWithPageHeld();
        notifyListenersCalled = 0;

        await letThePageLand();

        expect(notifyListenersCalled, 1);
      });
    });

    group('Status and Diagnostics', () {
      test('should get sync status map', () {
        final status = module.getSyncStatus();
        expect(status, isA<Map<String, dynamic>>());
        expect(status.containsKey('subscriptionCount'), isTrue);
        expect(status.containsKey('isSyncing'), isTrue);
      });

      test('should report not syncing initially', () {
        expect(module.isSyncing, isFalse);
      });

      test('should report no pending writes initially', () {
        expect(module.hasPendingWrites, isFalse);
      });

      test('should report not from cache initially', () {
        expect(module.isFromCache, isFalse);
      });

      test('should get cache statistics', () async {
        final stats = await module.getCacheStatistics();
        expect(stats, isA<Map<String, dynamic>>());
        expect(stats.containsKey('is_syncing'), isTrue);
      });
    });

    group('Dispose', () {
      test('should dispose without error', () async {
        module.scheduleSyncForRecipe('recipe-1');
        await module.startFirebaseSync();
        await module.dispose();
        // Should complete without error
      });
    });

    group('an account switch while a synced change is in flight', () {
      RecipeCacheModule switchingModule(
        FakeJsonCacheHelper cache,
        List<String> shown, {
        Future<bool> Function(String id)? hasUnsentWrite,
      }) => RecipeCacheModule(
        cacheHelper: cache,
        getCurrentUserId: () => currentUserId,
        setError: (error) {},
        notifyListeners: () => notifyListenersCalled++,
        onRecipeUpdated: (r) => shown.add(r.id),
        onRecipeRemoved: shown.add,
        hasUnsentWrite: hasUnsentWrite,
      );

      test('a switch before the cache write keeps the change out of the '
          'next account\'s list and cache', () async {
        final shown = <String>[];
        final module = switchingModule(
          mockCacheHelper,
          shown,
          hasUnsentWrite: (id) async {
            currentUserId = 'next-user';
            return false;
          },
        );

        await module.debugApplyRecipeUpdate(
          RecipeFactory.build(id: 'old-users', title: 'Lasagne'),
        );

        expect(shown, isEmpty);
        expect(await module.loadRecipeFromCache('old-users'), isNull);
        await module.dispose();
      });

      test('a switch during the cache write keeps the change out of the '
          'next account\'s list', () async {
        final shown = <String>[];
        final cache = _SwitchingCacheHelper(
          onWrite: () => currentUserId = 'next-user',
        );
        final module = switchingModule(cache, shown);

        await module.debugApplyRecipeUpdate(
          RecipeFactory.build(id: 'old-users', title: 'Lasagne'),
        );

        expect(shown, isEmpty);
        await module.dispose();
      });

      test('a switch during the cache delete keeps the removal off the next '
          'account\'s list', () async {
        final shown = <String>[];
        final cache = _SwitchingCacheHelper(
          onWrite: () => currentUserId = 'next-user',
        );
        final module = switchingModule(cache, shown);

        await module.debugApplyRecipeRemoval('old-users');

        expect(shown, isEmpty);
        await module.dispose();
      });
    });

    // BUT-1256: When a recipe change arrives from the Firebase sync stream,
    // RecipeCacheModule routes it through _updateCachedRecipe / _removeCachedRecipe.
    // BUT-1252 made that path single-notify-aware: if a direct callback is wired,
    // the callback owns the listener signal and the module must NOT also call
    // notifyListeners. If no callback is wired, the module owns the single
    // notify. These tests pin both halves of that contract through
    // the test seam that drives the exact private path the sync stream invokes.
    // BUT-2162: a recipe with a write in the offline queue is newer on the
    // device than on the server. The server's copy must not replace it on
    // screen before the queue has sent it.
    group('unsent writes in the offline queue', () {
      RecipeCacheModule moduleWith(
        Set<String> unsent, {
        Map<String, Recipe> server = const {},
      }) => RecipeCacheModule(
        cacheHelper: mockCacheHelper,
        getCurrentUserId: () => currentUserId,
        setError: (error) {},
        notifyListeners: () => notifyListenersCalled++,
        hasUnsentWrite: (id) async => unsent.contains(id),
        readRecipe: (id) async => server[id],
      );

      test('once the queue has sent it, the server copy is shown', () async {
        final module = moduleWith(
          {},
          server: {'r1': RecipeFactory.build(id: 'r1', title: 'Normaliserad')},
        );
        await module.saveRecipeToCache(
          RecipeFactory.build(id: 'r1', title: 'Min ändring'),
        );

        await module.refreshAfterQueueSend('r1');

        expect((await module.loadRecipeFromCache('r1'))!.title, 'Normaliserad');
        await module.dispose();
      });

      test('a sent deletion takes the recipe off the screen', () async {
        final module = moduleWith({});
        await module.saveRecipeToCache(RecipeFactory.build(id: 'r1'));

        await module.refreshAfterQueueSend('r1');

        expect(await module.loadRecipeFromCache('r1'), isNull);
        await module.dispose();
      });

      // BUT-2295: offline the server cannot say the recipe is gone, so the
      // drop must not wait on a read.
      test('a dropped phone-only recipe leaves without a read', () async {
        final module = moduleWith(
          {},
          server: {'r1': RecipeFactory.build(id: 'r1')},
        );
        await module.saveRecipeToCache(RecipeFactory.build(id: 'r1'));

        await module.dropDiscardedRecipe('r1');

        expect(await module.loadRecipeFromCache('r1'), isNull);
        await module.dispose();
      });

      test('nothing is read while another write of it waits', () async {
        final module = moduleWith(
          {'r1'},
          server: {'r1': RecipeFactory.build(id: 'r1', title: 'Serverns')},
        );
        await module.saveRecipeToCache(
          RecipeFactory.build(id: 'r1', title: 'Min senaste'),
        );

        await module.refreshAfterQueueSend('r1');

        expect((await module.loadRecipeFromCache('r1'))!.title, 'Min senaste');
        await module.dispose();
      });

      test(
        'a server copy of a recipe with an unsent write is ignored',
        () async {
          final guarded = moduleWith({'r1'});
          await guarded.saveRecipeToCache(
            RecipeFactory.build(id: 'r1', title: 'Min ändring'),
          );

          await guarded.debugApplyRecipeUpdate(
            RecipeFactory.build(id: 'r1', title: 'Serverns gamla'),
          );

          final loaded = await guarded.loadRecipeFromCache('r1');
          expect(loaded!.title, 'Min ändring');
          await guarded.dispose();
        },
      );

      test('a server copy of any other recipe is taken', () async {
        final guarded = moduleWith({'r1'});

        await guarded.debugApplyRecipeUpdate(
          RecipeFactory.build(id: 'r2', title: 'Från servern'),
        );

        final loaded = await guarded.loadRecipeFromCache('r2');
        expect(loaded!.title, 'Från servern');
        await guarded.dispose();
      });
    });

    group('BUT-1256 direct-callback single-notify', () {
      test('web update path: direct callback fires, cache updates immediately, '
          'module does NOT notify (callback owns the signal)', () async {
        final updated = <Recipe>[];
        final webModule = RecipeCacheModule(
          cacheHelper: mockCacheHelper,
          getCurrentUserId: () => currentUserId,
          setError: (error) {},
          notifyListeners: () => notifyListenersCalled++,
          onRecipeUpdated: updated.add,
        );
        notifyListenersCalled = 0;

        final recipe = RecipeFactory.build(id: 'web-update', title: 'Soppa');
        await webModule.debugApplyRecipeUpdate(recipe);

        // Direct callback fired exactly once with the recipe.
        expect(updated, hasLength(1));
        expect(updated.single.id, equals('web-update'));
        // getRecipeById-equivalent: the cache reflects the recipe immediately.
        final loaded = await webModule.loadRecipeFromCache('web-update');
        expect(loaded, isNotNull);
        expect(loaded!.title, equals('Soppa'));
        // Module must NOT double-notify: the callback owns the listener signal.
        expect(
          notifyListenersCalled,
          equals(0),
          reason:
              'web path: notify is owned by the direct callback, not the module',
        );

        await webModule.dispose();
      });

      test(
        'native update path: no callback wired, module notifies exactly once '
        'and the cache updates immediately',
        () async {
          // The default `module` from setUp has no onRecipeUpdated callback.
          notifyListenersCalled = 0;

          final recipe = RecipeFactory.build(
            id: 'native-update',
            title: 'Gröt',
          );
          await module.debugApplyRecipeUpdate(recipe);

          final loaded = await module.loadRecipeFromCache('native-update');
          expect(loaded, isNotNull);
          expect(loaded!.title, equals('Gröt'));
          expect(
            notifyListenersCalled,
            equals(1),
            reason: 'native path: the module owns the single listener signal',
          );
        },
      );

      test('web removal path: direct callback fires, cache drops the recipe, '
          'module does NOT notify', () async {
        final removed = <String>[];
        final webModule = RecipeCacheModule(
          cacheHelper: mockCacheHelper,
          getCurrentUserId: () => currentUserId,
          setError: (error) {},
          notifyListeners: () => notifyListenersCalled++,
          onRecipeRemoved: removed.add,
        );
        await webModule.saveRecipeToCache(
          RecipeFactory.build(id: 'web-remove', title: 'Sallad'),
        );
        notifyListenersCalled = 0;

        // The seam awaits the cache delete, so the removal has fully settled
        // (callback + cache drop) by the time this returns.
        await webModule.debugApplyRecipeRemoval('web-remove');

        expect(removed, equals(['web-remove']));
        final loaded = await webModule.loadRecipeFromCache('web-remove');
        expect(loaded, isNull);
        expect(
          notifyListenersCalled,
          equals(0),
          reason: 'web path: removal notify is owned by the direct callback',
        );

        await webModule.dispose();
      });

      test(
        'native removal path: no callback wired, module notifies exactly once',
        () async {
          await module.saveRecipeToCache(
            RecipeFactory.build(id: 'native-remove', title: 'Paj'),
          );
          notifyListenersCalled = 0;

          await module.debugApplyRecipeRemoval('native-remove');

          final loaded = await module.loadRecipeFromCache('native-remove');
          expect(loaded, isNull);
          expect(
            notifyListenersCalled,
            equals(1),
            reason:
                'native path: the module owns the single removal listener signal',
          );
        },
      );
    });
  });
}

class _SwitchingCacheHelper extends FakeJsonCacheHelper {
  _SwitchingCacheHelper({required this.onWrite});

  final void Function() onWrite;

  @override
  Future<bool> saveJson(String key, Map<String, dynamic> data) async {
    onWrite();
    return super.saveJson(key, data);
  }

  @override
  Future<bool> delete(String key) async {
    onWrite();
    return super.delete(key);
  }
}

/// The live listener, driven by hand.
class _Listener extends Fake implements RecipeRepository {
  void Function(List<RecipeChange>)? _onData;
  final windows = <void Function(RecipeWindow)>[];

  void Function(RecipeWindow)? get onWindow => windows.lastOrNull;

  void deliver(RecipeChangeType type, Recipe recipe) =>
      _onData!([RecipeChange(type: type, recipe: recipe)]);

  @override
  StreamSubscription subscribeToUserRecipes(
    String userId,
    void Function(List<RecipeChange>) onData, {
    Function? onError,
    void Function(bool hasPendingWrites, bool isFromCache)? onSyncStatusChanged,
    void Function(RecipeWindow window)? onWindow,
    int pageSize = 100,
  }) {
    _onData = onData;
    windows.add(onWindow!);
    return const Stream<void>.empty().listen((_) {});
  }
}

class _GatedCache extends FakeJsonCacheHelper {
  /// Holds a page's save until completed.
  Completer<void>? batch;

  /// The device takes no more single recipes.
  bool full = false;

  @override
  Future<bool> saveJson(String key, Map<String, dynamic> data) async =>
      !full && await super.saveJson(key, data);

  @override
  Future<int> saveJsonBatch(Map<String, Map<String, dynamic>> items) async {
    await batch?.future;
    return super.saveJsonBatch(items);
  }
}
