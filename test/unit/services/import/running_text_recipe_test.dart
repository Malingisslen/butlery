/// A recipe written as running text is imported with a row for each food
/// (BUT-2749). Only the import itself is used here; the recipe is invented.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/text_import_strategy.dart';

const _text = '''
Havrerutor till fikat

Till degen - 125 g smör, 3 msk socker och 2 dl vetemjöl.

Blanda allt i en skål. Tryck ut degen i en form och grädda i ugnen på 200 grader i 15 minuter.
''';

void main() {
  test('a recipe in running text gives a row for each food', () async {
    final recipe = (await TextImportStrategy().import(_text)).recipe!;

    expect(
      recipe.ingredients,
      containsAllInOrder(['125 g smör', '3 msk socker', '2 dl vetemjöl']),
    );
  });
}
