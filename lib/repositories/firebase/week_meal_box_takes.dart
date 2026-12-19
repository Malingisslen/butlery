import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/firebase/firebase_meal_box_repository.dart';

/// Which household's boxes the person's picker shows: null for their own,
/// and a throw when the device cannot tell. The answer the fridge list and the
/// lunch picker used, kept for the session, so asking costs no read.
typedef MealBoxHouseholdLookup = Future<String?> Function(String userId);

/// One lunch take to write in the week's batch.
typedef WeekBoxTakeWrite = ({
  DocumentReference<Map<String, dynamic>> ref,
  Map<String, dynamic> data,
});

/// Where a week save's lunch takes go (BUT-2561, boxes' vägval ⑤): to the
/// boxes the person's picker points at, so a lunch picked from a box is taken
/// from that same box.
///
/// - Picker says a household and the week is that household's, or is the
///   person's own: the takes go to the household's boxes, only for boxes that
///   exist there (read cache-first), so an old lunch never creates a ghost
///   box at the household.
/// - Picker says "own": what each kind of week did before.
/// - A household week whose household is another one than the picker's, or
///   a picker that cannot answer: nothing is taken, and it is logged. The
///   week itself is still saved.
///
/// The save is steered by the week's own `householdId`, never by the picker.
class WeekMealBoxTakes {
  const WeekMealBoxTakes(this._lookup);

  final MealBoxHouseholdLookup? _lookup;

  /// [readCacheFirst] reads a box document, from the cache where the list has
  /// been opened. [ownerId] is the owner of a personal week; [weekHouseholdId]
  /// is set for a household's week.
  Future<List<WeekBoxTakeWrite>> resolve({
    required FirebaseFirestore firestore,
    required Future<DocumentSnapshot<Map<String, dynamic>>> Function(
      DocumentReference<Map<String, dynamic>> ref,
    )
    readCacheFirst,
    required String actorId,
    required String ownerId,
    required String? weekHouseholdId,
    required List<MealBoxTake> takes,
  }) async {
    if (takes.isEmpty) return const [];
    String? picked;
    try {
      picked = await _lookup?.call(actorId);
    } catch (e) {
      AppLogger.warning(
        'Box takes skipped, the picker could not answer: ${takes.length}',
      );
      return const [];
    }
    if (weekHouseholdId != null &&
        picked != null &&
        picked != weekHouseholdId) {
      AppLogger.warning(
        'Box takes skipped, the boxes are another household\'s: '
        '${takes.length}',
      );
      return const [];
    }

    if (picked == null && weekHouseholdId == null) {
      // The person's own week and own boxes, as before.
      return [
        for (final take in takes)
          (
            ref: FirebaseMealBoxRepository.takeRef(firestore, ownerId, take),
            data: FirebaseMealBoxRepository.takeWriteMap(take),
          ),
      ];
    }
    final householdId = picked;
    final writes = <WeekBoxTakeWrite>[];
    for (final take in takes) {
      final ref = FirebaseMealBoxRepository.takeRef(
        firestore,
        actorId,
        take,
        householdId: householdId,
      );
      try {
        if (!(await readCacheFirst(ref)).exists) continue;
      } on FirebaseException catch (e) {
        AppLogger.warning('Box take ${take.boxId} skipped: ${e.code}');
        continue;
      }
      writes.add((
        ref: ref,
        data: FirebaseMealBoxRepository.takeWriteMap(
          take,
          writerId: householdId == null ? null : actorId,
        ),
      ));
    }
    return writes;
  }
}
