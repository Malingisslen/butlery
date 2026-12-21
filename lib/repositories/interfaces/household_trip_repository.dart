import 'package:butlery/models/family/household_trip.dart';

/// A trip write needs the server: it runs in a transaction, which Firestore
/// does not queue offline, so a cancelled trip never waits on the phone while
/// the others still count the traveller away.
class HouseholdTripOfflineException implements Exception {
  const HouseholdTripOfflineException();

  @override
  String toString() => 'HouseholdTripOfflineException';
}

/// The household members' own trips (hushållet del 5b), at
/// `households/{hid}/household_away/{uid}`, one per person and household.
abstract class HouseholdTripRepository {
  /// Every member's trip in [householdId] that has not ended, from one
  /// collection read on the server. Throws when it cannot be read, offline
  /// included: a trip seen in the device's cache may already be cancelled.
  /// A caller who is not a member gets `PermissionDeniedException`.
  Future<List<HouseholdTrip>> readTrips(String householdId);

  /// Writes the signed-in user's trip [from]–[to] in [householdId], replacing
  /// the one there. Throws [ArgumentError] when [to] is before [from] or the
  /// trip is longer than [HouseholdTrip.maxDays], and
  /// [HouseholdTripOfflineException] offline.
  Future<void> saveOwnTrip(String householdId, DateTime from, DateTime to);

  /// Deletes the signed-in user's trip in [householdId]. Throws
  /// [HouseholdTripOfflineException] offline.
  Future<void> deleteOwnTrip(String householdId);
}
