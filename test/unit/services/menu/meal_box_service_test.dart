/// BUT-2486 part 5: listing the fridge and freezer boxes folds eaten lunches
/// into the count and tidies away long-empty boxes.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/meal_box_repository.dart';
import 'package:butlery/services/menu/meal_box_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRepo extends Mock implements MealBoxRepository {}

MealBox _box(
  String id, {
  int count = 0,
  Map<String, int> takes = const {},
  DateTime? updatedAt,
}) => MealBox(
  id: id,
  recipeId: 'r-$id',
  recipeTitle: 'Gryta $id',
  location: MealBoxLocation.fridge,
  storedOn: DateTime(2025, 12, 1),
  count: count,
  takes: takes,
  updatedAt: updatedAt,
);

void main() {
  final today = DateTime(2026, 1, 10, 12);

  late _MockRepo repo;
  late MealBoxService service;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_box('fallback'));
    registerFallbackValue(<String>[]);
    registerFallbackValue(MealBoxLocation.fridge);
    registerFallbackValue(DateTime(2026));
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    repo = _MockRepo();
    // A repository that tidies nothing: the box is shown as stored.
    when(
      () => repo.tidy(
        any(),
        today: any(named: 'today'),
        emptyGrace: any(named: 'emptyGrace'),
      ),
    ).thenAnswer((i) async => i.positionalArguments.first as MealBox);
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = MealBoxService(repository: repo);
  });

  Future<List<MealBox>> listToday(List<MealBox> stored) {
    when(() => repo.list()).thenAnswer((_) async => stored);
    return withClock(Clock.fixed(today), service.list);
  }

  test('an empty box is given 30 days before it is tidied away', () {
    expect(MealBoxService.emptyBoxGrace, const Duration(days: 30));
  });

  test(
    'every box is tidied by the repository with today and the grace',
    () async {
      final a = _box('a', count: 2);
      final b = _box('b', count: 1);

      final shown = await listToday([a, b]);

      expect(shown.map((x) => x.id), ['a', 'b']);
      verify(
        () => repo.tidy(
          a,
          today: today,
          emptyGrace: MealBoxService.emptyBoxGrace,
        ),
      ).called(1);
      verify(
        () => repo.tidy(
          b,
          today: today,
          emptyGrace: MealBoxService.emptyBoxGrace,
        ),
      ).called(1);
    },
  );

  test('the box the repository returns is the one shown', () async {
    final stored = _box('a', count: 5, takes: {'2026-01-05': 2});
    final tidied = _box('a', count: 3);
    when(
      () => repo.tidy(
        stored,
        today: any(named: 'today'),
        emptyGrace: any(named: 'emptyGrace'),
      ),
    ).thenAnswer((_) async => tidied);

    final shown = await listToday([stored]);

    expect(shown.single, same(tidied));
  });

  test('a box the repository deleted or found gone is not returned', () async {
    final stale = _box('stale');
    when(
      () => repo.tidy(
        stale,
        today: any(named: 'today'),
        emptyGrace: any(named: 'emptyGrace'),
      ),
    ).thenAnswer((_) async => null);

    expect(await listToday([stale, _box('kept', count: 1)]), hasLength(1));
  });

  test('a failed tidy still returns the box and the others', () async {
    final failing = _box('bad', count: 3, takes: {'2026-01-05': 1});
    final fine = _box('fine', count: 2);
    when(
      () => repo.tidy(
        failing,
        today: any(named: 'today'),
        emptyGrace: any(named: 'emptyGrace'),
      ),
    ).thenThrow(StateError('offline'));

    final shown = await listToday([failing, fine]);

    expect(shown.map((b) => b.id), ['bad', 'fine']);
    expect(shown.first, same(failing));
  });

  group('writes (part 5b)', () {
    test('a blank title is refused before anything is written', () async {
      final blank = MealBox(
        id: '',
        recipeTitle: '   ',
        location: MealBoxLocation.fridge,
        storedOn: DateTime(2026, 1, 10),
        count: 2,
      );

      await expectLater(service.add(blank), throwsArgumentError);
      verifyNever(() => repo.add(any()));
    });

    test('add returns the id the repository gave', () async {
      when(() => repo.add(any())).thenAnswer((_) async => 'new-id');

      expect(await service.add(_box('x', count: 2)), 'new-id');
    });

    test('setRemaining steps the count by the difference', () async {
      when(() => repo.adjustCount(any(), any())).thenAnswer((_) async {});
      // 5 stored, 2 planned lunches: 3 remain; asking for 2 steps by -1.
      final box = _box('a', count: 5, takes: {'2026-01-12': 2});

      await service.setRemaining(box, 2);

      verify(() => repo.adjustCount('a', -1)).called(1);
      verifyNever(() => repo.setCount(any(), any()));
    });

    test('setRemaining never steps past what the rules allow', () async {
      when(() => repo.adjustCount(any(), any())).thenAnswer((_) async {});
      final box = _box('a', count: 99, takes: {'2026-01-12': 3});

      await service.setRemaining(box, 99);

      // 96 remain and at most 96 can; the request is already met.
      verifyNever(() => repo.adjustCount(any(), any()));
      await service.setRemaining(_box('b', count: 90, takes: {'k': 3}), 99);
      verify(() => repo.adjustCount('b', 9)).called(1);
    });

    test('a refused step reaches the caller', () async {
      when(
        () => repo.adjustCount(any(), any()),
      ).thenThrow(StateError('denied'));

      await expectLater(
        service.setRemaining(_box('a', count: 2), 3),
        throwsStateError,
      );
    });

    test('Ångra refused for another member reaches the caller typed', () async {
      when(
        () => repo.restore(any()),
      ).thenThrow(const MealBoxChangedByOtherException());
      when(
        () => repo.undoMove(any(), any()),
      ).thenThrow(const MealBoxChangedByOtherException());
      final box = _box('a', count: 2);

      await expectLater(
        service.restore(box),
        throwsA(isA<MealBoxChangedByOtherException>()),
      );
      await expectLater(
        service.undoMove(box, 'b'),
        throwsA(isA<MealBoxChangedByOtherException>()),
      );
    });

    test('a refused count reaches the caller', () async {
      when(() => repo.setCount(any(), any())).thenThrow(StateError('denied'));

      await expectLater(service.setCount('a', 1), throwsStateError);
    });

    test(
      'a date in the future is refused before anything is written',
      () async {
        await expectLater(
          withClock(
            Clock.fixed(today),
            () => service.setStoredOn('a', today.add(const Duration(days: 1))),
          ),
          throwsArgumentError,
        );
        verifyNever(() => repo.setStoredOn(any(), any()));
      },
    );

    test('a box with nothing left is not moved', () async {
      final box = _box('a', count: 2, takes: {'2026-01-12': 2});

      await expectLater(
        service.move(box, MealBoxLocation.freezer),
        throwsArgumentError,
      );
      verifyNever(() => repo.move(any(), any(), any()));
    });

    test('a box is not moved to where it already is', () async {
      await expectLater(
        service.move(_box('a', count: 2), MealBoxLocation.fridge),
        throwsArgumentError,
      );
    });

    test('a move is dated today and returns the new id', () async {
      when(() => repo.move(any(), any(), any())).thenAnswer((_) async => 'b');
      final box = _box('a', count: 2);

      final id = await withClock(
        Clock.fixed(today),
        () => service.move(box, MealBoxLocation.freezer),
      );

      expect(id, 'b');
      verify(() => repo.move(box, MealBoxLocation.freezer, today)).called(1);
    });

    test('a box with one portion left can still be moved', () async {
      when(() => repo.move(any(), any(), any())).thenAnswer((_) async => 'b');
      final box = _box('a', count: 3, takes: {'2026-01-12': 2});

      await withClock(
        Clock.fixed(today),
        () => service.move(box, MealBoxLocation.freezer),
      );

      verify(() => repo.move(box, MealBoxLocation.freezer, today)).called(1);
    });

    test('a date up to now is written', () async {
      when(() => repo.setStoredOn(any(), any())).thenAnswer((_) async {});

      await withClock(Clock.fixed(today), () async {
        await service.setStoredOn('a', DateTime(2026, 1, 3));
        await service.setStoredOn('a', today);
      });

      verify(() => repo.setStoredOn('a', DateTime(2026, 1, 3))).called(1);
      verify(() => repo.setStoredOn('a', today)).called(1);
    });

    test('restore and undoMove reach their own repository calls', () async {
      when(() => repo.restore(any())).thenAnswer((_) async {});
      when(() => repo.undoMove(any(), any())).thenAnswer((_) async {});
      final box = _box('a', count: 2);

      await service.restore(box);
      await service.undoMove(box, 'b');

      verify(() => repo.restore(box)).called(1);
      verify(() => repo.undoMove(box, 'b')).called(1);
      verifyNever(() => repo.delete(any()));
    });

    test('a refused delete reaches the caller', () async {
      when(() => repo.delete(any())).thenThrow(StateError('denied'));

      await expectLater(service.remove('a'), throwsStateError);
    });
  });

  test('shown hides a box with nothing left and no lunch planned', () {
    final emptied = _box('empty');
    final planned = _box('planned', takes: {'2026-01-12': 1});
    final full = _box('full', count: 2);

    expect(
      MealBoxService.shown([emptied, planned, full]).map((b) => b.id),
      ['planned', 'full'],
    );
  });
}
