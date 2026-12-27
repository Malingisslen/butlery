// BUT-2488 del 5: cooking a dish where one person's portion differs.

library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/viewmodels/cooking_mode_viewmodel.dart';

import '../infrastructure/factories/recipe_factory.dart';

void main() {
  final recipe = RecipeFactory.build(
    id: 'r1',
    title: 'Kyckling med ris',
    ingredients: const ['600 g kycklingfilé', '4 dl ris'],
    instructions: const ['Stek kycklingfilé.'],
    portions: 4,
  );
  final variants = [
    EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf('600 g kycklingfilé'),
      chosen: '600 g halloumi',
      kind: EntryVariantKind.portionSwap,
      reasonKey: 'vegetarisk',
    ).sharedBy((
      group: 0,
      self: false,
      names: const ['Elsa'],
      unnamed: 0,
      nth: 1,
      portions: 1,
      total: 4,
    )),
  ];

  List<String> lines(CookingModeViewModel vm) => [
    for (final part in vm.portionLines[0]!) part.text,
  ];

  test('the two rows follow the portion stepper and the row cannot be '
      'saved over', () {
    final vm = CookingModeViewModel(recipe: recipe, weekVariants: variants);
    addTearDown(vm.dispose);

    expect(lines(vm), ['450 g kycklingfilé', '150 g halloumi']);
    expect(vm.stepQuantities.single.single.label, '450 g');
    expect(vm.isSwappedForWeek(0), isTrue);

    vm.updatePortions(6);
    expect(lines(vm), ['750 g kycklingfilé', '150 g halloumi']);
  });
}
