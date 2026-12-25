/// A slip in a pantry add ("mjökl") and its Ångra (Malin 2026-12-24).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/shopping_list_factory.dart';
import '../../../test_support/base_unit_test.dart';

class _MockPantryService extends Mock implements PantryService {}

class _MockRegistry extends Mock implements IngredientRegistryService {}

class _MockShoppingService extends Mock implements UnifiedShoppingService {}

class _MockIngredientRepository extends Mock implements IngredientRepository {}

PantryItem _row(String id, String name) => PantryItem(
  id: id,
  ingredientName: name,
  quantity: 2,
  unit: 'dl',
  location: PantryLocation.fridge,
  expiryDate: DateTime(2027),
  note: 'öppnad',
  addedAt: DateTime(2026),
);

void main() {
  late _MockPantryService service;
  late PantryViewModel vm;
  final corrected = _row('right', 'Mjölk');

  setUpAll(BaseUnitTest.setupUnit);
  tearDownAll(BaseUnitTest.teardownUnit);

  void answerAdd(Future<PantryItem> Function() answer) => when(
    () => service.addFromText(
      any(),
      any(),
      quantity: any(named: 'quantity'),
      unit: any(named: 'unit'),
      location: any(named: 'location'),
      expiryDate: any(named: 'expiryDate'),
      note: any(named: 'note'),
      isStaple: any(named: 'isStaple'),
    ),
  ).thenAnswer((_) => answer());

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    service = _MockPantryService();
    vm = PantryViewModel(
      pantryService: service,
      ingredientRepository: _MockIngredientRepository(),
    );
    answerAdd(() async => corrected);
    expect(await vm.addItemFromText('Mjölk'), corrected);
  });

  tearDown(() async {
    vm.dispose();
    await TestServiceLocator.reset();
  });

  test('a slip gets the name meant, a name already at home does not', () async {
    expect(vm.correctedName('toalettpaper'), 'Toalettpapper');

    answerAdd(() async => _row('own', 'toalettpaper'));
    await vm.addItemFromText('toalettpaper');
    expect(vm.correctedName('toalettpaper'), isNull);
  });

  test('the ingredients are what a slip is put right to, and a name on a '
      'list is no slip', () async {
    final registry = _MockRegistry();
    when(() => registry.allIngredients).thenReturn({'kyckling', 'lax'});
    TestServiceLocator.registerMock<IngredientRegistryService>(registry);
    expect(vm.correctedName('kycklign'), 'Kyckling');

    final shopping = _MockShoppingService();
    when(() => shopping.lists).thenReturn([
      ShoppingListFactory.build(
        items: [UnifiedShoppingItem.basic(name: 'Kycklign', amount: 1)],
      ),
    ]);
    TestServiceLocator.registerMock<UnifiedShoppingService>(shopping);
    expect(vm.correctedName('kycklign'), isNull);
  });

  test('Ångra puts what was typed in the corrected row\'s place', () async {
    final typed = _row('typed', 'mjökl');
    answerAdd(() async => typed);
    when(() => service.removeItem(any(), 'right')).thenAnswer((_) async {});

    expect(await vm.putBackName(corrected, 'mjökl'), isTrue);

    expect(vm.items, [typed]);
    verifyInOrder([
      () => service.addFromText(
        any(),
        'mjökl',
        quantity: 2,
        unit: 'dl',
        location: PantryLocation.fridge,
        expiryDate: DateTime(2027),
        note: 'öppnad',
      ),
      () => service.removeItem(any(), 'right'),
    ]);
  });

  test('the corrected row stays when the new one cannot be saved', () async {
    answerAdd(() async => throw Exception('offline'));

    expect(await vm.putBackName(corrected, 'mjökl'), isFalse);

    expect(vm.items, [corrected]);
    verifyNever(() => service.removeItem(any(), any()));
  });

  test('a corrected row that cannot be removed is reported', () async {
    answerAdd(() async => _row('typed', 'mjökl'));
    when(
      () => service.removeItem(any(), any()),
    ).thenAnswer((_) async => throw Exception('refused'));

    expect(await vm.putBackName(corrected, 'mjökl'), isFalse);
    expect(await vm.undoAdd(corrected), isFalse);
  });
}
