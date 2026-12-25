/// The word filter in front of "Visa på profilen" and sharing out of the app:
/// every text a reader sees is checked, one coarse word anywhere holds it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/moderation/content_filter_service.dart';
import 'package:butlery/views/recipe_detail/recipe_profile_visibility.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';

Recipe _recipe() => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Bullar',
    description: 'Goda',
    ingredients: const ['5 dl mjöl'],
    instructions: const ['Baka'],
    mealType: 'Fika',
    yieldText: '20 bullar',
  ),
  type: RecipeType.personal,
);

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
    TestServiceLocator.registerSingleton<ContentFilterService>(
      ContentFilterService(),
    );
  });
  tearDownAll(BaseUnitTest.teardownUnit);

  test('a clean recipe passes', () {
    expect(recipeTextIsPublishable(_recipe()), isTrue);
  });

  for (final (field, recipe) in [
    ('title', _recipe().copyWith(title: 'fuck')),
    ('description', _recipe().copyWith(description: 'fuck')),
    ('what it makes', _recipe().copyWith(yieldText: '20 fuck')),
    ('ingredients', _recipe().copyWith(ingredients: const ['fuck'])),
    ('instructions', _recipe().copyWith(instructions: const ['fuck'])),
  ]) {
    test('a coarse word in $field is held', () {
      expect(recipeTextIsPublishable(recipe), isFalse);
    });
  }
}
