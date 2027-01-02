import 'package:get_it/get_it.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/home_household_scope_sync.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/family/own_households.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// "Mitt hem" for the household repositories (BUT-2561 del 5c): the signed-in
/// profile's `homeHouseholdId` when [HomeHouseholdLookup]'s user is that
/// profile, else null. Read at each call, since the profile loads after the
/// repositories are built.
///
/// The Art. 15 export (`FamilyExportManager`) deliberately picks by ranking
/// and does not use this; `pickActiveHousehold` in
/// functions/src/family/active-household.ts must pick the same way as the
/// repositories do.
HomeHouseholdLookup homeHouseholdFromProfile(GetIt container) => (userId) {
  // The uid comes from the profile itself, never from PermissionService: the
  // value belongs to that profile.
  if (!container.isRegistered<OwnProfileReader>()) return null;
  final profile = container<OwnProfileReader>().currentUserProfile;
  return profile != null && profile.uid == userId
      ? profile.homeHouseholdId
      : null;
};

/// The one place the household scopes follow "Mitt hem": registers
/// [HomeHouseholdScopeSync] in the signed-in scope, built at once so it sees
/// the first profile load. Called from `PantryModule.configureUserScope` after
/// `HouseholdPantryScope`; `HouseholdWeekScope` is app-scoped
/// (`WeekPlanRegistrations`). Both are looked up when a change arrives.
void registerHomeHouseholdScopeSync(GetIt container) {
  if (!container.isRegistered<OwnProfileReader>()) return;
  final profiles = container<OwnProfileReader>();
  container.registerSingleton<HomeHouseholdScopeSync>(
    HomeHouseholdScopeSync(
      profileChanges: profiles,
      read: () {
        final profile = profiles.currentUserProfile;
        return (uid: profile?.uid, homeHouseholdId: profile?.homeHouseholdId);
      },
      // Also fires at every start with a home chosen, offline ones included,
      // so it must not cost a person without a household their "none".
      invalidate: () {
        if (container.isRegistered<HouseholdPantryScope>()) {
          container<HouseholdPantryScope>().invalidate(
            membershipMayHaveChanged: false,
          );
        }
        if (container.isRegistered<HouseholdWeekScope>()) {
          container<HouseholdWeekScope>().invalidate(
            membershipMayHaveChanged: false,
          );
        }
        if (container.isRegistered<OwnHouseholds>()) {
          container<OwnHouseholds>().homeHouseholdChanged();
        }
      },
    ),
    dispose: (sync) => sync.dispose(),
  );
}
