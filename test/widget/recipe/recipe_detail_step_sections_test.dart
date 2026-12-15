// BUT-2518 del 3: the recipe page draws step headings, and a baked-in part's
// "från <original>" line opens the original only when that recipe is
// already loaded (no new read).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../views/design_states/hosts/recipe_hosts.dart'
    show recipeDetailHostFor;
import '../../views/design_states/state_harness.dart';
import '../../views/design_states/state_hosts.dart' show registerHostFallbacks;
import '../../views/design_states/state_runner.dart';

final _row = StateRow(
  view: 'receptdetalj',
  state: 'DEFAULT',
  drawing: '-',
  evidence: '-',
  host: '-',
  hostFile: '-',
  hostNote: null,
  block288Category: '-',
  ownerNow: null,
);

final _original = RecipeFactory.build(
  id: 'r-sas',
  title: 'Gräddsås med timjan',
);

Recipe _dish({String? sourceRecipeId = 'r-sas'}) {
  final recipe =
      RecipeFactory.build(
        id: 'r-biffar',
        title: 'Biffar med sås',
        ingredients: const ['500 g färs', '3 dl grädde'],
        instructions: const ['Forma biffarna', 'Koka upp grädden'],
      ).copyWith(
        instructionSections: const ['Biffar', 'Sås'],
        structuredIngredients: const [
          RecipeIngredient(name: 'färs', raw: '500 g färs', section: 'Biffar'),
          RecipeIngredient(name: 'grädde', raw: '3 dl grädde', section: 'Sås'),
        ],
      );
  recipe.core.embeddedParts = [
    EmbeddedPart(
      heading: 'Sås',
      sourceTitle: 'Gräddsås med timjan',
      sourceRecipeId: sourceRecipeId,
      status: EmbeddedPartStatus.ready,
    ),
  ];
  return recipe;
}

Future<StateRun> _pump(
  WidgetTester tester,
  Recipe recipe, {
  List<Recipe> library = const [],
}) => atFixedClock(
  tester,
  () => pumpState(
    tester,
    _row,
    Brightness.light,
    size: const Size(400, 4000),
    host: recipeDetailHostFor(recipe, library: library),
  ),
);

void main() {
  setUpAll(registerHostFallbacks);

  testWidgets('step headings show, and "från" opens the loaded original', (
    tester,
  ) async {
    final run = await _pump(tester, _dish(), library: [_original]);

    // Each heading shows over the ingredients, and again over the steps once
    // the Instruktioner tab is open.
    expect(find.text('BIFFAR'), findsOneWidget);
    expect(find.text('från Gräddsås med timjan'), findsWidgets);

    final handle = tester.ensureSemantics();
    final open = find.bySemanticsLabel(RegExp('Öppna originalreceptet'));
    expect(open, findsWidgets);
    handle.dispose();

    await tester.tap(find.text('Instruktioner'));
    await tester.pumpAndSettle();
    expect(find.text('BIFFAR'), findsOneWidget);
    await tester.tap(find.text('Ingredienser'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('från Gräddsås med timjan').first);
    await tester.pumpAndSettle();
    final top = ModalRoute.of(tester.element(find.byType(Scaffold).last))!;
    expect(top.settings.name, Routes.recipeDetail);
    expect((top.settings.arguments as Recipe?)?.id, 'r-sas');

    await finishState(tester, run);
  });

  testWidgets('an original that is not loaded is named but cannot be opened', (
    tester,
  ) async {
    final run = await _pump(tester, _dish());

    expect(find.text('från Gräddsås med timjan'), findsWidgets);
    final handle = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel(RegExp('Öppna originalreceptet')),
      findsNothing,
    );
    handle.dispose();

    await finishState(tester, run);
  });

  testWidgets('a part pointing at the dish itself cannot be opened', (
    tester,
  ) async {
    final run = await _pump(tester, _dish(sourceRecipeId: 'r-biffar'));

    final handle = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel(RegExp('Öppna originalreceptet')),
      findsNothing,
    );
    handle.dispose();

    await finishState(tester, run);
  });
}
