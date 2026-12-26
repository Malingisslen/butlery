/// "Anpassa" for one dish (BUT-2488): what is picked is what is judged and
/// handed on.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';

const _oat = SwapOption(name: 'havregrädde', row: '2 dl havregrädde');
const _soy = SwapOption(name: 'sojagrädde', row: '2 dl sojagrädde');
const _cream = SwappableRow(
  index: 0,
  food: 'grädde',
  row: '2 dl grädde',
  options: [_oat, _soy],
);
const _chicken = SwappableRow(
  index: 1,
  food: 'kycklingfiléer',
  row: '500 g kycklingfiléer',
);

class _Adaptations implements DishAdaptations {
  final judged = <Completer<AdaptedVerdict>>[];
  bool broken = false;

  @override
  Future<DishAdaptationOffer> offersFor(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required UserAllergenPreferences avoided,
    List<PantryItem> pantry = const [],
  }) async => broken
      ? throw StateError('no registry')
      : const DishAdaptationOffer(
          first: [
            DishAdaptation(
              keys: {'mjölk'},
              rows: [_cream],
              verdict: AdaptedVerdict.free,
            ),
          ],
        );

  @override
  Future<List<SwappableRow>> rowsToSwap(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required UserAllergenPreferences avoided,
    List<PantryItem> pantry = const [],
  }) async => const [_cream, _chicken];

  @override
  Future<AdaptedVerdict> judge(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required Map<int, String> swaps,
    required Set<String> keys,
  }) {
    judged.add(Completer());
    return judged.last.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final recipe = Recipe.personal(
    title: 'Gryta',
    description: '',
    ingredients: const ['2 dl grädde', '4 kycklingfiléer'],
    instructions: const ['Koka.'],
    mealType: 'middag',
    portions: 4,
    timeMinutes: 10,
  );
  late _Adaptations adaptations;

  Future<AdaptDishViewModel> opened({
    List<EntryVariant> variants = const [],
    bool pantryFails = false,
  }) async {
    final vm = AdaptDishViewModel(
      recipe: recipe,
      variants: variants,
      adaptations: adaptations,
      avoided: () async => UserAllergenPreferences.none,
      pantry: () async => pantryFails ? throw StateError('offline') : const [],
      search: (_) async => const [],
    );
    addTearDown(vm.dispose);
    await vm.load();
    return vm;
  }

  setUp(() => adaptations = _Adaptations());

  test('a card is ready with the first option on each row', () async {
    final vm = await opened(pantryFails: true);
    expect(vm.failed, isFalse);
    expect(vm.first!.single.swaps, {0: '2 dl havregrädde'});
    expect(vm.first!.single.usable, isTrue);
  });

  test('another option is judged before it can be used', () async {
    final vm = await opened();
    final card = vm.first!.single;
    unawaited(vm.pick(card, _cream, _soy));
    expect(card.swaps, {0: '2 dl sojagrädde'});
    expect(card.usable, isFalse);

    adaptations.judged.single.complete(AdaptedVerdict.contains);
    await pumpEventQueue();
    expect(card.usable, isFalse);
  });

  test('a late answer for an earlier pick is not taken', () async {
    final vm = await opened();
    final card = vm.first!.single;
    unawaited(vm.pick(card, _cream, _soy));
    final late = adaptations.judged.last;
    unawaited(vm.pick(card, _cream, _oat));
    adaptations.judged.last.complete(AdaptedVerdict.contains);
    await pumpEventQueue();
    late.complete(AdaptedVerdict.free);
    await pumpEventQueue();
    expect(card.verdict, AdaptedVerdict.contains);
  });

  test('the amount starts at the recipe and is stepped', () async {
    final vm = await opened();
    vm.chooseFood(_chicken, 'räkor');
    expect(vm.ownSwaps, {1: '500 g räkor'});
    vm.stepAmount(1, up: false);
    expect(vm.ownSwaps, {1: '450 g räkor'});
    vm.chooseOption(_cream, _oat);
    for (var i = 0; i < 9; i++) {
      vm.stepAmount(0, up: false);
    }
    expect(vm.canStepDown(0), isFalse);
    expect(vm.ownSwaps[0], '½ dl havregrädde');
    vm.useRecipeFood(1);
    expect(vm.ownSwaps.keys, [0]);
  });

  test('a food the row has no room for cannot be chosen', () async {
    final vm = await opened();
    final long = 'räkor' * 12;
    expect(vm.canChoose(_chicken, 'räkor'), isTrue);
    expect(vm.canChoose(_chicken, long), isFalse);
    vm.chooseFood(_chicken, long);
    expect(vm.ownChanged, isFalse);
  });

  test('a swap already made is there, and can be the recipe again', () async {
    final vm = await opened(
      variants: [
        EntryVariant(
          kind: EntryVariantKind.swap,
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf('2 dl grädde'),
          chosen: '2 dl havregrädde',
        ),
      ],
    );
    expect(vm.ownOn(0)!.name, 'havregrädde');
    expect(vm.ownChanged, isFalse);
    vm.useRecipeFood(0);
    expect(vm.ownSwaps, isEmpty);
    expect(vm.ownBack, {0});
  });

  test('says when the swaps could not be worked out', () async {
    adaptations.broken = true;
    final vm = await opened();
    expect(vm.failed, isTrue);
    expect(vm.first, isEmpty);
  });
}
