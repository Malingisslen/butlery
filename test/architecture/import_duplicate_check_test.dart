/// BUT-2552: a view cannot open an imported recipe, or save a ticked batch,
/// without going through [ImportResultHandler]'s duplicate question.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _handler = 'lib/views/smart_import/import_result_handler.dart';

/// Calls that reach the form or the save without asking.
final _bypass = RegExp(
  r'\bhandOffRecipeToForm\(|\.saveSelectedRecipes\(|\bnavigateToRecipeEditor\(',
);

/// Files that may hand the form an `initialRecipe`, and why.
const _allowedInitialRecipe = {
  _handler, // asks first
  'lib/widgets/import/recipe_form_handoff.dart', // only reached from it
  'lib/core/router/manual_entry_route.dart', // reads the argument
  'lib/views/recipe_detail_view.dart', // a copy of an own or shared recipe
  'lib/views/mina_recept/invited_recipe_actions.dart', // a copy of an invited one
  'lib/views/onboarding/onboarding_import_page.dart', // a new, empty account
  'lib/widgets/import/batch_import_preview.dart', // review inside a picker; asks first
  // the dish's own version of a recipe already held, not an import
  'lib/views/recipe_detail/handlers/recipe_adapt_handler.dart',
};

/// The one hand-off after an assisted import, which asked before it saved.
const _assisted =
    'ImportResultHandler.navigateToRecipeEditor(context, recipe);';

List<String> _bypasses(String path, String source) {
  if (path == _handler) return const [];
  final body = path == 'lib/views/smart_import/import_flows.dart'
      ? source.replaceFirst(_assisted, '')
      : source;
  return [
    for (final match in _bypass.allMatches(body)) '$path: ${match.group(0)}',
  ];
}

Iterable<File> _dartFiles(String dir) => Directory(dir)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

String _path(File file) => file.path.replaceAll(r'\', '/');

void main() {
  test('no view opens or saves an import past the duplicate question', () {
    expect([
      for (final file in _dartFiles('lib/views'))
        ..._bypasses(_path(file), file.readAsStringSync()),
    ], isEmpty);
  });

  test('only the listed files hand the form a recipe', () {
    final found = {
      for (final file in _dartFiles('lib'))
        if (file.readAsStringSync().contains("'initialRecipe'")) _path(file),
    };
    expect(found.difference(_allowedInitialRecipe), isEmpty);
  });

  test('the matcher sees a view that skips the question', () {
    expect(
      _bypasses(
        'lib/views/new_import_view.dart',
        'handOffRecipeToForm(context, recipe); vm.saveSelectedRecipes(all);',
      ),
      hasLength(2),
    );
  });
}
