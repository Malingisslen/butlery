/// BUT-2561: the fridge list reads again when the person's boxes move between
/// their own and the household's, and Ångra refused for another member
/// reaches the view as its own type.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/interfaces/meal_box_repository.dart';
import 'package:butlery/services/menu/meal_box_service.dart';
import 'package:butlery/viewmodels/pantry/meal_boxes_viewmodel.dart';

import '../../../test_support/base_unit_test.dart';

class _MockService extends Mock implements MealBoxService {}

MealBox _box(String id) => MealBox(
  id: id,
  recipeTitle: 'Gryta $id',
  location: MealBoxLocation.fridge,
  storedOn: DateTime(2026, 1, 2),
  count: 2,
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_box('fallback'));
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  late _MockService service;
  late StreamController<void> changes;

  setUp(() {
    service = _MockService();
    changes = StreamController<void>.broadcast();
  });

  tearDown(() async {
    await changes.close();
  });

  MealBoxesViewModel build() =>
      MealBoxesViewModel(service: () => service, scopeChanges: changes.stream);

  test('a scope change reads the list again and shows the new boxes', () async {
    when(() => service.list()).thenAnswer((_) async => [_box('own')]);
    final vm = build();
    await vm.load();
    expect(vm.boxes.map((b) => b.id), ['own']);

    when(() => service.list()).thenAnswer((_) async => [_box('household')]);
    changes.add(null);
    await pumpEventQueue();

    expect(vm.boxes.map((b) => b.id), ['household']);
    vm.dispose();
  });

  test('a failed re-read keeps what is shown', () async {
    when(() => service.list()).thenAnswer((_) async => [_box('own')]);
    final vm = build();
    await vm.load();

    when(() => service.list()).thenThrow(StateError('offline'));
    changes.add(null);
    await pumpEventQueue();

    expect(vm.boxes.map((b) => b.id), ['own']);
    vm.dispose();
  });

  test('a disposed view model no longer listens', () async {
    when(() => service.list()).thenAnswer((_) async => [_box('own')]);
    final vm = build();
    await vm.load();
    clearInteractions(service);

    vm.dispose();
    changes.add(null);
    await pumpEventQueue();

    verifyNever(() => service.list());
  });

  test(
    'Ångra refused for another member is thrown, not a plain false',
    () async {
      when(() => service.list()).thenAnswer((_) async => [_box('a')]);
      when(
        () => service.restore(any()),
      ).thenThrow(const MealBoxChangedByOtherException());
      when(
        () => service.undoMove(any(), any()),
      ).thenThrow(const MealBoxChangedByOtherException());
      final vm = build();

      await expectLater(
        vm.restore(_box('a')),
        throwsA(isA<MealBoxChangedByOtherException>()),
      );
      await expectLater(
        vm.undoMove(_box('a'), 'b'),
        throwsA(isA<MealBoxChangedByOtherException>()),
      );
      vm.dispose();
    },
  );

  test('another Ångra failure is false', () async {
    when(() => service.restore(any())).thenThrow(StateError('denied'));
    final vm = build();

    expect(await vm.restore(_box('a')), isFalse);
    vm.dispose();
  });
}
