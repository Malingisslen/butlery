/// BUT-2707: a deletion the server refuses leaves the person signed in on a
/// device already emptied. A recipe download still running then must not mark
/// that device as having every recipe.
library;

// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/cache/json_cache_helper.dart';
import 'package:butlery/core/di/account_services_from_locator.dart';
import 'package:butlery/core/di/modules/offline_registrations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe_window.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/unified/modules/recipe_library_completion.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show FakeAuthRepository, FakeUser;
import '../../../test_support/base_unit_test.dart';

const _uid = 'anna';

/// Refuses every call.
class _Functions extends Fake implements FirebaseFunctions {}

class _AuthService extends Mock implements AuthService {}

class _Recipes extends Mock implements UnifiedRecipeService {}

class _SignedIn extends FakeAuthRepository {
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

class _Online extends ConnectivityPlatform {
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [
    ConnectivityResult.wifi,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  late Directory dir;
  late ConnectivityPlatform original;
  late GetIt container;
  late OfflineService offline;

  setUpAll(() async => BaseUnitTest.setupUnit());

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('clear_stops_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, (_) async => dir.path);
    original = ConnectivityPlatform.instance;
    ConnectivityPlatform.instance = _Online();
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    container = GetIt.asNewInstance();
    OfflineService.resetForTesting();
    offline = OfflineService(
      authRepository: _SignedIn()
        ..setAuthState(user: FakeUser(), userId: _uid, isAuthenticated: true),
      links: OfflineRegistrations.links(container),
    );
    await offline.initialize();
  });

  tearDown(() async {
    await offline.close();
    OfflineService.resetForTesting();
    await container.reset();
    ConnectivityPlatform.instance = original;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, null);
    dir.deleteSync(recursive: true);
  });

  test('a refused deletion during the first download leaves no mark', () async {
    final cache = JsonCacheHelper(
      'unified_recipes_cache',
      offline.database.cacheDao,
    )..setCurrentUser(_uid);
    final firstPageShown = Completer<void>();
    final lastPage = Completer<void>();
    final downloadEnded = Completer<void>();
    final run = RecipeLibraryCompletion(
      userId: _uid,
      getCurrentUserId: () => _uid,
      cache: cache,
      hasUnsentWrite: null,
      onLoaded: (_) {
        if (!firstPageShown.isCompleted) firstPageShown.complete();
      },
    );
    Stream<List<Recipe>> pages() async* {
      try {
        yield [RecipeFactory.build(id: 'a', createdBy: _uid)];
        await lastPage.future;
        yield [RecipeFactory.build(id: 'b', createdBy: _uid)];
      } finally {
        downloadEnded.complete();
      }
    }

    final recipes = _Recipes();
    when(recipes.stopLibraryCompletion).thenAnswer((_) => run.cancel());
    container.registerLazySingleton<UnifiedRecipeService>(() => recipes);
    container<UnifiedRecipeService>();
    final auth = _AuthService();
    when(() => auth.currentUserId).thenReturn(_uid);
    container
      ..registerSingleton<AuthService>(auth)
      ..registerSingleton<OfflineService>(offline);

    run.onWindow(
      RecipeWindow(
        updatedAt: const {'x': 9},
        isFull: true,
        older: ({downTo}) => pages(),
      ),
    );
    await firstPageShown.future;
    expect(await cache.getAllKeys(), ['a']);

    final result = await buildAccountDeletionService(
      container,
      _Functions(),
    ).deleteUserAccount(reason: 'user_request');
    expect(result['cfCompleted'], isFalse);

    lastPage.complete();
    await downloadEnded.future;
    await pumpEventQueue();
    expect(RecipeWindowMark.fromJson(await cache.loadNote()), isNull);
    expect(await cache.getAllKeys(), isEmpty);
  });

  test('a recipe service nobody has used is not built to be stopped', () async {
    container.registerLazySingleton<UnifiedRecipeService>(
      () => fail('built for a clear'),
    );
    await offline.clearUserData(_uid);
  });
}
