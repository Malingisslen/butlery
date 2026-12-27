import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/active_household.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/permission_service.dart';

/// Read-only roster resolution (mirrors the generator's path — opening the
/// menu must never CREATE a household). Null when there is no household or
/// any read fails, one of two households included: a roster missing people
/// must never stand in for the whole one (BUT-2729).
Future<List<HouseholdRosterMember>?> readHouseholdRoster() async {
  try {
    final permission = ServiceLocator.tryGet<PermissionService>();
    final householdRepo = ServiceLocator.tryGet<HouseholdRepository>();
    final rosterService = ServiceLocator.tryGet<HouseholdRosterService>();
    final uid = permission?.currentUserId;
    if (uid == null || householdRepo == null || rosterService == null) {
      return null;
    }
    final households = await householdRepo.eatingHouseholdsFor(uid);
    if (households.isEmpty) return null;
    return await rosterService.tryGetRosters(households.map((h) => h.id));
  } catch (_) {
    return null;
  }
}
