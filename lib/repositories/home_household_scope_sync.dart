import 'package:flutter/foundation.dart';

/// The signed-in profile's uid and "Mitt hem", as the household repositories'
/// `homeHouseholdFor` would answer for that uid.
typedef HomeHouseholdSeen = ({String? uid, String? homeHouseholdId});

/// Drops what the household scopes keep (`HouseholdWeekScope`,
/// `HouseholdPantryScope`) whenever the signed-in person's "Mitt hem" differs
/// from the one they could have been answered with (BUT-2561 del 5c). The
/// scopes keep their answer for the session, so without this a scope asked
/// before the profile loaded would keep the ranking's household after it.
///
/// Compared from "no profile" at construction, so a home that is already
/// loaded, or arrives with the first profile load, drops them too. A home
/// changed by `UserService.setHomeHousehold` reaches here through the same
/// notification.
class HomeHouseholdScopeSync {
  HomeHouseholdScopeSync({
    required Listenable profileChanges,
    required HomeHouseholdSeen Function() read,
    required void Function() invalidate,
  }) : _profileChanges = profileChanges,
       _read = read,
       _invalidate = invalidate {
    _profileChanges.addListener(_check);
    _check();
  }

  final Listenable _profileChanges;
  final HomeHouseholdSeen Function() _read;
  final void Function() _invalidate;
  HomeHouseholdSeen _seen = (uid: null, homeHouseholdId: null);

  void _check() {
    final now = _read();
    final changed =
        now.homeHouseholdId != _seen.homeHouseholdId ||
        (now.homeHouseholdId != null && now.uid != _seen.uid);
    _seen = now;
    if (changed) _invalidate();
  }

  void dispose() => _profileChanges.removeListener(_check);
}
