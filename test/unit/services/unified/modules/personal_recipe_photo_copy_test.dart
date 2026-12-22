/// BUT-2618: a new recipe made from another one is stored with photo files of
/// its own, and a save that fails leaves no files behind.
library;

import 'package:butlery/core/storage/drift/tables/sync_queue.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/services/unified/modules/personal_recipe_module.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../infrastructure/mocks/repositories/mock_storage_repository.dart';
import '../../../../test_support/base_unit_test.dart';

class _Queue extends Mock implements OfflineService {}

class _Adapter extends MockRecipeServiceAdapter {
  final List<Recipe> created = [];
  bool succeeds = true;

  @override
  Future<String?> createRecipe(Recipe recipe) async {
    created.add(recipe);
    return succeeds ? recipe.id : null;
  }
}

String _photo(String path) =>
    'https://firebasestorage.googleapis.com/v0/b/'
    'butlery-prod.firebasestorage.app/o/${Uri.encodeComponent(path)}'
    '?alt=media&token=t';

void main() {
  late MockStorageRepository storage;
  late MockRecipeRepository repository;
  late _Adapter adapter;
  late List<Recipe> mine;
  late FakeJsonCacheHelper cache;
  late List<String> errors;
  _Queue? queue;
  String? signedIn;

  final annas = _photo('users/anna/recipes/a.jpg');
  final own = _photo('users/me/recipes/b.jpg');
  final uploaded = _photo('users/me/recipes/uploaded.jpg');

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(RecipeFactory.build());
    registerFallbackValue(SyncOperation.create);
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    storage = MockStorageRepository();
    repository = MockRecipeRepository();
    adapter = _Adapter();
    mine = [];
    cache = FakeJsonCacheHelper();
    errors = [];
    queue = null;
    signedIn = 'me';
    when(
      () => storage.uploadImageData(
        imageData: any(named: 'imageData'),
        userId: 'me',
        path: any(named: 'path', that: startsWith('users/me/recipes/')),
      ),
    ).thenAnswer((_) async => uploaded);
    when(() => storage.deleteImage(any())).thenAnswer((_) async => true);
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  PersonalRecipeModule module() => PersonalRecipeModule(
    recipeRepository: repository,
    getCacheHelper: () => cache,
    getCurrentUserId: () => signedIn,
    getCurrentUserDisplayName: () => 'Jag',
    setError: errors.add,
    notifyListeners: () {},
    getServiceAdapter: () => adapter,
    getFeatureFlags: () => null,
    getRealtimeSync: () => null,
    getAuditRepository: () => null,
    getOfflineQueue: () => queue,
    getRecipes: () => mine,
    getPhotoCopier: () => RecipePhotoCopier(
      storage: storage,
      client: MockClient(
        (_) async => http.Response.bytes([0xFF, 0xD8, 0xFF, 1], 200),
      ),
      isOnline: () => true,
    ),
  );

  Recipe draft(List<String> images, {String createdBy = 'me'}) =>
      RecipeFactory.build(id: 'new', createdBy: createdBy).copyWith(
        imageUrls: images,
      );

  test("a friend's recipe is stored with the saver's own photo", () async {
    final id = await module().createPersonalRecipeFrom(
      draft([annas], createdBy: 'anna'),
    );

    expect(id, 'new');
    expect(adapter.created.single.imageUrls, [uploaded]);
    verifyNever(() => storage.deleteImage(any()));
  });

  test('a duplicate of my own recipe gets its own photo, a new recipe keeps '
      'the one I just uploaded', () async {
    mine = [
      RecipeFactory.build(id: 'original').copyWith(imageUrls: [own]),
    ];
    await module().createPersonalRecipeFrom(draft([own]));
    expect(adapter.created.single.imageUrls, [uploaded]);

    mine = [];
    await module().createPersonalRecipeFrom(draft([own]));
    expect(adapter.created.last.imageUrls, [own]);
  });

  test('another account signing in during the photo copy stops the save, on '
      'the web and on the phone', () async {
    when(
      () => storage.uploadImageData(
        imageData: any(named: 'imageData'),
        userId: any(named: 'userId'),
        path: any(named: 'path'),
      ),
    ).thenAnswer((_) async {
      signedIn = 'bertil';
      return uploaded;
    });

    expect(await module().createPersonalRecipeFrom(draft([annas])), isNull);
    expect(errors, hasLength(1));
    expect(adapter.created, isEmpty);
    expect(await cache.loadJson('new'), isNull);

    signedIn = 'me';
    final phone = queue = _Queue();
    when(() => phone.isQueueReady).thenReturn(true);
    expect(await module().createPersonalRecipeFrom(draft([annas])), isNull);
    expect(errors, hasLength(2));
    expect(await cache.loadJson('new'), isNull);
    verifyNever(
      () => phone.queueRecipeWrite(
        any(),
        any(),
        operation: any(named: 'operation'),
        queueTagging: any(named: 'queueTagging'),
      ),
    );
  });

  test('a save the server refused deletes the copied photo', () async {
    adapter.succeeds = false;
    when(() => repository.read('new')).thenAnswer((_) async => null);

    expect(await module().createPersonalRecipeFrom(draft([annas])), isNull);

    verify(() => storage.deleteImage(uploaded)).called(1);
  });

  test('the photo stays when the recipe turns out to be stored, or nobody '
      'can say', () async {
    adapter.succeeds = false;
    when(
      () => repository.read('new'),
    ).thenAnswer((_) async => draft([uploaded]));
    await module().createPersonalRecipeFrom(draft([annas]));

    when(() => repository.read('new')).thenThrow(StateError('no answer'));
    await module().createPersonalRecipeFrom(draft([annas]));

    verifyNever(() => storage.deleteImage(any()));
  });

  test('on the phone the queued recipe has the copied photo, and a queue that '
      'refuses it leaves no file', () async {
    final phone = queue = _Queue();
    when(() => phone.isQueueReady).thenReturn(true);
    when(
      () => phone.hasUnsentRecipeWrite(any(), any()),
    ).thenAnswer((_) async => false);
    when(() => repository.read('new')).thenAnswer((_) async => null);
    Future<String> write() => phone.queueRecipeWrite(
      any(),
      any(),
      operation: any(named: 'operation'),
      queueTagging: any(named: 'queueTagging'),
    );
    when(write).thenAnswer((_) async => 'op');

    await module().createPersonalRecipeFrom(draft([annas]));

    final queued =
        verify(
              () => phone.queueRecipeWrite(
                captureAny(),
                'me',
                operation: SyncOperation.create,
                queueTagging: any(named: 'queueTagging'),
              ),
            ).captured.single
            as Recipe;
    expect(queued.imageUrls, [uploaded]);

    when(write).thenThrow(StateError('disk full'));
    expect(await module().createPersonalRecipeFrom(draft([annas])), isNull);
    verify(() => storage.deleteImage(uploaded)).called(1);

    // A write that made it into the queue before failing keeps its photo.
    when(
      () => phone.hasUnsentRecipeWrite(any(), any()),
    ).thenAnswer((_) async => true);
    expect(await module().createPersonalRecipeFrom(draft([annas])), isNull);
    verifyNever(() => storage.deleteImage(any()));
  });
}
