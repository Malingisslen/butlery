import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/household_week_scope.dart';

/// The household whose week someone plans in, and whether the group's coming
/// weeks have been moved into it yet (`startHouseholdWeek`).
typedef HouseholdWeekOwner = ({String householdId, bool started});

/// `FirebaseHouseholdWeekPlanRepository.householdWeekOwner` over [households],
/// the person's households. Kept apart from that repository for its size; the
/// caller has already checked that [userId] is the signed-in account.
Future<HouseholdWeekOwner?> readHouseholdWeekOwner(
  Query<Map<String, dynamic>> households,
  String userId, {
  required String? homeHouseholdId,
}) async {
  final snap = await households.get();
  if (snap.docs.isEmpty) {
    if (snap.metadata.isFromCache) {
      throw const HouseholdWeekScopeUnknownException();
    }
    return null;
  }
  final active = Household.pickActive(
    [for (final d in snap.docs) Household.fromMap(d.id, d.data())],
    userId,
    homeHouseholdId: homeHouseholdId,
  );
  if (active == null || !active.isLinkedToGroup) return null;
  if (active.members.length < 2) return null;
  return (
    householdId: active.id,
    started: active.householdWeekStartedAt != null,
  );
}
