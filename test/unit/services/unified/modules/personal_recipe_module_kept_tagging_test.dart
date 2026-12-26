library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/rate_limiting/rate_limiter.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/modules/personal_recipe_module.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';

class _MockTagging extends Mock implements TaggingService {}

void main() {
  late FakeJsonCacheHelper cache;
  late _MockTagging tagging;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(RecipeFactory.build());
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    RateLimiter().reset();
    cache = FakeJsonCacheHelper();
    tagging = _MockTagging();
  });

  tearDown(() async {
    RateLimiter().reset();
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  TagResult tagged(String version, String tag) => TagResult(
    tags: {tag},
    allergenStatus: const {},
    dietaryStatus: const {},
    coverage: 1,
    unknownIngredients: const [],
    generatedAt: DateTime(2026, 10, 8),
    generatorVersion: version,
  );

  /// Edits the title, and [ingredients] when given, of a recipe stored as
  /// [stored] and returns what was written.
  Future<Map<String, dynamic>> editTitle(
    TagResult stored, {
    List<String>? ingredients,
  }) async {
    final recipe = RecipeFactory.build(
      id: 'r1',
      createdBy: 'user-1',
    ).copyWith(tagResult: stored);
    final module = PersonalRecipeModule(
      recipeRepository: MockRecipeRepository(),
      getCacheHelper: () => cache,
      getCurrentUserId: () => 'user-1',
      getCurrentUserDisplayName: () => 'Test',
      setError: (_) {},
      notifyListeners: () {},
      getServiceAdapter: () => MockRecipeServiceAdapter(),
      getFeatureFlags: () => null,
      getRealtimeSync: () => null,
      getAuditRepository: () => null,
      getRecipes: () => <Recipe>[recipe],
      taggingService: tagging,
    );

    expect(
      await module.updatePersonalRecipe(
        recipe.copyWith(title: 'Ny titel', ingredients: ingredients),
      ),
      isTrue,
    );
    final written = Recipe.fromJson((await cache.loadJson('r1'))!);
    expect(written.title, 'Ny titel');
    return written.core.tagResult!.toJson();
  }

  test('a title edit in an older app keeps the newer result', () async {
    when(
      () => tagging.generateTags(any()),
    ).thenAnswer((_) async => tagged('2.4.24', 'äldre'));

    final result = await editTitle(tagged('99.0.0', 'nyare'));

    expect(result['generatorVersion'], '99.0.0');
    expect(result['tags'], ['nyare']);
  });

  test('changed ingredient lines take the older app\'s new result', () async {
    when(
      () => tagging.generateTags(any()),
    ).thenAnswer((_) async => tagged('2.4.24', 'äldre'));

    final result = await editTitle(
      tagged('99.0.0', 'nyare'),
      ingredients: ['2 dl grädde'],
    );

    expect(result['generatorVersion'], '2.4.24');
    expect(result['tags'], ['äldre']);
  });

  test('a tagging that returns nothing keeps the stored answer', () async {
    when(() => tagging.generateTags(any())).thenAnswer((_) async => null);

    final result = await editTitle(tagged('2.4.24', 'sparad'));

    expect(result['generatorVersion'], '2.4.24');
    expect(result['tags'], ['sparad']);
  });

  test('a tagging that throws keeps the stored answer', () async {
    when(() => tagging.generateTags(any())).thenThrow(StateError('down'));

    final result = await editTitle(tagged('2.4.24', 'sparad'));

    expect(result['generatorVersion'], '2.4.24');
    expect(result['tags'], ['sparad']);
  });
}
