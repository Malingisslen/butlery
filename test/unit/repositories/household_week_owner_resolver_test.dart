import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart'
    show HouseholdWeekOwner;
import 'package:butlery/repositories/household_week_owner_resolver.dart';

void main() {
  late List<String> started;
  late int lookups;

  HouseholdWeekOwnerResolver resolver({
    HouseholdWeekOwner? owner,
    bool adult = true,
    Object? startError,
  }) {
    started = [];
    lookups = 0;
    return HouseholdWeekOwnerResolver(
      lookup: (userId) async {
        lookups++;
        return owner;
      },
      start: (hid) async {
        started.add(hid);
        if (startError != null) throw startError;
      },
      isAdult: () => adult,
    );
  }

  test('a person with no household week gets null and no start', () async {
    final r = resolver(owner: null);

    expect(await r('u1'), isNull);
    expect(lookups, 1);
    expect(started, isEmpty);
  });

  test('a household already started is answered without a start', () async {
    final r = resolver(owner: (householdId: 'hh1', started: true));

    expect(await r('u1'), 'hh1');
    expect(started, isEmpty);
  });

  test('an adult on a household not yet started starts it once, then '
      'gets the id', () async {
    final r = resolver(owner: (householdId: 'hh1', started: false));

    expect(await r('u1'), 'hh1');
    expect(started, ['hh1']);
  });

  test('a teen never asks the server to start the week, and still gets '
      'the household id', () async {
    final r = resolver(
      owner: (householdId: 'hh1', started: false),
      adult: false,
    );

    expect(await r('u1'), 'hh1');
    expect(started, isEmpty);
  });

  test(
    'a failed start is swallowed and the household week is still used',
    () async {
      final r = resolver(
        owner: (householdId: 'hh1', started: false),
        startError: StateError('functions unavailable'),
      );

      expect(await r('u1'), 'hh1');
      expect(started, ['hh1']);
    },
  );
}
