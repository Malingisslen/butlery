import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';

/// [HouseholdRepository.shareStanding] over [households], the person's
/// households as `FirebaseHouseholdRepository` queries them. Kept apart from
/// that repository for its size; the caller has already checked that
/// [userId] is the signed-in account.
Future<HouseholdShareStanding?> readHouseholdShareStanding(
  Query<Map<String, dynamic>> households,
  String userId, {
  required String? homeHouseholdId,
}) async {
  final snap = await households.get();
  if (snap.docs.isEmpty) {
    // An empty answer from the cache is no answer: the device may never
    // have fetched the person's households.
    if (snap.metadata.isFromCache) {
      throw const HouseholdShareStandingUnknownException();
    }
    return null;
  }
  final active = Household.pickActive(
    snap.docs.map((d) => Household.fromMap(d.id, d.data())),
    userId,
    homeHouseholdId: homeHouseholdId,
  );
  if (active == null) return null;
  final raw = snap.docs.firstWhere((d) => d.id == active.id).data();
  final mergedBy = raw['pantryMergedBy'];
  final boxesMergedBy = raw['mealBoxesMergedBy'];
  return (
    householdId: active.id,
    shared: active.isLinkedToGroup && active.members.length >= 2,
    pantryMerged: mergedBy is Map && mergedBy.containsKey(userId),
    mealBoxesMerged: boxesMergedBy is Map && boxesMergedBy.containsKey(userId),
  );
}
