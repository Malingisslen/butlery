import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/admin/food_correction.dart';
import 'package:butlery/viewmodels/admin/food_corrections_viewmodel.dart';

import '../../../test_support/base_unit_test.dart';
import '../../../test_support/ingredient_review_fixtures.dart';

const _food = FoodCorrection(
  id: 'a',
  name: 'mjöl',
  kind: FoodCorrectionKind.food,
  target: '12',
  count: 4,
  lastSeenDay: '2026-12-20',
);

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  late FakeFoodCorrectionRepository repo;
  late FoodCorrectionsViewModel vm;

  setUp(() {
    repo = FakeFoodCorrectionRepository([_food]);
    vm = FoodCorrectionsViewModel(
      repository: repo,
      foodName: (number) async => number == 12 ? 'Vetemjöl' : null,
    );
  });

  test('load shows the queue with the bundled food name', () async {
    await vm.load();
    expect(vm.hasLoaded, isTrue);
    expect(vm.items, [_food]);
    expect(vm.foodNameOf(_food), 'Vetemjöl');
    expect(vm.error, isNull);
  });

  test('a failed load is an error, not an empty queue', () async {
    repo.fetchError = StateError('denied');
    await vm.load();
    expect(vm.hasLoaded, isTrue);
    expect(vm.error, contains('Kunde inte ladda rättelserna'));
  });

  test('resolve removes the row after the server answered', () async {
    await vm.load();
    final server = Completer<void>();
    repo.onResolve = (_) => server.future;

    final pending = vm.resolve('a');
    expect(vm.isResolving('a'), isTrue);
    expect(vm.items, hasLength(1));
    expect(await vm.resolve('a'), isFalse, reason: 'no second call');

    server.complete();
    expect(await pending, isTrue);
    expect(vm.items, isEmpty);
    expect(repo.resolved, ['a']);
  });

  test('a failed resolve keeps the row', () async {
    await vm.load();
    repo.onResolve = (_) async => throw StateError('offline');

    expect(await vm.resolve('a'), isFalse);
    expect(vm.items, [_food]);
    expect(vm.isResolving('a'), isFalse);
  });
}
