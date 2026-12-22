// BUT-2519: a dish with a missing baked-in part holds no diet.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/widgets/recipe/collection_insights_card.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/helpers/correction_reader.dart';

Recipe _vegetarian(
  String id, {
  bool missingPart = false,
  String version = kTagGeneratorVersion,
  bool overriddenFree = false,
}) {
  final recipe = RecipeFactory.build(id: id, title: 'Rätt $id');
  recipe.core.tagResult = TagResult(
    tags: const {},
    allergenStatus: const {},
    dietaryStatus: const {'vegetarisk': TriState.free},
    coverage: 1,
    generatedAt: DateTime(2026, 12, 1),
    generatorVersion: version,
  );
  if (overriddenFree) {
    recipe.core.tagOverrides = const TagOverrides(
      dietaryOverrides: {'vegetarisk': TriState.free},
    );
  }
  if (missingPart) {
    recipe.core.embeddedParts = const [
      EmbeddedPart(
        heading: 'Vaniljkräm',
        sourceTitle: 'Vaniljkräm',
        status: EmbeddedPartStatus.missing,
      ),
    ];
  }
  return recipe.correctedBy();
}

Future<void> _pumpExpanded(WidgetTester tester, List<Recipe> recipes) async {
  await tester.pumpWidget(
    createLocalizedTestApp(child: CollectionInsightsCard(recipes: recipes)),
  );
  await tester.tap(find.byType(ExpansionTile));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => readRecipesAs(kViewerId));

  testWidgets('every vegetarian dish counts when no part is missing', (
    tester,
  ) async {
    await _pumpExpanded(tester, [
      for (final id in ['a', 'b', 'c', 'd']) _vegetarian(id),
    ]);

    expect(find.text('100% vegetariskt'), findsOneWidget);
  });

  testWidgets('a dish with a missing part is not counted as vegetarian', (
    tester,
  ) async {
    await _pumpExpanded(tester, [
      _vegetarian('a'),
      _vegetarian('b'),
      _vegetarian('c'),
      _vegetarian('d', missingPart: true),
    ]);

    expect(find.text('75% vegetariskt'), findsOneWidget);
    expect(find.text('100% vegetariskt'), findsNothing);
  });

  testWidgets('a vegetarian dish from old tagging is not counted', (
    tester,
  ) async {
    await _pumpExpanded(tester, [
      _vegetarian('a'),
      _vegetarian('b'),
      _vegetarian('c'),
      _vegetarian('d', version: '1.0.0'),
    ]);

    expect(find.text('75% vegetariskt'), findsOneWidget);
  });

  testWidgets('the same old-tagging dish counts once the user marks it '
      'vegetarisk', (tester) async {
    await _pumpExpanded(tester, [
      _vegetarian('a'),
      _vegetarian('b'),
      _vegetarian('c'),
      _vegetarian('d', version: '1.0.0', overriddenFree: true),
    ]);

    expect(find.text('100% vegetariskt'), findsOneWidget);
  });

  testWidgets('counts the diets under the keys the tagger writes', (
    tester,
  ) async {
    const keys = ['vegetarisk', 'vegansk', 'pescetarian'];
    expect(DietaryConfig.allKeys, containsAll(keys));
    Recipe dish(String id) {
      final recipe = RecipeFactory.build(id: id, title: 'Rätt $id');
      recipe.core.tagResult = TagResult(
        tags: const {},
        allergenStatus: const {},
        dietaryStatus: {for (final k in keys) k: TriState.free},
        coverage: 1,
        generatedAt: DateTime(2026, 12, 1),
        generatorVersion: kTagGeneratorVersion,
      );
      return recipe;
    }

    await _pumpExpanded(tester, [
      for (final id in ['a', 'b', 'c', 'd']) dish(id),
    ]);

    expect(find.text('100% vegetariskt'), findsOneWidget);
    expect(find.text('100% veganskt'), findsOneWidget);
    expect(find.text('100% pescetarianskt'), findsOneWidget);
  });
}
