// BUT-2518 del 3: the recipe editor's step list shows the recipe's step
// headings, a heading renamed there is what the save writes, and a
// heading-only edit counts as an unsaved change.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/edit_recipe_view.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../views/design_states/hosts/recipe_hosts.dart'
    show editRecipeHostFor;
import '../../views/design_states/state_harness.dart';
import '../../views/design_states/state_hosts.dart' show registerHostFallbacks;
import '../../views/design_states/state_runner.dart';

final _row = StateRow(
  view: 'redigera_recept',
  state: 'DEFAULT',
  drawing: '-',
  evidence: '-',
  host: '-',
  hostFile: '-',
  hostNote: null,
  block288Category: '-',
  ownerNow: null,
);

Recipe _dish() => RecipeFactory.build(
  id: 'r-biffar',
  title: 'Biffar med sås',
  createdBy: 'test-user-123',
  ingredients: const ['500 g färs', '3 dl grädde'],
  instructions: const ['Forma biffarna', 'Stek', 'Koka upp grädden'],
).copyWith(instructionSections: const ['Biffar', 'Biffar', 'Sås']);

Future<StateRun> _pump(WidgetTester tester) => atFixedClock(
  tester,
  () => pumpState(
    tester,
    _row,
    Brightness.light,
    size: const Size(420, 5000),
    host: editRecipeHostFor(_dish()),
  ),
);

RecipeFormViewModel _vm(WidgetTester tester) => tester
    .element(find.byKey(const ValueKey('step_hdr_hdr_0')))
    .read<RecipeFormViewModel>();

void main() {
  setUpAll(registerHostFallbacks);

  testWidgets("the step list shows the recipe's headings and nothing is "
      'unsaved on open', (tester) async {
    final run = await _pump(tester);

    expect(find.byType(EditRecipeView), findsOneWidget);
    expect(find.byKey(const ValueKey('step_hdr_hdr_0')), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Biffar'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Sås'), findsOneWidget);
    expect(_vm(tester).hasUnsavedChanges, isFalse);

    await finishState(tester, run);
  });

  testWidgets('renaming a step heading is unsaved and is what the save '
      'writes', (tester) async {
    final run = await _pump(tester);

    await tester.enterText(find.widgetWithText(TextField, 'Sås'), 'Gräddsås');
    await tester.pumpAndSettle();

    final vm = _vm(tester);
    expect(vm.hasUnsavedChanges, isTrue);
    expect(vm.state.createRecipe().core.instructionSections, [
      'Biffar',
      'Biffar',
      'Gräddsås',
    ]);

    await finishState(tester, run);
  });
}
