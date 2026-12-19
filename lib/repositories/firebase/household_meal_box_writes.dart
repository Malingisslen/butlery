import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/firebase/meal_box_tidy.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/interfaces/meal_box_repository.dart';

/// The household's meal boxes written in transactions (BUT-2561, vägval ⑥).
/// Many people write there, so the three writes that read before they write
/// run on the stored state, never on what a screen showed a while ago.
///
/// `updatedBy` is the writer on every map, as `firestore.rules` requires;
/// `updatedAt` is left as stored by a tidy, so it cannot keep a dormant
/// household alive.
abstract final class HouseholdMealBoxWrites {
  static Map<String, Object> stamp(String writerId) => {'updatedBy': writerId};

  /// Folds the box's past lunches or deletes it when long empty. Reads
  /// nothing when the copy [box] already shows there is nothing to do.
  static Future<MealBox?> tidy(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> ref, {
    required String writerId,
    required MealBox box,
    required DateTime today,
    required Duration grace,
  }) async {
    final shown = MealBoxTidyPlan.of(
      box,
      today: today,
      grace: grace,
      foldedUpdatedAt: box.updatedAt,
    );
    if (shown.isNoop) return box;
    return runTransactionWithNativeErrors<MealBox?>(firestore, (tx) async {
      final snap = await tx.get(ref);
      final data = snap.data();
      if (!snap.exists || data == null) return null;
      final fresh = MealBox.fromMap(snap.id, data);
      final plan = MealBoxTidyPlan.of(
        fresh,
        today: today,
        grace: grace,
        foldedUpdatedAt: fresh.updatedAt,
      );
      if (plan.delete) {
        tx.delete(ref);
        return null;
      }
      if (plan.eatenKeys.isNotEmpty) {
        tx.update(ref, {
          'count': plan.result.count,
          for (final k in plan.eatenKeys)
            FieldPath(['takes', k]): FieldValue.delete(),
          ...stamp(writerId),
        });
      }
      return plan.result;
    });
  }

  /// Puts back a deleted box, unless another member has written it since.
  static Future<void> restore(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> ref, {
    required String writerId,
    required Map<String, dynamic> data,
  }) => runTransactionWithNativeErrors<void>(firestore, (tx) async {
    final snap = await tx.get(ref);
    _requireOwnOrAbsent(snap, writerId);
    tx.set(ref, {...data, ...stamp(writerId)});
  });

  /// Undoes a move: the moved box must still be the writer's own last write
  /// and so must the original if it is still there.
  static Future<void> undoMove(
    FirebaseFirestore firestore, {
    required DocumentReference<Map<String, dynamic>> movedRef,
    required DocumentReference<Map<String, dynamic>> originalRef,
    required String writerId,
    required Map<String, dynamic> originalData,
  }) => runTransactionWithNativeErrors<void>(firestore, (tx) async {
    final moved = await tx.get(movedRef);
    final original = await tx.get(originalRef);
    if (!moved.exists || moved.data()?['updatedBy'] != writerId) {
      throw const MealBoxChangedByOtherException();
    }
    _requireOwnOrAbsent(original, writerId);
    tx.delete(movedRef);
    tx.set(originalRef, {...originalData, ...stamp(writerId)});
  });

  static void _requireOwnOrAbsent(
    DocumentSnapshot<Map<String, dynamic>> snap,
    String writerId,
  ) {
    if (!snap.exists) return;
    final lastBy = snap.data()?['updatedBy'];
    if (lastBy != null && lastBy != writerId) {
      throw const MealBoxChangedByOtherException();
    }
  }
}
