// `recipes`, `personalRecipes`, `ownRecipes` and `getRecipeById` answer with
// the recipes the signed-in user owns. A recipe they are only invited to (BUT-2660) is in
// `libraryRecipes` and `libraryRecipeById`. Reading the wrong one either hides
// an invited recipe or lets it into a backup, a share, a vote or a delete, and
// nothing in the types says which was meant. This lists everyone who reads the
// owned ones and why; a new reader fails here until someone has chosen.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// file -> how many times it reads the owned recipes, and why not the library
const _readers = <String, (int, String)>{
  // Copies and exports the user's own data.
  'lib/services/backup_service.dart': (2, 'a backup holds what the user owns'),
  'lib/core/bootstrap/retagging_start.dart': (
    2,
    'retagging writes the recipe',
  ),
  // Shows the user's recipes to others, or in a week or vote others see.
  'lib/views/social/user_profile_edit_view.dart': (1, 'the public profile'),
  'lib/services/messaging/poll_resolution_operations.dart': (
    1,
    'a group vote',
  ),
  'lib/viewmodels/group_recipe_selection_viewmodel.dart': (1, 'shares'),
  'lib/viewmodels/recipe_selection_viewmodel.dart': (1, 'shares'),
  'lib/services/permissions/recipe_permission_module.dart': (
    2,
    'rights over an owned recipe',
  ),
  'lib/core/di/modules/social_module.dart': (
    3,
    'shares, sends copies of owned recipes only, and whether the user owns a recipe',
  ),
  'lib/core/di/modules/tagging_module.dart': (
    1,
    'retagging after a household answer writes the recipe',
  ),
  'lib/core/di/modules/collaboration_module.dart': (
    1,
    'the owner uses a suggestion on it',
  ),
  'lib/viewmodels/menu/menu_generator/menu_pool_reader.dart': (
    1,
    'the read without a week; OwnWeekLibrary adds the invited ones',
  ),
  'lib/viewmodels/menu/menu_generator/own_week_library.dart': (
    4,
    'a household, group or unknown week',
  ),
  'lib/viewmodels/menu/weekly_menu_plan_viewmodel.dart': (
    1,
    'weekLibrary on a household week',
  ),
  'lib/viewmodels/menu/menu_generator/dish_wish_placement.dart': (
    2,
    'a household wish, and the marks on owned recipes',
  ),
  'lib/services/menu/next_week_service.dart': (
    3,
    'a mark is stored on an owned recipe',
  ),
  'lib/services/menu/own_next_week_marks.dart': (
    2,
    'a mark is stored on an owned recipe',
  ),
  'lib/widgets/menu/dish_wishes/dish_wish_sheet.dart': (1, 'a household wish'),
  // Asks whether the user already has the recipe.
  'lib/services/import/duplicate_recipe_finder.dart': (3, 'duplicates'),
  'lib/viewmodels/file_import_viewmodel.dart': (1, 'duplicates'),
  'lib/viewmodels/archive/archive_import_operations_manager.dart': (
    1,
    'duplicates',
  ),
  // Changes or deletes the recipe document.
  'lib/views/settings/allergen_preferences_view.dart': (
    2,
    'retagging writes the recipe',
  ),
  'lib/viewmodels/recipe_list/recipe_delete_manager.dart': (2, 'deletes'),
  'lib/views/cooking_ingredient_swaps.dart': (1, 'writes'),
  'lib/viewmodels/recipe_compare_viewmodel.dart': (
    5,
    'takes rows from the original into the recipe, and undoes it',
  ),
  'lib/services/recipe/ingredient_swap_action.dart': (2, 'writes'),
  'lib/widgets/recipe/recipe_form/embedded_part_sheets.dart': (
    1,
    'bakes the part into another recipe',
  ),
  'lib/widgets/recipe/recipe_form/embedded_part_heading_menu.dart': (
    1,
    'the original of a baked-in part',
  ),
  'lib/services/family/family_rating_service.dart': (
    1,
    'writes the average to the recipe',
  ),
  'lib/viewmodels/recipe_form_viewmodel.dart': (
    1,
    'related recipes stored on the recipe',
  ),
  'lib/viewmodels/onboarding/sample_menu_seeder.dart': (
    1,
    'recipes it has just created',
  ),
  // Counts what the user has saved, or shows it as theirs.
  'lib/viewmodels/recipe_form/recipe_persistence_manager.dart': (
    2,
    'milestone, and the stored copy of a recipe it has just created',
  ),
  'lib/views/recipe_detail/handlers/recipe_management_handler.dart': (
    2,
    'milestone, and the recipe after its owner edited it',
  ),
  'lib/viewmodels/recipe_detail_viewmodel.dart': (
    4,
    'milestone, and whether an opened or cooked recipe is the user\'s own',
  ),
  'lib/services/notifications/notification_deep_link_router.dart': (
    1,
    'an owned recipe is read from the server',
  ),
  'lib/viewmodels/unified_recipe_viewmodel.dart': (4, 'collection figures'),
  'lib/viewmodels/recipe/recipe_query_viewmodel.dart': (
    2,
    'collection figures and shelves',
  ),
  'lib/viewmodels/recipe/personal_recipe_viewmodel.dart': (
    1,
    'collection figures and shelves',
  ),
  'lib/widgets/common/service/service_widgets.dart': (1, 'hands the list on'),
};

/// What stands before the dot when the member is something else's: an enum, a
/// widget's own field, a view model, an import's answer. Anything not named here
/// counts as the recipe service, so a new name for the service cannot hide.
const _others = {
  'this',
  'widget',
  'viewModel',
  'recipeViewModel',
  'queryVm',
  // The form's helper, whose own read of the service is counted.
  'EmbeddedPartFlow',
  // Enums and collection names.
  'ContentTab',
  'ContentType',
  'FirestoreCollections',
  'MetricCategory',
  'NotificationCategory',
  'OnboardingSetupPhase',
  'OverviewTarget',
  'SharedContentFilter',
  'UniversalShareDialog',
  // A photo or file read into recipes.
  'ai',
  'aiRecipes',
  'found',
  'page',
  'response',
  'result',
  // The week's tray.
  '_tray',
  'before',
  'put',
  't',
  'tray',
  // Admin figures, and the shopping links' way to the service.
  'data',
  '_links',
};

String _code(String source) => source
    .replaceAll('\r\n', '\n')
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

final _member = RegExp(
  r'(?<!\.)\.\s*(?:recipes|personalRecipes|ownRecipes|getRecipeById)\b',
);
final _receiver = RegExp(
  r'([\w$]+)\s*(?:<[^<>]*>)?\s*(?:\([^()]*\))?\s*[!?]?\s*$',
);

int _readIn(String source) {
  final code = _code(source);
  return _member.allMatches(code).where((m) {
    final receiver = _receiver.firstMatch(code.substring(0, m.start))?.group(1);
    return !_others.contains(receiver);
  }).length;
}

void main() {
  test('everyone who reads only the owned recipes is listed', () {
    final found = <String, int>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final n = _readIn(file.readAsStringSync());
      if (n > 0) found[file.path.replaceAll(r'\', '/')] = n;
    }
    expect(
      found,
      {for (final e in _readers.entries) e.key: e.value.$1},
      reason:
          'A recipe the user is invited to is in libraryRecipes and '
          'libraryRecipeById. Read those where the recipe is only shown, '
          'cooked or planned in the user\'s own week, or list the reader here '
          'with why it must see owned recipes only.',
    );
  });

  test('the pattern finds the spellings the code uses', () {
    for (final one in [
      '_recipeService.recipes',
      'service?.recipes',
      '_recipes!.getRecipeById(id)',
      'own: service.getRecipeById,',
      'ServiceLocator.get<UnifiedRecipeService>().personalRecipes',
      'container<UnifiedRecipeService>()\n    .getRecipeById(id)',
      '_links.recipes().recipes',
      '(await library).recipes',
      'services[0].recipes',
      'aNewNameForIt.recipes',
      'libraryRecipes.isEmpty ? a.recipes : b',
    ]) {
      expect(_readIn(one), 1, reason: one);
    }
    for (final none in [
      '_recipeService.libraryRecipes',
      '_recipeService.libraryRecipeById(id)',
      '// service.recipes',
      '[...recipes, one]',
      'NotificationCategory.recipes',
      'recipes.first',
      'const X({required this.recipes});',
    ]) {
      expect(_readIn(none), 0, reason: none);
    }
  });
}
