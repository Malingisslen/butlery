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
    standing = (householdId: 'h1', shared: true, pantryMerged: false);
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
    expect(await service.pendingOwnRows('u1'), 3);
    expect(merges, 0);
  });

  test(
    'an empty own pantry is merged silently, so the person is recorded',
    () async {
      expect(await service.pendingOwnRows('u1'), 0);
      expect(merges, 1);
    },
  );

  test('nothing is offered with the list flag off', () async {
    listOn = false;
    ownRows = 3;
    expect(await service.pendingOwnRows('u1'), 0);
    expect(merges, 0);
  });

  test('nothing is offered to a merged person or a household of one', () async {
    ownRows = 3;
    standing = (householdId: 'h1', shared: true, pantryMerged: true);
    expect(await service.pendingOwnRows('u1'), 0);
    scope.invalidate();
    standing = (householdId: 'h1', shared: false, pantryMerged: false);
    expect(await service.pendingOwnRows('u1'), 0);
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
    standing = (householdId: 'h1', shared: true, pantryMerged: true);
    ownRows = 2;
    await service.sweepLeftovers('u1');
    expect(merges, 1);
  });

  test(
    'the sweep does not call again for the rows the server skipped',
    () async {
      standing = (householdId: 'h1', shared: true, pantryMerged: true);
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
    expect(await service.pendingOwnRows('u1'), 0);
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
}
