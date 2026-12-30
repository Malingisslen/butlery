import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/core/utils/logger.dart';

class CommentReactionsModule {
  CommentReactionsModule(this._firestoreRepository);
  final FirestoreRepository _firestoreRepository;
  Future<void> toggle(String commentId, String userId, String emoji) async {
    final docRef = _firestoreRepository.firestore
        .collection(FirestoreCollections.recipeComments)
        .doc(commentId);

    // Use a transaction to atomically check-and-toggle without race conditions
    await runTransactionWithNativeErrors<void>(_firestoreRepository.firestore, (
      transaction,
    ) async {
      final doc = await transaction.get(docRef);
      if (!doc.exists) {
        AppLogger.error('Comment $commentId not found');
        return;
      }

      final data = doc.data() ?? {};
      final reactions = data['reactions'] as Map<String, dynamic>? ?? {};
      final emojiReactions = reactions[emoji] as List<dynamic>? ?? [];
      final hasReacted = emojiReactions.contains(userId);

      if (hasReacted) {
        transaction.update(docRef, {
          'reactions.$emoji': FieldValue.arrayRemove([userId]),
        });
      } else {
        transaction.update(docRef, {
          'reactions.$emoji': FieldValue.arrayUnion([userId]),
        });
      }
    });
  }

  Future<Map<String, List<String>>> read(String commentId) async {
    final docRef = _firestoreRepository.firestore
        .collection(FirestoreCollections.recipeComments)
        .doc(commentId);

    final doc = await docRef.get();
    if (!doc.exists) return {};

    final data = doc.data() ?? {};
    final raw = data['reactions'];
    if (raw == null || raw is! Map) return {};

    final result = <String, List<String>>{};
    for (final entry in (raw as Map<String, dynamic>).entries) {
      if (entry.value is List) {
        result[entry.key] = List<String>.from(entry.value as List);
      }
    }
    return result;
  }
}
