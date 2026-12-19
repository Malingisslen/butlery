import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/pantry/household_pantry_merge_service.dart';

void main() {
  late HouseholdShareStanding? standing;
  late bool listOn;
  late int ownRows;
  late int merges;
  late HouseholdPantryMergeResult Function() answer;
  late HouseholdPantryScope scope;
  late HouseholdPantryMergeService service;
  late int invalidations;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    standing = (
      householdId: 'h1',
      shared: true,
      pantryMerged: false,
      mealBoxesMerged: false,
    );
    listOn = true;
    ownRows = 0;
    merges = 0;
    invalidations = 0;
    answer = () => const HouseholdPantryMergeResult(
      moved: 2,
      merged: 1,
      skipped: 0,
    );
    scope = HouseholdPantryScope(
      weekEnabled: () => true,
      listEnabled: () => listOn,
      standing: (_) async => standing,
    );
    scope.changes.listen((_) => invalidations++);
    service = HouseholdPantryMergeService(
      scope: scope,
      countOwnRows: (_) async => ownRows,
      merge: () async {
        merges++;
        return answer();
      },
    );
  });

  test('own rows in a shared household are offered, not merged', () async {
    ownRows = 3;
    expect(await service.pendingOwnRows('u1'), (items: 3, boxes: 0));
    expect(merges, 0);
  });

  test(
    'an empty own pantry is merged silently, so the person is recorded',
    () async {
      expect(await service.pendingOwnRows('u1'), (items: 0, boxes: 0));
      expect(merges, 1);
    },
  );

  test('nothing is offered with the list flag off', () async {
    listOn = false;
    ownRows = 3;
    expect(await service.pendingOwnRows('u1'), (items: 0, boxes: 0));
    expect(merges, 0);
  });

  test('nothing is offered to a merged person or a household of one', () async {
    ownRows = 3;
    standing = (
      householdId: 'h1',
      shared: true,
      pantryMerged: true,
      mealBoxesMerged: false,
    );
    expect(await service.pendingOwnRows('u1'), (items: 0, boxes: 0));
    scope.invalidate();
    standing = (
      householdId: 'h1',
      shared: false,
      pantryMerged: false,
      mealBoxesMerged: false,
    );
    expect(await service.pendingOwnRows('u1'), (items: 0, boxes: 0));
    expect(merges, 0);
  });

  test('a merge drops the kept standing so listeners move', () async {
    await service.merge('u1');
    await pumpEventQueue();
    expect(invalidations, 1);
  });

  test('a full household pantry reaches the caller as its own type', () async {
    answer = () => throw const HouseholdPantryTooLargeException();
    await expectLater(
      service.merge('u1'),
      throwsA(isA<HouseholdPantryTooLargeException>()),
    );
  });

  test('the leftover sweep merges rows written after a merge', () async {
    standing = (
      householdId: 'h1',
      shared: true,
      pantryMerged: true,
      mealBoxesMerged: false,
    );
    ownRows = 2;
    await service.sweepLeftovers('u1');
    expect(merges, 1);
  });

  test(
    'the sweep does not call again for the rows the server skipped',
    () async {
      standing = (
        householdId: 'h1',
        shared: true,
        pantryMerged: true,
        mealBoxesMerged: false,
      );
      ownRows = 2;
      answer = () => const HouseholdPantryMergeResult(
        moved: 0,
        merged: 0,
        skipped: 2,
      );
      await service.sweepLeftovers('u1');
      expect(merges, 1);
      await service.sweepLeftovers('u1');
      expect(merges, 1);
      ownRows = 3;
      await service.sweepLeftovers('u1');
      expect(merges, 2);
    },
  );

  test('skipped rows are not offered again', () async {
    ownRows = 2;
    answer = () => const HouseholdPantryMergeResult(
      moved: 0,
      merged: 0,
      skipped: 2,
    );
    await service.merge('u1');
    expect(await service.pendingOwnRows('u1'), (items: 0, boxes: 0));
  });

  test('the sweep does nothing for an unmerged person', () async {
    ownRows = 2;
    await service.sweepLeftovers('u1');
    expect(merges, 0);
  });

  test('a disabled server leaves the standing kept', () async {
    answer = () => const HouseholdPantryMergeResult.disabled();
    await service.merge('u1');
    await pumpEventQueue();
    expect(invalidations, 0);
  });

  group('meal boxes', () {
    late bool boxesOn;
    late int ownBoxes;
    late int boxCalls;
    late List<HouseholdMealBoxMergeResult> boxAnswers;
    late HouseholdPantryMergeService withBoxes;

    setUp(() {
      boxesOn = true;
      ownBoxes = 0;
      boxCalls = 0;
      boxAnswers = [
        const HouseholdMealBoxMergeResult(moved: 2, merged: 0, skipped: 0),
      ];
      withBoxes = HouseholdPantryMergeService(
        scope: scope,
        countOwnRows: (_) async => ownRows,
        merge: () async {
          merges++;
          return answer();
        },
        countOwnBoxes: () async => ownBoxes,
        mergeBoxes: () async {
          final i = boxCalls++;
          return boxAnswers[i < boxAnswers.length ? i : boxAnswers.length - 1];
        },
        boxesEnabled: () => boxesOn,
      );
    });

    test('items and boxes are counted per sort', () async {
      ownRows = 4;
      ownBoxes = 2;
      expect(await withBoxes.pendingOwnRows('u1'), (items: 4, boxes: 2));
      expect(merges, 0);
      expect(boxCalls, 0);
    });

    test('only boxes waiting is offered as boxes', () async {
      ownBoxes = 2;
      ownRows = 0;
      expect(await withBoxes.pendingOwnRows('u1'), (items: 0, boxes: 2));
    });

    test('nothing of either sort is merged silently, both calls', () async {
      expect(await withBoxes.pendingOwnRows('u1'), (items: 0, boxes: 0));
      expect(merges, 1);
      expect(boxCalls, 1);
    });

    test('with the meal-box flag off the boxes are never counted', () async {
      boxesOn = false;
      ownBoxes = 5;
      ownRows = 1;
      expect(await withBoxes.pendingOwnRows('u1'), (items: 1, boxes: 0));
      await withBoxes.merge('u1');
      expect(boxCalls, 0);
    });

    test(
      'a merged pantry still offers unmoved boxes, without the pantry call',
      () async {
        standing = (
          householdId: 'h1',
          shared: true,
          pantryMerged: true,
          mealBoxesMerged: false,
        );
        ownBoxes = 3;
        expect(await withBoxes.pendingOwnRows('u1'), (items: 0, boxes: 3));
        await withBoxes.merge('u1');
        expect(merges, 0);
        expect(boxCalls, 1);
      },
    );

    test('nothing is offered once both are merged', () async {
      standing = (
        householdId: 'h1',
        shared: true,
        pantryMerged: true,
        mealBoxesMerged: true,
      );
      ownBoxes = 3;
      expect(await withBoxes.pendingOwnRows('u1'), (items: 0, boxes: 0));
      expect(boxCalls, 0);
    });

    test('one tap moves the pantry and then the boxes', () async {
      await withBoxes.merge('u1');
      expect(merges, 1);
      expect(boxCalls, 1);
    });

    test('calls again while boxes remain, at most three times', () async {
      boxAnswers = [
        const HouseholdMealBoxMergeResult(
          moved: 200,
          merged: 0,
          skipped: 0,
          remaining: 50,
        ),
      ];
      await withBoxes.merge('u1');
      expect(boxCalls, HouseholdPantryMergeService.maxBoxCalls);
    });

    test('stops when the server says nothing remains', () async {
      boxAnswers = [
        const HouseholdMealBoxMergeResult(
          moved: 200,
          merged: 0,
          skipped: 0,
          remaining: 50,
        ),
        const HouseholdMealBoxMergeResult(moved: 50, merged: 0, skipped: 0),
      ];
      await withBoxes.merge('u1');
      expect(boxCalls, 2);
    });

    test(
      'a full household fridge reaches the caller and is not retried',
      () async {
        var calls = 0;
        final failing = HouseholdPantryMergeService(
          scope: scope,
          countOwnRows: (_) async => 0,
          merge: () async => answer(),
          countOwnBoxes: () async => 0,
          mergeBoxes: () async {
            calls++;
            throw const HouseholdMealBoxesTooLargeException();
          },
          boxesEnabled: () => true,
        );
        await expectLater(
          failing.merge('u1'),
          throwsA(isA<HouseholdMealBoxesTooLargeException>()),
        );
        expect(calls, 1);
      },
    );

    test('a full household pantry leaves the boxes for the next tap', () async {
      answer = () => throw const HouseholdPantryTooLargeException();
      await expectLater(
        withBoxes.merge('u1'),
        throwsA(isA<HouseholdPantryTooLargeException>()),
      );
      expect(boxCalls, 0);
    });

    test('skipped boxes are not offered again', () async {
      ownBoxes = 2;
      boxAnswers = [
        const HouseholdMealBoxMergeResult(moved: 0, merged: 0, skipped: 2),
      ];
      await withBoxes.merge('u1');
      expect(await withBoxes.pendingOwnRows('u1'), (items: 0, boxes: 0));
    });

    test(
      'a switched-off server is disabled and the standing is kept',
      () async {
        boxAnswers = [const HouseholdMealBoxMergeResult.disabled()];
        final result = await withBoxes.merge('u1');
        expect(result.disabled, isTrue);
      },
    );

    test('the start sweep leaves own boxes alone', () async {
      standing = (
        householdId: 'h1',
        shared: true,
        pantryMerged: true,
        mealBoxesMerged: true,
      );
      ownBoxes = 4;
      await withBoxes.sweepLeftovers('u1');
      expect(boxCalls, 0);
    });
  });
}
