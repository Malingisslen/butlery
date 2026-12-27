/// BUT-2701: the background retag must reach every recipe, also past the
/// client's write limit, and a recipe it did not save must not count as done.
library;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/bootstrap/retagging_start.dart';
import 'package:butlery/core/bootstrap/stages/content_stage.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_menu_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/services/share_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/backup_service.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/rate_limiting/rate_limiter.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/ingredients/ingredient_id_resolver.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/tagging/retagging_scheduler.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/helpers/personal_recipe_crud.dart';
import 'package:butlery/services/unified/modules/personal_recipe_module.dart';
import 'package:butlery/services/unified/modules/recipe_cache_module.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _MockTagging extends Mock implements TaggingService {}

class _MockPermission extends Mock implements PermissionService {}

class _MockOffline extends Mock implements OfflineService {}

class _MockMenus extends Mock implements UnifiedMenuService {}

class _MockMenuService extends Mock implements MenuService {}

class _MockSearch extends Mock implements SearchService {}

class _MockShare extends Mock implements ShareService {}

class _MockStorage extends Mock implements StorageService {}

class _MockPicker extends Mock implements ImagePickerService {}

class _MockBackup extends Mock implements BackupService {}

class _MockTagRules extends Mock implements PersonalTagService {}

class _MockIds extends Mock implements IngredientIdResolver {}

class _MockRecipeService extends Mock implements UnifiedRecipeService {}

class _MockCacheModule extends Mock implements RecipeCacheModule {}

class _Server extends MockRecipeServiceAdapter {
  final writes = <String>[];
  Recipe? last;
  final refuses = <String>{};

  @override
  Future<bool> updateRecipeOnRevision(Recipe recipe) async {
    if (refuses.contains(recipe.id)) return false;
    writes.add(recipe.id);
    last = recipe;
    return true;
  }
}

TagResult _tags(String version) => TagResult(
  tags: const {},
  allergenStatus: const {'mjölk': TriState.free},
  dietaryStatus: const {},
  coverage: 1.0,
  generatedAt: DateTime.utc(2026),
  generatorVersion: version,
);

void main() {
  final getIt = GetIt.instance;
  late List<Recipe> library;
  late _Server server;
  late _MockTagging tagging;
  late _MockTagRules tagRules;
  late _MockIds ids;

  setUpAll(() {
    registerFallbackValue(RecipeFactory.build());
    registerFallbackValue(<RecipeIngredient>[]);
    registerFallbackValue(() {});
  });

  setUp(() async {
    await getIt.reset();
    RateLimiter().reset();
    ContentStage.deferIngredientEnrich = true;
    server = _Server();
    library = [];
    tagging = _MockTagging();
    when(
      () => tagging.generateTags(any()),
    ).thenAnswer((_) async => _tags(kTagGeneratorVersion));
    when(() => tagging.ingredientsReadAt()).thenAnswer((_) async => null);
    tagRules = _MockTagRules();
    when(
      () => tagRules.evaluateRulesForRecipe(any()),
    ).thenAnswer((_) async => {});
    ids = _MockIds();
    when(() => ids.resolve(any())).thenAnswer(
      (call) async => call.positionalArguments.single as List<RecipeIngredient>,
    );

    final crud = PersonalRecipeCrud(
      personalModule: PersonalRecipeModule(
        recipeRepository: MockRecipeRepository(),
        getCacheHelper: FakeJsonCacheHelper.new,
        getCurrentUserId: () => 'user-1',
        getCurrentUserDisplayName: () => 'Test',
        setError: (_) {},
        notifyListeners: () {},
        getServiceAdapter: () => server,
        getFeatureFlags: () => null,
        getRealtimeSync: () => null,
        getAuditRepository: () => null,
        taggingService: tagging,
        personalTagService: tagRules,
        ingredientIdResolver: ids,
      ),
      cacheModule: _MockCacheModule(),
      recipes: library,
      notifyListeners: () {},
    );
    final service = _MockRecipeService();
    when(() => service.ownRecipes).thenAnswer((_) => [...library]);
    when(() => service.getRecipeById(any())).thenAnswer(
      (call) => library
          .where((r) => r.id == call.positionalArguments.single)
          .firstOrNull,
    );
    when(() => service.updateRecipe(any())).thenAnswer(
      (call) => crud.updateRecipe(call.positionalArguments.single as Recipe),
    );
    when(() => service.saveRetagged(any())).thenAnswer(
      (call) => crud.saveRetagged(call.positionalArguments.single as Recipe),
    );
    when(() => service.personal).thenReturn(PersonalRecipeOperations(service));

    getIt.registerSingleton<TaggingService>(tagging);
    getIt.registerSingleton<UnifiedRecipeService>(service);
    production.ServiceLocator.reset();
    production.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    ContentStage.deferIngredientEnrich = false;
    production.ServiceLocator.reset();
    RateLimiter().reset();
    await getIt.reset();
  });

  void addStale(int count) => library.addAll([
    for (var i = 0; i < count; i++)
      RecipeFactory.build(
        id: 'r$i',
        createdBy: 'user-1',
      ).copyWith(tagResult: _tags('0.0.1')),
  ]);

  TriState milk(Recipe recipe) =>
      AllergenVerdict.forAllergen(recipe, 'mjölk').effective;

  // 40 is past the 30 updates the limiter lets through at once, 120 past the
  // 100 one run used to stop at.
  for (final count in [40, 120]) {
    test('all of $count recipes get the new tags in one run, one write '
        'each', () {
      addStale(count);
      expect(library.map(milk).toSet(), {TriState.unknown});

      fakeAsync((async) {
        ContentStage().execute();
        async.elapse(const Duration(minutes: 3));
      });

      expect(library.where((r) => r.tagResult!.needsRetagging).length, 0);
      expect(library.map(milk).toSet(), {TriState.free});
      expect(server.writes, hasLength(count));
      expect(server.writes.toSet(), hasLength(count));
    });
  }

  test('a tag rule that matches the new tags, and the ingredient ids, go into '
      'the same write', () {
    final vegan = PersonalTag.create(name: 'Vegoveckan');
    when(() => tagRules.evaluateRulesForRecipe(any())).thenAnswer((call) async {
      final recipe = call.positionalArguments.single as Recipe;
      return recipe.tagResult!.needsRetagging ? {} : {vegan.id};
    });
    when(() => tagRules.getAllTags()).thenAnswer((_) async => [vegan]);
    when(() => ids.resolve(any())).thenAnswer(
      (call) async => [
        for (final row
            in call.positionalArguments.single as List<RecipeIngredient>)
          row.withIngredientId('mjolk'),
      ],
    );
    library.add(
      RecipeFactory.build(
        id: 'r0',
        createdBy: 'user-1',
        personalTagIds: ['own'],
      ).copyWith(
        tagResult: _tags('0.0.1'),
        structuredIngredients: StructuredIngredientDeriver.deriveAll([
          '2 dl mjölk',
        ]),
      ),
    );

    fakeAsync((async) {
      ContentStage().execute();
      async.elapse(const Duration(minutes: 1));
    });

    expect(server.writes, ['r0']);
    for (final recipe in [server.last!, library.single]) {
      expect(recipe.personalTagIds, unorderedEquals(['own', vegan.id]));
      expect(
        recipe.core.personalTags!.map((t) => t.name),
        contains('Vegoveckan'),
      );
      expect(
        recipe.core.structuredIngredients!.single.ingredientId,
        'mjolk',
      );
      expect(recipe.tagResult!.needsRetagging, isFalse);
    }
    verify(() => tagging.generateTags(any())).called(1);
    verify(() => tagRules.evaluateRulesForRecipe(any())).called(1);
    verify(() => ids.resolve(any())).called(1);
  });

  test('a recipe deleted while it was being tagged is not written back', () {
    addStale(3);
    when(() => tagging.generateTags(any())).thenAnswer((call) async {
      final recipe = call.positionalArguments.single as Recipe;
      if (recipe.id == 'r1') library.removeWhere((r) => r.id == 'r1');
      return _tags(kTagGeneratorVersion);
    });

    fakeAsync((async) {
      ContentStage().execute();
      async.elapse(const Duration(minutes: 1));
    });

    expect(server.writes, unorderedEquals(['r0', 'r2']));
    expect(library.map((r) => r.id), ['r0', 'r2']);
  });

  test('a batch still running when the account changes saves nothing', () {
    var uid = 'user-1';
    final permission = _MockPermission();
    when(() => permission.currentUserId).thenAnswer((_) => uid);
    getIt.registerSingleton<PermissionService>(permission);
    addStale(3);
    when(() => tagging.generateTags(any())).thenAnswer((_) async {
      uid = 'user-2';
      return _tags(kTagGeneratorVersion);
    });

    fakeAsync((async) {
      ContentStage().execute();
      async.elapse(const Duration(minutes: 1));
    });

    verify(() => tagging.generateTags(any())).called(3);
    expect(server.writes, isEmpty);
  });

  // BUT-2718: the scheduler listens to the app-wide ingredient list, so it
  // must go with the account and come back for the next one.
  test('sign-out disposes the scheduler, and a new sign-in starts one', () {
    fakeAsync((async) {
      getIt.pushNewScope();
      startRetagging();
      expect(getIt.isRegistered<RetaggingScheduler>(), isTrue);
      clearInteractions(tagging);

      getIt.popScope();
      async.flushMicrotasks();
      verify(() => tagging.removeIngredientsListener(any())).called(1);
      expect(getIt.isRegistered<RetaggingScheduler>(), isFalse);

      getIt.pushNewScope();
      startRetagging();
      expect(getIt.isRegistered<RetaggingScheduler>(), isTrue);
    });
  });

  // A new sign-in runs the modules' initialize() again, not the app stages.
  test(
    'the content module starts the retag for the signed-in account',
    () async {
      SharedPreferences.setMockInitialValues({});
      final offline = _MockOffline();
      when(offline.initialize).thenAnswer((_) async => true);
      final menus = _MockMenus();
      when(menus.initialize).thenAnswer((_) async => true);
      final service = getIt<UnifiedRecipeService>();
      when(service.initialize).thenAnswer((_) async => true);
      getIt
        ..pushNewScope()
        ..registerSingleton<OfflineService>(offline)
        ..registerSingleton<UnifiedMenuService>(menus)
        ..registerSingleton<MenuService>(_MockMenuService())
        ..registerSingleton<SearchService>(_MockSearch())
        ..registerSingleton<ShareService>(_MockShare())
        ..registerSingleton<StorageService>(_MockStorage())
        ..registerSingleton<ImagePickerService>(_MockPicker())
        ..registerSingleton<BackupService>(_MockBackup());

      await ContentModule().initialize();

      expect(getIt.isRegistered<RetaggingScheduler>(), isTrue);
      await getIt.popScope();
    },
  );

  test('a recipe that was not saved stays unchecked and is taken again by '
      'the next run, alone', () {
    addStale(3);
    server.refuses.add('r1');

    fakeAsync((async) {
      ContentStage().execute();
      async.elapse(const Duration(minutes: 3));

      expect(library.map(milk), [
        TriState.free,
        TriState.unknown,
        TriState.free,
      ]);

      server
        ..refuses.clear()
        ..writes.clear();
      async.elapse(const Duration(hours: 24));

      expect(server.writes, ['r1']);
      expect(library.map(milk).toSet(), {TriState.free});
    });
  });
}
