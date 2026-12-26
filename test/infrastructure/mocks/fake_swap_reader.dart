import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

/// Reads every swapped dish (BUT-2488) as holding what [allergens] says, for
/// a test of a judge rather than of the reading. Undone when the test ends.
void readSwapsAs(Map<String, TriState> allergens) {
  SwappedDish.readAs(_FakeSwapReader(allergens));
  addTearDown(() => SwappedDish.readAs(null));
}

class _FakeSwapReader implements SwapReader {
  const _FakeSwapReader(this.allergens);

  final Map<String, TriState> allergens;

  @override
  Future<void> ready(Recipe recipe, Map<int, String> swaps) async {}

  @override
  SwapReading? readingFor(Recipe recipe, Map<int, String> swaps) => SwapReading(
    rows: [
      for (final (i, row) in recipe.core.ingredients.indexed) swaps[i] ?? row,
    ],
    result: TagResult(
      tags: const {},
      allergenStatus: allergens,
      dietaryStatus: const {},
      coverage: 1,
      generatedAt: DateTime(2026, 12),
      generatorVersion: kTagGeneratorVersion,
    ),
    settled: true,
  );
}
