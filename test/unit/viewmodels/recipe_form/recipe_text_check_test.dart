/// Malin 2026-12-21: the recipe form holds a recipe back for really coarse
/// words only while the recipe is public or shared with someone else.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/services/moderation/content_filter_service.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_test_support.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/invited_recipes.dart';

void main() {
  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    BaseTest.registerMockSingleton<ContentFilterService>(
      ContentFilterService(),
    );
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  String? check(Recipe recipe, String text) {
    final state = RecipeFormState(initialRecipe: recipe);
    addTearDown(state.dispose);
    return state.recipeTextCheck('instruction')(text);
  }

  Recipe base() => RecipeFactory.build(createdBy: 'owner');

  Recipe onProfile() => base().copyWith(showOnProfile: true);

  Recipe sharedWith() => base().copyWith(
    socialData: const RecipeSocialData(
      ownerId: 'owner',
      memberPermissions: {
        'owner': ResourcePermission.admin,
        'friend': ResourcePermission.viewer,
      },
    ),
  );

  Recipe ownerOnly() => base().copyWith(
    socialData: const RecipeSocialData(
      ownerId: 'owner',
      memberPermissions: {'owner': ResourcePermission.admin},
    ),
  );

  test('a mild word passes on a private recipe', () {
    expect(check(base(), 'Sätt in i fan oven'), isNull);
  });

  test('a mild word passes when shared too', () {
    expect(check(onProfile(), 'Sätt in i fan oven'), isNull);
    expect(check(sharedWith(), 'Sätt in i fan oven'), isNull);
  });

  test('a coarse word never fails a private recipe', () {
    expect(check(base(), 'fuck'), isNull);
    expect(check(ownerOnly(), 'fuck'), isNull);
  });

  test('a coarse word fails a recipe on the profile', () {
    expect(check(onProfile(), 'fuck'), isNotNull);
  });

  test('a coarse word fails a recipe shared with someone else', () {
    expect(check(sharedWith(), 'fuck'), isNotNull);
  });

  test('a coarse word fails a suggestion to a recipe one is invited to', () {
    expect(check(invitedRecipe('r1'), 'fuck'), isNotNull);
  });

  test('a new recipe with no original is never checked', () {
    final state = RecipeFormState();
    addTearDown(state.dispose);
    expect(state.recipeTextCheck('instruction')('fuck'), isNull);
  });
}
