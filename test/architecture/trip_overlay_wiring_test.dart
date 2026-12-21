/// Hushållet del 5b: the container must hand the weekly-menu view model its
/// trip service and roster.
///
/// Both arguments are optional. Without `householdTrips` the view model lays no
/// trip over the household week, and without `tripRoster` it reads an empty
/// roster, so a traveller would be counted as eating and their allergens
/// checked as if they were home. Every trip suite builds the view model with
/// fakes, so none of them can see the container drop either argument; the
/// connection is asserted against the source instead.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'placement_footer_wiring_test.dart' show callArguments, namedArgument;

void main() {
  test(
    'the container passes the trip service and roster to the view model',
    () {
      final source =
          File(
                'lib/core/di/modules/ui_module.dart',
              )
              .readAsStringSync()
              .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '')
              .replaceAll(RegExp(r'\s+'), ' ');
      // `callArguments` skips a call preceded by `>`, as `() =>` is, so the
      // search starts at the constructor itself.
      final at = source.indexOf(
        'WeeklyMenuPlanViewModel(',
        source.indexOf('registerFactory<WeeklyMenuPlanViewModel>'),
      );
      final calls = callArguments(
        source.substring(at),
        'WeeklyMenuPlanViewModel',
      ).take(1).toList();
      expect(calls, hasLength(1), reason: 'one construction of the view model');

      final trips = namedArgument(calls.single, 'householdTrips');
      expect(trips, isNotNull, reason: 'householdTrips is passed');
      expect(trips, contains('container<HouseholdTripService>()'));

      final roster = namedArgument(calls.single, 'tripRoster');
      expect(roster, isNotNull, reason: 'tripRoster is passed');
      expect(roster, contains('readHouseholdRoster()'));
    },
  );
}
