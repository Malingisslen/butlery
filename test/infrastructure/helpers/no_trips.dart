import 'package:butlery/viewmodels/menu/week_trip_overlay_manager.dart';

/// The trips of a week nobody has asked about: everyone counts as home. For
/// tests that mock the week's view model.
WeekTripOverlayManager noTrips() => WeekTripOverlayManager(
  trips: null,
  loadRoster: () async => null,
  onChanged: () {},
);
