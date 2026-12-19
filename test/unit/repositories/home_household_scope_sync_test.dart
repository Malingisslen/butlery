/// BUT-2561 del 5c: the household scopes keep their answer for the session,
/// so they must be dropped whenever "Mitt hem" differs from what they could
/// have been answered with, the first profile load included.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/repositories/home_household_scope_sync.dart';

void main() {
  late ValueNotifier<HomeHouseholdSeen> profile;
  late int invalidations;

  setUp(() {
    profile = ValueNotifier((uid: null, homeHouseholdId: null));
    invalidations = 0;
  });

  HomeHouseholdScopeSync sync() => HomeHouseholdScopeSync(
    profileChanges: profile,
    read: () => profile.value,
    invalidate: () => invalidations++,
  );

  test('the first profile load with a home drops the scopes', () {
    sync();
    expect(invalidations, 0);

    profile.value = (uid: 'u1', homeHouseholdId: 'hh-1');

    expect(invalidations, 1);
  });

  test('the first profile load without a home leaves them', () {
    sync();
    profile.value = (uid: 'u1', homeHouseholdId: null);
    expect(invalidations, 0);
  });

  test('a home already loaded when the sync is built drops them at once', () {
    // A scope may have answered before the profile arrived.
    profile.value = (uid: 'u1', homeHouseholdId: 'hh-1');
    sync();
    expect(invalidations, 1);
  });

  test('a changed home drops them; a notification that changes nothing '
      'does not', () {
    profile.value = (uid: 'u1', homeHouseholdId: 'hh-1');
    sync();
    invalidations = 0;

    profile.value = (uid: 'u1', homeHouseholdId: 'hh-2');
    expect(invalidations, 1);

    profile.notifyListeners();
    expect(invalidations, 1);

    profile.value = (uid: 'u1', homeHouseholdId: null);
    expect(invalidations, 2);
  });

  test('another account with the same home id drops them', () {
    profile.value = (uid: 'u1', homeHouseholdId: 'hh-1');
    sync();
    invalidations = 0;

    profile.value = (uid: 'u2', homeHouseholdId: 'hh-1');

    expect(invalidations, 1);
  });

  test('after dispose it no longer listens', () {
    sync().dispose();
    profile.value = (uid: 'u1', homeHouseholdId: 'hh-1');
    expect(invalidations, 0);
  });
}
