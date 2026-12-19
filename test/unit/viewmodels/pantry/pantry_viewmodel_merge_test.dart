/// BUT-2561 del 4: the count of own rows waiting for "Lägg ihop" and the
/// outcomes of the merge.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/pantry/household_pantry_merge_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';

class _MockPantryService extends Mock implements PantryService {}

class _MockIngredientRepository extends Mock implements IngredientRepository {}

class _MockMergeService extends Mock implements HouseholdPantryMergeService {}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  late _MockPantryService pantry;
  late _MockMergeService merge;

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    pantry = _MockPantryService();
    merge = _MockMergeService();
    when(() => pantry.getAll(any())).thenAnswer((_) async => []);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  String? userId() =>
      production.ServiceLocator.get<PermissionService>().currentUserId;

  PantryViewModel build({HouseholdPantryMergeService? service}) =>
      PantryViewModel(
        pantryService: pantry,
        ingredientRepository: _MockIngredientRepository(),
        mergeService: service,
      );

  test('the count is read after the pantry loads', () async {
    when(
      () => merge.pendingOwnRows(any()),
    ).thenAnswer((_) async => (items: 4, boxes: 0));
    final vm = build(service: merge);

    await vm.loadPantry();

    expect(userId(), isNotNull);
    expect(vm.ownItemsToMerge, 4);
    vm.dispose();
  });

  test('without the service there is nothing to offer', () async {
    final vm = build();
    await vm.loadPantry();
    expect(vm.ownItemsToMerge, 0);
    vm.dispose();
  });

  test('a failed check is 0 and never an error state', () async {
    when(() => merge.pendingOwnRows(any())).thenThrow(StateError('offline'));
    final vm = build(service: merge);

    await vm.loadPantry();

    expect(vm.ownItemsToMerge, 0);
    expect(vm.hasError, isFalse);
    vm.dispose();
  });

  test('boxes are counted beside the rows', () async {
    when(
      () => merge.pendingOwnRows(any()),
    ).thenAnswer((_) async => (items: 4, boxes: 2));
    final vm = build(service: merge);

    await vm.loadPantry();

    expect(vm.ownItemsToMerge, 4);
    expect(vm.ownBoxesToMerge, 2);
    vm.dispose();
  });

  group('mergeOwnPantry', () {
    test('a full household fridge is boxesTooLarge, and says so', () async {
      when(
        () => merge.pendingOwnRows(any()),
      ).thenAnswer((_) async => (items: 0, boxes: 2));
      final vm = build(service: merge);
      await vm.loadPantry();
      when(
        () => merge.merge(any()),
      ).thenThrow(const HouseholdMealBoxesTooLargeException());

      expect(await vm.mergeOwnPantry(), PantryMergeOutcome.boxesTooLarge);
      expect(vm.ownBoxesToMerge, 2);
      vm.dispose();
    });

    Future<PantryViewModel> withRows() async {
      when(
        () => merge.pendingOwnRows(any()),
      ).thenAnswer((_) async => (items: 2, boxes: 0));
      final vm = build(service: merge);
      await vm.loadPantry();
      expect(vm.ownItemsToMerge, 2);
      return vm;
    }

    test('merged clears the count and notifies', () async {
      final vm = await withRows();
      when(() => merge.merge(any())).thenAnswer(
        (_) async =>
            const HouseholdPantryMergeResult(moved: 2, merged: 0, skipped: 0),
      );
      // The server now holds the rows, so the reload finds none.
      when(
        () => merge.pendingOwnRows(any()),
      ).thenAnswer((_) async => (items: 0, boxes: 0));
      var notified = 0;
      vm.addListener(() => notified++);

      final outcome = await vm.mergeOwnPantry();

      expect(outcome, PantryMergeOutcome.merged);
      expect(vm.ownItemsToMerge, 0);
      expect(notified, greaterThan(0));
      vm.dispose();
    });

    test('a full household pantry is tooLarge and keeps the count', () async {
      final vm = await withRows();
      when(
        () => merge.merge(any()),
      ).thenThrow(const HouseholdPantryTooLargeException());

      expect(await vm.mergeOwnPantry(), PantryMergeOutcome.tooLarge);
      expect(vm.ownItemsToMerge, 2);
      vm.dispose();
    });

    test('a switched-off server is disabled and keeps the count', () async {
      final vm = await withRows();
      when(
        () => merge.merge(any()),
      ).thenAnswer((_) async => const HouseholdPantryMergeResult.disabled());

      expect(await vm.mergeOwnPantry(), PantryMergeOutcome.disabled);
      expect(vm.ownItemsToMerge, 2);
      vm.dispose();
    });

    test('any other error is failed and sets no error state', () async {
      final vm = await withRows();
      when(() => merge.merge(any())).thenThrow(StateError('boom'));

      expect(await vm.mergeOwnPantry(), PantryMergeOutcome.failed);
      expect(vm.ownItemsToMerge, 2);
      expect(vm.hasError, isFalse);
      vm.dispose();
    });
  });
}
