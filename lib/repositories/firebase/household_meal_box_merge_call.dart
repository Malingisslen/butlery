import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/repositories/interfaces/household_repository.dart';

/// One call of `mergeOwnMealBoxesIntoHousehold` (the server picks the
/// household). Kept apart from [FirebaseHouseholdRepository] for its size.
///
/// [onDenied] hears a `permission-denied` for the audit row; the error still
/// goes on. The server's full-household refusal becomes
/// [HouseholdMealBoxesTooLargeException], which is never retried.
Future<HouseholdMealBoxMergeResult> callMergeOwnMealBoxes(
  FirebaseFunctions functions, {
  required void Function(String? message) onDenied,
}) async {
  final Map<String, dynamic> data;
  try {
    final result = await functions
        .httpsCallable(
          'mergeOwnMealBoxesIntoHousehold',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 90)),
        )
        .call<Map<String, dynamic>>(<String, dynamic>{});
    data = Map<String, dynamic>.from(result.data);
  } on FirebaseFunctionsException catch (e) {
    if (e.code == 'failed-precondition' &&
        e.message == 'household-meal-boxes-too-large') {
      throw const HouseholdMealBoxesTooLargeException();
    }
    if (e.code == 'permission-denied') onDenied(e.message);
    rethrow;
  }
  if (data['status'] == 'disabled') {
    return const HouseholdMealBoxMergeResult.disabled();
  }
  int count(String key) => (data[key] as num?)?.toInt() ?? 0;
  return HouseholdMealBoxMergeResult(
    moved: count('moved'),
    merged: count('merged'),
    skipped: count('skipped'),
    remaining: count('remaining'),
  );
}
