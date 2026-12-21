import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/own_trip_store.dart';

export 'package:butlery/repositories/interfaces/household_trip_repository.dart'
    show HouseholdTripOfflineException;

/// The household members' trips and the signed-in person's own trip
/// (hushållet del 5b).
///
/// Not a `BaseService`: the week menu rebuilds on the own trip, which needs
/// `ChangeNotifier`, and `BaseService.dispose` returns a Future where
/// `ChangeNotifier.dispose` does not, so the two cannot be mixed.
///
/// The trips are read when asked, never kept for the session: a cancelled or
/// shortened trip must not count, and without them everyone counts as home,
/// which is the safe direction for the allergen marks. The own trip is the
/// device's copy, read synchronously so the week menu's tabs need no read.
class HouseholdTripService extends ChangeNotifier with ErrorHandlingMixin {
  HouseholdTripService({
    required HouseholdTripRepository repository,
    required String? Function() currentUserId,
    OwnTripStore store = const OwnTripStore(),
  }) : _repository = repository,
       _currentUserId = currentUserId,
       _store = store;

  final HouseholdTripRepository _repository;

  /// `permissionService.currentUserId`: the uid only keys the device copy
  /// and names the traveller.
  final String? Function() _currentUserId;
  final OwnTripStore _store;

  String? _userId;
  Future<void>? _load;
  bool _loaded = false;
  OwnTripCopy? _copy;

  // Moves on every change to the copy, so a read that started before a save
  // or a delete does not overwrite what that write left.
  int _generation = 0;

  bool _sameUser() {
    final uid = _currentUserId();
    if (uid == _userId) return true;
    _userId = uid;
    _load = null;
    _loaded = false;
    _copy = null;
    _generation++;
    return false;
  }

  /// Reads the signed-in account's device copy once; later calls wait for
  /// the same read. [ownTrip] starts it on its first call.
  Future<void> ensureLoaded() {
    _sameUser();
    final uid = _userId;
    if (uid == null) return Future.value();
    return _load ??= _read(uid);
  }

  Future<void> _read(String uid) async {
    final generation = _generation;
    final copy = await _store.read(uid);
    if (_currentUserId() != uid || _userId != uid) return;
    // A save or delete while the read was out wins over the stored copy.
    if (generation == _generation) _copy = copy;
    _loaded = true;
    notifyListeners();
  }

  /// The signed-in person's own trip in [householdId] from the device copy,
  /// or null. A copy that has ended or belongs to another household is
  /// thrown away. Before the copy is loaded it answers null and notifies
  /// once the load is done.
  HouseholdTrip? ownTrip({required String householdId}) {
    _sameUser();
    final uid = _userId;
    if (uid == null) return null;
    if (!_loaded) {
      unawaited(ensureLoaded());
      return null;
    }
    final copy = _copy;
    if (copy == null) return null;
    if (copy.householdId != householdId || copy.trip.endedBefore(clock.now())) {
      // Called while building: the answer is already null, so no notify.
      unawaited(_discard(uid));
      return null;
    }
    return copy.trip;
  }

  /// Every member's trip in [householdId] that has not ended, read fresh
  /// each time. A failed read is logged and answered with no trips: everyone
  /// then counts as home. A successful read also brings the device copy up
  /// to date, so a trip saved on another phone shows here and one deleted
  /// there goes.
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    _sameUser();
    final generation = _generation;
    final uid = _userId;
    final trips = await safeExecute<List<HouseholdTrip>>(() async {
      try {
        return await _repository.readTrips(householdId);
      } on PermissionDeniedException {
        // Refused: the person is no longer a member, so the copy goes too.
        if (uid != null && _copy?.householdId == householdId) {
          await _discard(uid);
          notifyListeners();
        }
        rethrow;
      }
    }, operationName: 'HouseholdTripService.readTrips');
    if (trips == null) return const [];
    if (uid != null && generation == _generation && _currentUserId() == uid) {
      await _syncCopy(uid, householdId, trips);
    }
    return trips;
  }

  Future<void> _syncCopy(
    String uid,
    String householdId,
    List<HouseholdTrip> trips,
  ) async {
    HouseholdTrip? mine;
    for (final trip in trips) {
      if (trip.uid == uid) mine = trip;
    }
    final copy = _copy;
    if (mine != null) {
      if (copy?.householdId == householdId && copy?.trip == mine) return;
      await _setCopy(uid, (householdId: householdId, trip: mine));
      notifyListeners();
    } else if (copy?.householdId == householdId) {
      await _discard(uid);
      notifyListeners();
    }
  }

  /// Saves the signed-in person's trip [from]–[to] in [householdId] on the
  /// server, then the device copy. Throws when the trip is refused (too long,
  /// [to] before [from], not a member), [HouseholdTripOfflineException]
  /// offline; the copy is left as it was then.
  Future<void> saveOwnTrip(
    String householdId,
    DateTime from,
    DateTime to,
  ) async {
    final uid = _requireUser();
    await _repository.saveOwnTrip(householdId, from, to);
    if (_currentUserId() != uid) return;
    await _setCopy(uid, (
      householdId: householdId,
      trip: HouseholdTrip(uid: uid, from: from, to: to),
    ));
    notifyListeners();
  }

  /// Deletes the signed-in person's trip in [householdId] on the server,
  /// then the device copy. Throws as [saveOwnTrip].
  Future<void> deleteOwnTrip(String householdId) async {
    final uid = _requireUser();
    await _repository.deleteOwnTrip(householdId);
    if (_currentUserId() != uid) return;
    await _discard(uid);
    notifyListeners();
  }

  /// Drops the device copy: the person left the household, or its week no
  /// longer applies to them.
  void forgetHousehold() {
    _sameUser();
    final uid = _userId;
    if (uid == null || (_loaded && _copy == null)) return;
    unawaited(_discard(uid));
    _loaded = true;
    notifyListeners();
  }

  String _requireUser() {
    _sameUser();
    final uid = _userId;
    if (uid == null) {
      throw StateError('HouseholdTripService: nobody is signed in');
    }
    return uid;
  }

  Future<void> _setCopy(String uid, OwnTripCopy copy) {
    _generation++;
    _copy = copy;
    _loaded = true;
    return _store.write(uid, householdId: copy.householdId, trip: copy.trip);
  }

  Future<void> _discard(String uid) {
    _generation++;
    _copy = null;
    return _store.clear(uid);
  }
}
