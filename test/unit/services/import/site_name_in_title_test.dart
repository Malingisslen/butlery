import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/heuristics/ingredient_line_detector.dart';
import 'package:butlery/services/import/recipe_title_picker.dart';

void main() {
  for (final (title, url, clean) in [
    ('Bullar - NEFF', 'https://www.neff-hem.example/x', 'Bullar'),
    ('Soppa – Annas Kök', 'https://annaskok.example/soppa', 'Soppa'),
    ('Lax - med dill', 'https://annaskok.example/lax', 'Lax - med dill'),
    ('Kyckling-curry', 'https://curry.example/x', 'Kyckling-curry'),
    ('Bullar - NEFF', 'inte en adress', 'Bullar - NEFF'),
  ]) {
    test('"$title" from $url is "$clean"', () {
      expect(RecipeTitlePicker.withoutSiteName(title, url), clean);
    });
  }

  test('a date is no ingredient line', () {
    expect(
      IngredientLineDetector.findIngredientLines([
        '29 februari 2024',
        '2024-02-29',
        '2 dl mjölk',
        '3 majskolvar',
      ]),
      [2, 3],
    );
  });
}
